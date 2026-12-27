-------------------------------------------------------------------------------
--  EasyPvP / Core.lua
--  Namespace, secret-value helpers, event bus, saved variables, player
--  records, revenge state and slash commands.
--
--  Every global this addon creates lives under the single `EasyPvP` table,
--  plus the saved variable `EasyPvPDB` and the SLASH_EASYPVP* strings.
--  Frame names all start with "EasyPvP_".
-------------------------------------------------------------------------------
local ADDON, ns = ...

local E = {}
_G.EasyPvP = E
ns.E = E

E.ADDON = ADDON
E.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "0.1.0"

local type, pairs, ipairs, pcall, tostring = type, pairs, ipairs, pcall, tostring
local format, floor, time = string.format, math.floor, time
local tremove, wipe = table.remove, wipe

-------------------------------------------------------------------------------
--  Client flags
-------------------------------------------------------------------------------
local iface = select(4, GetBuildInfo())
E.INTERFACE = iface
-- WoW Forever reports a 1.60+ toc (16001) on the 12.1 engine, the same test
-- EllesmereUI_ClientGate.lua uses.
E.IS_FOREVER = type(iface) == "number" and iface >= 16000 and iface < 20000

-------------------------------------------------------------------------------
--  Secret-value guards (12.x engine). Same discipline as EllesmereUI:
--  test secrecy BEFORE comparing, indexing, concatenating or doing math.
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue

function E.IsSecret(v)
    return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end
local IsSecret = E.IsSecret

-- v if it is readable, else nil
function E.Plain(v)
    if v == nil or IsSecret(v) then return nil end
    return v
end

function E.PlainString(v)
    if type(v) == "string" and not IsSecret(v) and v ~= "" then return v end
    return nil
end

function E.PlainNumber(v)
    if type(v) == "number" and not IsSecret(v) then return v end
    return nil
end

-- Readable boolean: true / false, or nil when the value is secret.
function E.PlainBool(v)
    if v == nil then return false end
    if IsSecret(v) then return nil end
    return v and true or false
end

-- Calls an API and returns its results only when the FIRST one is readable.
function E.SafeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if not ok then return nil end
    if IsSecret(a) then return nil end
    return a, b, c, d, e, f, g
end

-------------------------------------------------------------------------------
--  Printing
-------------------------------------------------------------------------------
local PREFIX = "|cffe0484cEasy|rPvP: "
function E.Print(msg, ...)
    if select("#", ...) > 0 then msg = format(msg, ...) end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

-------------------------------------------------------------------------------
--  Event bus
--  E.RegisterEvent(event, fn)  -- WoW events, many handlers per event
--  E.On(message, fn) / E.Fire(message, ...)  -- internal messages
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame", "EasyPvP_EventFrame")
local handlers = {}
local listeners = {}

-- A failing handler never breaks the others, but it is never silent either:
-- the first error of each kind is printed once per session (all with debug on).
local reported = {}
function E.ReportError(where, err)
    err = tostring(err)
    local id = tostring(where) .. "|" .. err
    if reported[id] and not E.debug then return end
    reported[id] = true
    E.Print("|cffff5555error|r in %s: %s", tostring(where), err)
end

local function IsEventValid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        local ok, valid = pcall(C_EventUtils.IsEventValid, event)
        if ok then return valid and true or false end
    end
    return true
end
E.IsEventValid = IsEventValid

function E.RegisterEvent(event, fn)
    if not IsEventValid(event) then return false end
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then handlers[event] = nil; return false end
    end
    list[#list + 1] = fn
    return true
end

function E.RegisterUnitEvent(event, fn, ...)
    -- A separate frame per unit filter keeps RegisterUnitEvent semantics intact.
    if not IsEventValid(event) then return false end
    local f = CreateFrame("Frame")
    local ok = pcall(f.RegisterUnitEvent, f, event, ...)
    if not ok then return false end
    f:SetScript("OnEvent", function(_, ev, ...) fn(ev, ...) end)
    return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then E.ReportError(event, err) end
    end
end)

function E.On(msg, fn)
    local list = listeners[msg]
    if not list then list = {}; listeners[msg] = list end
    list[#list + 1] = fn
end

function E.Fire(msg, ...)
    local list = listeners[msg]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then E.ReportError(msg, err) end
    end
end

-------------------------------------------------------------------------------
--  Combat lockdown helper. EasyPvP creates no secure frames, but anything that
--  touches protected UI (Settings panel, Unlock Mode registration) goes
--  through here so it never runs during InCombatLockdown().
-------------------------------------------------------------------------------
local afterCombat = {}
function E.RunOutOfCombat(fn)
    if InCombatLockdown() then
        afterCombat[#afterCombat + 1] = fn
        return false
    end
    fn()
    return true
end

-------------------------------------------------------------------------------
--  Defaults
-------------------------------------------------------------------------------
-- Threat tiers: -1 = easy, 0 = off, 1 = low, 2 = medium, 3 = high
E.TIER_NAMES = { [-1] = "Easy", [0] = "Off", [1] = "Low", [2] = "Medium", [3] = "High" }

-- Starting ratings per YOUR class (rows) against each enemy class, for
-- WoW Forever world PvP (researched 2026-12-12). Basis:
--  * 1v1 chart (wowforevertierlist.com/pvp/class-matchups, upd. 2026-12-08):
--    favoured = Easy (-1), even = Medium (2), unfavoured = High (3), mirror = 2.
--  * Open-world tier list (conquestcapped.com world-pvp-tier-list, upd.
--    2026-11-19): Hunter and Druid are S tier (escape, tracking, burst), so an
--    "even" duel against them is rated High in the open world.
--  * Blizzard class tuning 2026-12-04/07 (Kaivax, Blizzard forums): Rogue
--    damage buffed across the board, so Priest and Warlock rate Rogue High.
-- Every row can be edited in Options; edits are kept per class, so each of
-- your characters uses the row for its own class.
E.DEFAULT_MATCHUPS_BY_CLASS = {
    MAGE    = { WARRIOR = -1, PALADIN = 2, HUNTER = 3, ROGUE = 3, PRIEST = 2, SHAMAN = 2, MAGE = 2, WARLOCK = 2, DRUID = 3 },
    WARRIOR = { WARRIOR = 2, PALADIN = 2, HUNTER = 3, ROGUE = 2, PRIEST = -1, SHAMAN = 3, MAGE = 3, WARLOCK = 3, DRUID = 3 },
    PALADIN = { WARRIOR = 2, PALADIN = 2, HUNTER = 3, ROGUE = -1, PRIEST = 2, SHAMAN = -1, MAGE = 2, WARLOCK = -1, DRUID = 3 },
    HUNTER  = { WARRIOR = -1, PALADIN = 2, HUNTER = 2, ROGUE = 2, PRIEST = 2, SHAMAN = 2, MAGE = 2, WARLOCK = -1, DRUID = 3 },
    ROGUE   = { WARRIOR = 2, PALADIN = 3, HUNTER = 3, ROGUE = 2, PRIEST = 2, SHAMAN = -1, MAGE = -1, WARLOCK = 2, DRUID = 3 },
    PRIEST  = { WARRIOR = 3, PALADIN = 2, HUNTER = 3, ROGUE = 3, PRIEST = 2, SHAMAN = -1, MAGE = 2, WARLOCK = 2, DRUID = -1 },
    SHAMAN  = { WARRIOR = -1, PALADIN = 3, HUNTER = 3, ROGUE = 3, PRIEST = 3, SHAMAN = 2, MAGE = 2, WARLOCK = -1, DRUID = 3 },
    WARLOCK = { WARRIOR = -1, PALADIN = 3, HUNTER = 3, ROGUE = 3, PRIEST = 2, SHAMAN = 3, MAGE = 2, WARLOCK = 2, DRUID = -1 },
    DRUID   = { WARRIOR = 2, PALADIN = 2, HUNTER = 3, ROGUE = 2, PRIEST = 3, SHAMAN = 2, MAGE = 2, WARLOCK = 3, DRUID = 2 },
}

-- Earlier starting ratings, kept so migrations can tell an untouched default
-- from a rating the player chose.
local V5_MATCHUPS = {
    MAGE    = { WARRIOR = 2, PALADIN = 2 },
    ROGUE   = { HUNTER = 2 },
    HUNTER  = { WARRIOR = 2, PALADIN = 2 },
    WARLOCK = { ROGUE = 2, WARRIOR = 2 },
    PRIEST  = { WARRIOR = 2 },
    PALADIN = { ROGUE = 2 },
    SHAMAN  = { WARRIOR = 2, PALADIN = 2 },
    DRUID   = { WARRIOR = 2 },
}
local V6_MATCHUPS = {
    MAGE    = { ROGUE = 3, HUNTER = 3, WARLOCK = 3, PRIEST = 3, SHAMAN = 2, DRUID = 2, MAGE = 1, WARRIOR = -1, PALADIN = -1 },
    WARRIOR = { MAGE = 3, HUNTER = 3, WARLOCK = 3, PRIEST = 3, PALADIN = 3, SHAMAN = 2, DRUID = 2, ROGUE = 2, WARRIOR = 1 },
    ROGUE   = { PALADIN = 3, WARLOCK = 3, WARRIOR = 2, MAGE = 2, PRIEST = 2, SHAMAN = 2, DRUID = 2, ROGUE = 1, HUNTER = -1 },
    HUNTER  = { ROGUE = 3, WARLOCK = 3, MAGE = 2, PRIEST = 2, SHAMAN = 2, DRUID = 2, HUNTER = 1, WARRIOR = -1, PALADIN = -1 },
    WARLOCK = { PRIEST = 3, SHAMAN = 3, PALADIN = 2, HUNTER = 2, MAGE = 2, DRUID = 2, WARLOCK = 1, ROGUE = -1, WARRIOR = -1 },
    PRIEST  = { ROGUE = 3, MAGE = 3, WARLOCK = 3, HUNTER = 2, SHAMAN = 2, DRUID = 2, PRIEST = 1, PALADIN = 1, WARRIOR = -1 },
    PALADIN = { MAGE = 3, HUNTER = 3, WARLOCK = 3, DRUID = 3, PRIEST = 2, WARRIOR = 2, SHAMAN = 2, PALADIN = 1, ROGUE = -1 },
    SHAMAN  = { WARLOCK = 3, ROGUE = 2, HUNTER = 2, MAGE = 2, PRIEST = 2, DRUID = 2, SHAMAN = 1, WARRIOR = -1, PALADIN = -1 },
    DRUID   = { HUNTER = 3, MAGE = 3, ROGUE = 2, PALADIN = 2, WARLOCK = 2, PRIEST = 2, SHAMAN = 2, DRUID = 1, WARRIOR = -1 },
}

-- Raid target markers, in the game's own order (1..8)
E.MARKER_NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
E.MARKER_DEFAULTS = { kill = 8, hard = 7, easy = 3 }

-- kind: "kill" | "hard" | "easy" -> marker index, texture path, name
function E.MarkerFor(kind)
    local icons = E.P and E.P.nameplates.icons
    local i = icons and tonumber(icons[kind]) or E.MARKER_DEFAULTS[kind] or 8
    if i < 1 or i > 8 then i = E.MARKER_DEFAULTS[kind] or 8 end
    return i, "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i, E.MARKER_NAMES[i]
end

-- The class you are actually playing ("MAGE"), MAGE before login data exists.
function E.DetectedClass()
    local _, c = UnitClass("player")
    if type(c) == "string" and E.DEFAULT_MATCHUPS_BY_CLASS[c] then return c end
    return "MAGE"
end

-- The class matchups are rated for: a per-character override (meter's Options
-- tab), else the detected class.
function E.MyClass()
    local o = E.char and E.char.classOverride
    if type(o) == "string" and E.DEFAULT_MATCHUPS_BY_CLASS[o] then return o end
    return E.DetectedClass()
end

function E.DefaultMatchups(class)
    return E.DEFAULT_MATCHUPS_BY_CLASS[class or E.MyClass()] or E.DEFAULT_MATCHUPS_BY_CLASS.MAGE
end

-- The live ratings row for your class (created from the defaults on first use)
function E.Matchups(class)
    class = class or E.MyClass()
    local all = E.P.matchupsByClass
    local row = all[class]
    if type(row) ~= "table" then row = {}; all[class] = row end
    for k, v in pairs(E.DefaultMatchups(class)) do
        if row[k] == nil then row[k] = v end
    end
    return row
end

E.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local DEFAULTS = {
    nameplates = {
        enabled = true,
        showHard = true,
        showRevenge = true,
        minTier = 2,            -- show the hard-matchup badge from this tier up
        anchor = "STRIP",       -- "STRIP" = beside the markers (EUI raid marker slot), or a corner, see Nameplates.lua ANCHORS
        x = 0, y = 2,
        size = 18,
        scale = 1,
        showPips = true,
        hideInInstances = true,
        showEasy = true,        -- raid "Diamond" marker art on easy matchups
        -- cross mark on players you just killed / who just killed you
        showCross = true,
        crossMinutes = 15,
        crossSize = 22,
        crossY = 0,
        -- raid marker (1 Star .. 8 Skull) drawn for each mark, picked in the Options tab
        icons = { kill = 8, hard = 7, easy = 3 },
        -- Cross / Diamond / Skull markers sit where a raid marker sits:
        -- "eui" follows EllesmereUI Nameplates' Raid Marker position/size/offset
        markerMode = "eui",
        markerX = 0, markerY = 0,
    },
    matchupsByClass = {},       -- [your class] = { [enemy class] = tier }, see E.Matchups
    levelDelta = 3,             -- +N levels over you = hard matchup
    easyLevelDelta = 5,         -- N levels under you = easy matchup (0 = off)
    flagSkull = true,           -- "??" level (skull) = hard matchup
    tracking = {
        battlegrounds = false,
        arenas = false,
        duels = false,
        recordEscapes = true,
    },
    revenge = {
        assistWindow = 10,      -- seconds before death: anyone who hit you is an assist
        markAssists = true,
        onKill = "downgrade",   -- "clear" | "downgrade" | "keep"
        alertChat = true,
        alertSound = true,
        sound = "RAID_WARNING", -- one of NP.SOUNDS (Nameplates.lua)
        alertThrottle = 120,    -- seconds per target
        accountWide = true,     -- revenge list shared by all your characters
        confirmSound = true,
    },
    meter = {
        enabled = true,
        autoShow = false,       -- never pop up by itself; open it when you want it
        autoHide = true,
        hideDelay = 20,
        locked = false,
        topSpells = 4,
        pos = nil,
    },
    browser = { pos = nil, sort = "lastSeen", sortDesc = true, tab = "nemesis" },
    recap = { pos = nil },
    options = { pos = nil },
    minimap = { show = true, angle = 135 },   -- MinimapButton.lua
    windowAlpha = 0.96,
    theme = "brown",            -- brown, gray, black or blue (Theme.lua)
    scale = 1,                  -- window size: 0.85, 1 or 1.15
    euiFont = false,            -- EllesmereUI's font instead of Inter
    maxEncounters = 400,
    fullTimelines = 150,        -- newest fights that keep their whole timeline
    debug = false,
}
E.DEFAULTS = DEFAULTS

local function DeepCopy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = DeepCopy(v) end
    return c
end
E.DeepCopy = DeepCopy

local function MergeDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = DeepCopy(v)
        elseif type(v) == "table" and type(dst[k]) == "table" then
            MergeDefaults(dst[k], v)
        end
    end
end

-------------------------------------------------------------------------------
--  Identity helpers
-------------------------------------------------------------------------------
E.myRealm = nil
E.myName = nil

function E.CharKey()
    return (E.myName or "?") .. "-" .. (E.myRealm or "?")
end

-- string.lower only knows A to Z. This also does Cyrillic and accented Latin
-- letters, so a search in small letters finds those names too. Korean and
-- Chinese have no capitals.
local SMALL, BIG = {}, {}
do
    local function utf8(c) return string.char(192 + floor(c / 64), 128 + c % 64) end
    local function pair(big, small) SMALL[utf8(big)], BIG[utf8(small)] = utf8(small), utf8(big) end
    for c = 0x410, 0x42F do pair(c, c + 32) end                          -- Cyrillic
    for c = 0x400, 0x40F do pair(c, c + 80) end
    pair(0x490, 0x491)                                                    -- Ukrainian G
    for c = 0xC0, 0xDE do if c ~= 0xD7 then pair(c, c + 32) end end       -- accented Latin
end

function E.Lower(s)
    s = s:lower()
    if s:find("[\195\208\210]") then s = s:gsub("[\195\208\210][\128-\191]", SMALL) end
    return s
end

-- Spaces are spelled out in name patterns: on some systems %s also matches byte
-- 160, which is half of a letter in Cyrillic, Korean and Chinese names.
function E.Trim(s) return (s:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")) end

-- WoW Forever: a player is "First Surname". Only the pair is unique; a first
-- name alone is not, and there is no realm (the realm APIs return ""). The
-- second value of UnitName / UnitFullName is the surname.
-- Keys: "First Surname" on Forever ("First" while the surname is unknown),
-- "Name-Realm" elsewhere and for the demo players.
function E.ParseName(name)
    name = E.PlainString(name)
    if not name then return nil end
    name = E.Trim(name)
    if name == "" then return nil end
    local first, rest = name:match("^([^ \t\r\n%-]+)[ \t\r\n%-]+(.+)$")
    if first then return first, rest end
    return name, nil
end

-- First name, surname (first names never contain spaces)
E.BaseName = E.ParseName

-- -> key, first name, realm (nil on Forever), surname
function E.MakeKey(name, realm, surname)
    local first, rest = E.ParseName(name)
    if not first then return nil end
    realm = E.PlainString(realm)
    if E.IS_FOREVER then
        surname = E.PlainString(surname) or rest
        if surname then return first .. " " .. surname, first, realm, surname end
        if realm then return first .. "-" .. realm:gsub(" +", ""), first, realm end
        return first, first
    end
    realm = (realm or rest or E.myRealm or ""):gsub(" +", "")
    return first .. "-" .. realm, first, realm
end

-- "Bob Smith" for a player record, a fight snapshot or a revenge entry
function E.FullName(rec)
    if type(rec) ~= "table" or not rec.name then return nil end
    if rec.surname and rec.surname ~= "" and not rec.name:find(" ", 1, true) then return rec.name .. " " .. rec.surname end
    return rec.name
end

-- Display name from a key alone
function E.KeyName(key)
    if type(key) ~= "string" then return nil end
    return key:match("^([^%-]+)%-") or key
end

function E.CapitalizeName(text)
    local first, rest = E.ParseName(text)
    if not first then return nil end
    local function Cap(w)
        w = E.Lower(w)
        local two = w:sub(1, 2)
        if BIG[two] then return BIG[two] .. w:sub(3) end
        return w:sub(1, 1):upper() .. w:sub(2)
    end
    return rest and (Cap(first) .. " " .. Cap(rest)) or Cap(first)
end

-- Known keys whose full name or first name is `text` (any capitals)
function E.FindPlayers(text)
    local out, seen = {}, {}
    local first, rest = E.ParseName(text)
    if not first then return out end
    local want = E.Lower(rest and (first .. " " .. rest) or first)
    local function Check(key, rec)
        if seen[key] then return end
        local full = E.Lower(E.FullName(rec) or E.KeyName(key))
        if full == want or (not rest and full:match("^[^ ]+") == want) then
            seen[key] = true
            out[#out + 1] = key
        end
    end
    for key, p in pairs(E.char.players) do Check(key, p) end
    for key, r in pairs(E.RevengeTable()) do Check(key, r) end
    table.sort(out)
    return out
end

-- Does a name the game printed ("Bob", "Bob Smith", "Bob-Smith") mean `info`?
-- The surname decides whenever both sides have one.
function E.SameName(info, name)
    local first, surname = E.ParseName(name)
    if not first or not info or info.name ~= first then return false end
    return not (E.IS_FOREVER and surname and info.surname) or info.surname == surname
end

-- Class colours (RAID_CLASS_COLORS / C_ClassColor), falling back to grey.
function E.ClassColor(class)
    if type(class) == "string" then
        local c = (C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class))
            or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
        if c then return c.r, c.g, c.b end
    end
    return 0.62, 0.62, 0.62
end

function E.ClassHex(class)
    local r, g, b = E.ClassColor(class)
    return format("ff%02x%02x%02x", floor(r * 255), floor(g * 255), floor(b * 255))
end

function E.LocalizedClass(class)
    if type(class) ~= "string" then return "Unknown" end
    local loc = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
    return loc or (class:sub(1, 1) .. class:sub(2):lower())
end

function E.FormatAgo(t)
    if not t then return "never" end
    local d = time() - t
    if d < 60 then return "just now" end
    if d < 3600 then return format("%dm ago", floor(d / 60)) end
    if d < 86400 then return format("%dh ago", floor(d / 3600)) end
    return format("%dd ago", floor(d / 86400))
end

-- "14 Dec 21:34", or "Today 21:34" / "Yesterday 21:34" (local time)
function E.FormatStamp(t)
    if not t then return "-" end
    local today = date("*t")
    local d = date("*t", t)
    local hm = format("%02d:%02d", d.hour, d.min)
    if d.year == today.year and d.yday == today.yday then return "Today " .. hm end
    local y = date("*t", time() - 86400)
    if d.year == y.year and d.yday == y.yday then return "Yesterday " .. hm end
    return date("%d %b", t):gsub("^0", "") .. " " .. hm
end

function E.FormatNumber(n)
    if type(n) ~= "number" then return "-" end
    if IsSecret(n) then return n end
    if n >= 1e6 then return format("%.2fM", n / 1e6) end
    if n >= 1e4 then return format("%.1fk", n / 1e3) end
    return tostring(floor(n + 0.5))
end

function E.FormatDuration(s)
    if type(s) ~= "number" then return "-" end
    return format("%d:%02d", floor(s / 60), floor(s % 60))
end

-------------------------------------------------------------------------------
--  Changing player keys: every fight, revenge entry and list follows.
-------------------------------------------------------------------------------
local function RenameIn(list, map)
    if type(list) ~= "table" then return end
    local seen, out = {}, {}
    for _, k in ipairs(list) do
        k = map[k] or k
        if not seen[k] then seen[k] = true; out[#out + 1] = k end
    end
    for i = #list, 1, -1 do list[i] = nil end
    for i, k in ipairs(out) do list[i] = k end
end

local function MergePlayer(q, p)
    for _, f in ipairs({ "wins", "losses", "escapes" }) do q[f] = (q[f] or 0) + (p[f] or 0) end
    for _, f in ipairs({ "lastSeen", "lastKilledMe", "lastKilledByMe", "lastFight" }) do
        if (p[f] or 0) > (q[f] or 0) then q[f] = p[f] end
    end
    if p.firstSeen and (not q.firstSeen or p.firstSeen < q.firstSeen) then q.firstSeen = p.firstSeen end
    for f, v in pairs(p) do if q[f] == nil then q[f] = v end end
end

local function MergeRevenge(a, b)
    a.deaths = (a.deaths or 0) + (b.deaths or 0)
    a.avenged = (a.avenged or 0) + (b.avenged or 0)
    if b.state == "ACTIVE" then a.state = "ACTIVE" end
    a.manual = a.manual or b.manual
    a.since = math.min(a.since or b.since or 0, b.since or a.since or 0)
    for _, f in ipairs({ "last", "lastAvenged" }) do
        if (b[f] or 0) > (a[f] or 0) then a[f] = b[f] end
    end
    for f, v in pairs(b) do if a[f] == nil then a[f] = v end end
end

-- Moves entries of t to their new keys; merge(kept, moved) joins two that meet.
local function RenameKeys(t, map, merge)
    if type(t) ~= "table" then return end
    local moved = {}
    for old, new in pairs(map) do
        if old ~= new and t[old] ~= nil then
            moved[#moved + 1] = { new, t[old] }
            t[old] = nil
        end
    end
    for _, m in ipairs(moved) do
        if t[m[1]] == nil then t[m[1]] = m[2] elseif merge then merge(t[m[1]], m[2]) end
    end
end

-- map: old key -> { key, name, surname }
local function ApplyRename(c, map, revenge)
    local keys = {}
    for old, to in pairs(map) do keys[old] = to.key end
    local function Name(rec, to)
        if rec then rec.name = to.name; rec.surname = to.surname or rec.surname end
    end
    RenameKeys(c.players, keys, MergePlayer)
    for _, to in pairs(map) do
        local p = c.players[to.key]
        if p then p.key = to.key; Name(p, to) end
    end
    for _, enc in ipairs(c.encounters) do
        for _, f in ipairs({ "enemies", "assists", "killed", "revenge", "deadOther" }) do RenameIn(enc[f], keys) end
        enc.primary = keys[enc.primary] or enc.primary
        enc.killer = keys[enc.killer] or enc.killer
        RenameKeys(enc.snapshot, keys)
        for _, to in pairs(map) do Name(type(enc.snapshot) == "table" and enc.snapshot[to.key], to) end
        for _, ev in ipairs(enc.events or {}) do
            ev.by = keys[ev.by] or ev.by
            ev.on = keys[ev.on] or ev.on
        end
    end
    for _, t in ipairs(revenge) do
        RenameKeys(t, keys, MergeRevenge)
        for _, to in pairs(map) do Name(t[to.key], to) end
    end
end

local TEST_SUFFIX = "%-EasyPvPTest$"

-- v9: keys were "First-X", X being your OWN surname (taken for a realm), so
-- two players sharing a first name met in one record, and a shared revenge
-- list didn't match between characters. Two players already merged can't be
-- told apart any more; the record keeps the surname seen last.
local function MigrateNames(db)
    if not E.IS_FOREVER then return end
    local function Target(key, rec)
        if key:find(TEST_SUFFIX) then return nil end
        local base = key:match("^(.-)%-[^%-]*$") or key
        local first, inKey = E.ParseName(base)
        local surname = inKey or (type(rec) == "table" and E.PlainString(rec.surname)) or nil
        if not first then return nil end
        return { key = E.MakeKey(first, nil, surname), name = first, surname = surname }
    end
    for _, c in pairs(db.chars) do
        if type(c) == "table" then
            c.players = c.players or {}; c.encounters = c.encounters or {}; c.revenge = c.revenge or {}
            local map = {}
            for key, p in pairs(c.players) do map[key] = Target(key, p) end
            -- fights and lists can name someone who has no player record
            local function Want(key, rec)
                if type(key) == "string" and not map[key] then map[key] = Target(key, rec) end
            end
            for _, enc in ipairs(c.encounters) do
                for key, s in pairs(enc.snapshot or {}) do Want(key, s) end
                for _, f in ipairs({ "enemies", "assists", "killed" }) do
                    for _, key in ipairs(enc[f] or {}) do Want(key) end
                end
                Want(enc.primary); Want(enc.killer)
            end
            for key, r in pairs(c.revenge) do Want(key, r) end
            ApplyRename(c, map, { c.revenge, db.nemesis })
            c.repairVersion = nil
        end
    end
    local map = {}
    for key, r in pairs(db.nemesis) do
        local to = key:find("-", 1, true) and Target(key, r)
        if to then map[key] = to end
    end
    ApplyRename({ players = {}, encounters = {} }, map, { db.nemesis })
end

-- A player stored before the surname was readable, now seen with one.
function E.AdoptSurname(first, surname, class)
    if not (E.IS_FOREVER and first and surname) then return end
    local key = E.MakeKey(first, nil, surname)
    local old = E.char.players[first]
    local r = E.RevengeTable()[first]
    if not old and not r then return end
    local known = (old and old.class) or (r and r.class)
    if known and class and known ~= class then return end     -- another player
    ApplyRename(E.char, { [first] = { key = key, name = first, surname = surname } }, { E.char.revenge, E.db.nemesis })
end

-- Timelines are by far the biggest part of the saved data: fights older than
-- the newest `keep` keep only their kills and deaths.
local function TrimTimelines(c, keep)
    local n = 0
    for i = #c.encounters, 1, -1 do
        local enc = c.encounters[i]
        if not enc.test then
            n = n + 1
            if n > keep then
                if enc.trimmed then return end          -- everything older is done
                if type(enc.events) == "table" and #enc.events > 0 then
                    local kept = {}
                    for _, ev in ipairs(enc.events) do
                        if ev.kind == "KILL" or ev.kind == "DEATH" then kept[#kept + 1] = ev end
                    end
                    enc.events = kept
                end
                enc.trimmed = true
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Database
-------------------------------------------------------------------------------
function E.InitDB()
    local db = _G.EasyPvPDB
    if type(db) ~= "table" then db = {}; _G.EasyPvPDB = db end
    db.version = db.version or 1
    db.profile = db.profile or {}
    MergeDefaults(db.profile, DEFAULTS)
    db.nemesis = db.nemesis or {}        -- account-wide revenge list: [key] = revenge state
    db.chars = db.chars or {}

    local ck = E.CharKey()
    local c = db.chars[ck]
    if type(c) ~= "table" then c = {}; db.chars[ck] = c end
    c.players = c.players or {}          -- [key] = player record
    c.encounters = c.encounters or {}    -- array, newest last
    c.revenge = c.revenge or {}          -- per-character revenge list
    c.nextID = c.nextID or 1

    -- v2: the meter no longer pops up on its own (feedback: consult it later)
    if (db.version or 1) < 2 then
        db.profile.meter.autoShow = false
        db.version = 2
    end
    -- v3: 60% opacity read as too see-through; default is now 82%
    if db.version < 3 then
        if db.profile.windowAlpha == 0.6 then db.profile.windowAlpha = 0.82 end
        db.version = 3
    end
    -- v4: the Revenge badge moves from the top-left corner (where EllesmereUI
    -- shows the faction / elite badge) into the marker strip
    if db.version < 4 then
        if db.profile.nameplates.anchor == "TOPLEFT" then db.profile.nameplates.anchor = "STRIP" end
        db.version = 4
    end
    -- v5: ratings are per your own class. The old single table was the Mage's.
    if db.version < 5 then
        if type(db.profile.matchups) == "table" then
            db.profile.matchupsByClass.MAGE = db.profile.matchups
            db.profile.matchups = nil
        end
        db.version = 5
    end
    -- v6: classes your class beats easily start as Easy (Diamond at any level).
    -- Only ratings still at their old default change; your own picks stay.
    if db.version < 6 then
        for class, row in pairs(db.profile.matchupsByClass or {}) do
            local was, now = V5_MATCHUPS[class], V6_MATCHUPS[class]
            if type(row) == "table" and was and now then
                for enemy, v in pairs(was) do
                    if row[enemy] == v then row[enemy] = now[enemy] end
                end
            end
        end
        db.version = 6
    end
    -- v7: researched WoW Forever defaults (see DEFAULT_MATCHUPS_BY_CLASS).
    -- Again only untouched ratings change.
    if db.version < 7 then
        for class, row in pairs(db.profile.matchupsByClass or {}) do
            local was, now = V6_MATCHUPS[class], E.DEFAULT_MATCHUPS_BY_CLASS[class]
            if type(row) == "table" and was and now then
                for enemy, v in pairs(was) do
                    if row[enemy] == v then row[enemy] = now[enemy] end
                end
            end
        end
        db.version = 7
    end
    -- v8: the bronze look has its own background strength; an untouched 82% follows
    if db.version < 8 then
        if db.profile.windowAlpha == 0.82 then db.profile.windowAlpha = 0.96 end
        db.version = 8
    end
    -- v9: players are kept by first name + surname
    if db.version < 9 then
        MigrateNames(db)
        -- a death without a named killer used to be saved as a loss
        for _, ch in pairs(db.chars) do
            for _, enc in ipairs(type(ch) == "table" and ch.encounters or {}) do
                if enc.outcome == "LOSS" and not enc.killer then enc.outcome = "DIED" end
            end
        end
        db.version = 9
    end

    E.db = db
    E.P = db.profile
    E.char = c
    E.debug = db.profile.debug
    TrimTimelines(c, db.profile.fullTimelines or 150)
end

-------------------------------------------------------------------------------
--  Player records
-------------------------------------------------------------------------------
-- info: { name, surname, realm, class, level, guild, race, faction, guid }
function E.TouchPlayer(info, mapID, x, y, zone)
    if not info then return nil end
    local key, name, realm, surname = E.MakeKey(info.name, info.realm, info.surname)
    if not key then return nil end
    if surname and not E.char.players[key] then E.AdoptSurname(name, surname, E.PlainString(info.class)) end
    local p = E.char.players[key]
    if not p then
        p = { key = key, name = name, realm = realm, wins = 0, losses = 0, escapes = 0, firstSeen = time() }
        E.char.players[key] = p
    end
    if E.PlainString(info.class) then p.class = info.class end
    local lvl = E.PlainNumber(info.level)
    if lvl and lvl ~= 0 then p.level = lvl end
    if info.guild ~= nil then p.guild = E.PlainString(info.guild) end
    if E.PlainString(info.race) then p.race = info.race end
    if E.PlainString(info.faction) then p.faction = info.faction end
    if surname then p.surname = surname end
    p.lastSeen = time()
    if zone then p.lastZone = zone end
    if mapID then p.lastMapID = mapID; p.lastX = x; p.lastY = y end
    return p
end

function E.GetPlayer(key)
    return key and E.char.players[key]
end

-------------------------------------------------------------------------------
--  Revenge state: nil | { state = "ACTIVE" | "AVENGED", since, deaths, avenged }
-------------------------------------------------------------------------------
function E.RevengeTable()
    if E.P.revenge.accountWide then return E.db.nemesis end
    return E.char.revenge
end

function E.GetRevenge(key)
    if not key then return nil end
    return E.RevengeTable()[key]
end

function E.SetRevenge(key, manual)
    if not key then return end
    local t = E.RevengeTable()
    local r = t[key]
    if not r then
        r = { since = time(), deaths = 0, avenged = 0 }
        t[key] = r
    end
    r.state = "ACTIVE"
    r.last = time()
    if manual then r.manual = true else r.deaths = (r.deaths or 0) + 1 end
    -- Keep a display copy so the account-wide list shows class/level on alts
    local p = E.char.players[key]
    if p then r.class = p.class; r.level = p.level; r.name = p.name; r.surname = p.surname; r.realm = p.realm; r.guild = p.guild end
    E.Fire("REVENGE_CHANGED", key)
end

function E.ClearRevenge(key)
    local t = E.RevengeTable()
    if key and t[key] then
        t[key] = nil
        E.Fire("REVENGE_CHANGED", key)
    end
end

function E.ClearAllRevenge()
    wipe(E.RevengeTable())
    E.Fire("REVENGE_CHANGED")
end

-- Called when you kill a revenge target.
function E.AvengeTarget(key)
    local r = E.GetRevenge(key)
    if not r then return false end
    r.avenged = (r.avenged or 0) + 1
    r.lastAvenged = time()
    local mode = E.P.revenge.onKill
    if mode == "clear" then
        E.RevengeTable()[key] = nil
    elseif mode == "downgrade" then
        r.state = "AVENGED"
    end
    E.Fire("REVENGE_CHANGED", key)
    return true
end

-- Hard-matchup evaluation. Returns tier (0..3), reasons table-free string.
function E.EvaluateMatchup(class, level)
    local P = E.P
    local tier = (class and E.Matchups()[class]) or 0
    local reason
    local myLevel = UnitLevel("player") or 0
    if level == -1 then
        if P.flagSkull then tier = 3; reason = "skull" end
    elseif type(level) == "number" and level > 0 and P.levelDelta > 0 and level - myLevel >= P.levelDelta then
        if tier < 3 then tier = 3 end
        reason = "level"
    elseif type(level) == "number" and level > 0 and (P.easyLevelDelta or 0) > 0 and myLevel - level >= P.easyLevelDelta then
        tier = -1
        reason = "lowlevel"
    end
    return tier, reason
end

-------------------------------------------------------------------------------
--  Encounters
-------------------------------------------------------------------------------
function E.AddEncounter(enc)
    local c = E.char
    enc.id = c.nextID
    c.nextID = c.nextID + 1
    c.encounters[#c.encounters + 1] = enc
    -- demo fights neither count nor push out real ones
    local maxN, real = E.P.maxEncounters or 400, 0
    for _, e in ipairs(c.encounters) do if not e.test then real = real + 1 end end
    local i = 1
    while real > maxN and i <= #c.encounters do
        if c.encounters[i].test then i = i + 1 else tremove(c.encounters, i); real = real - 1 end
    end
    TrimTimelines(c, E.P.fullTimelines or 150)
    E.Fire("ENCOUNTER_ADDED", enc)
    return enc
end

local function Has(list, key)
    for _, k in ipairs(list or {}) do if k == key then return true end end
    return false
end

-- The result against ONE player of a fight:
-- WIN | LOSS | TRADE | ESCAPE | OTHER (someone else killed them) | DIED
function E.ResultFor(enc, key)
    if not enc then return nil end
    local killed = Has(enc.killed, key)
    local lost = enc.killer == key or Has(enc.assists, key)
    if enc.killer and enc.outcome ~= "LOSS" and enc.outcome ~= "TRADE" then lost = false end
    if killed then return lost and "TRADE" or "WIN" end
    if lost then return "LOSS" end
    if Has(enc.deadOther, key) then return "OTHER" end
    -- you died and nobody is named (older fights called that a loss)
    if not enc.killer and (enc.outcome == "DIED" or enc.outcome == "LOSS") then return "DIED" end
    return "ESCAPE"
end

function E.GetEncounter(id)
    local list = E.char.encounters
    for i = #list, 1, -1 do
        if list[i].id == id then return list[i] end
    end
end

function E.EncountersForPlayer(key, out)
    out = out or {}
    wipe(out)
    local list = E.char.encounters
    for i = #list, 1, -1 do
        local enc = list[i]
        if enc.enemies then
            for _, k in ipairs(enc.enemies) do
                if k == key then out[#out + 1] = enc; break end
            end
        end
    end
    return out
end

-------------------------------------------------------------------------------
--  Location
-------------------------------------------------------------------------------
function E.GetLocation()
    local zone = GetRealZoneText and GetRealZoneText() or nil
    local sub = GetSubZoneText and GetSubZoneText() or nil
    if sub and sub ~= "" and sub ~= zone then zone = (zone or "") .. " - " .. sub end
    local mapID, x, y
    if C_Map and C_Map.GetBestMapForUnit then
        mapID = E.PlainNumber(C_Map.GetBestMapForUnit("player"))
        if mapID and C_Map.GetPlayerMapPosition then
            local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if ok and pos and pos.GetXY then
                local px, py = pos:GetXY()
                if E.PlainNumber(px) and E.PlainNumber(py) then x, y = px, py end
            end
        end
    end
    return zone, mapID, x, y
end

-- Is this place tracked? Returns false in BGs/arenas unless toggled on.
function E.IsTrackedArea()
    local inInstance, itype = IsInInstance()
    if inInstance then
        if itype == "pvp" then return E.P.tracking.battlegrounds, "pvp" end
        if itype == "arena" then return E.P.tracking.arenas, "arena" end
        return false, itype
    end
    return true, "world"
end

-------------------------------------------------------------------------------
--  Slash commands
-------------------------------------------------------------------------------
local HELP = {
    "|cffe0484c/epvp|r - toggle the Nemesis browser",
    "|cffe0484c/epvp meter|r - toggle the mini fight meter",
    "|cffe0484c/epvp recap|r - open the last fight recap",
    "|cffe0484c/epvp options|r - settings (matchups, badges, alerts)",
    "|cffe0484c/epvp revenge <name>|r - mark a player (or your target) as Revenge",
    "|cffe0484c/epvp test|r - inject mock fights; |cffe0484c/epvp test clear|r removes them",
    "|cffe0484c/epvp debug|r - toggle debug output",
}

local function SlashHandler(msg)
    msg = E.Trim(msg or "")
    local cmd, rest = msg:match("^([^ ]*) *(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" or cmd == "browser" or cmd == "show" then
        E.Fire("TOGGLE_BROWSER")
    elseif cmd == "meter" then
        E.Fire("TOGGLE_METER")
    elseif cmd == "recap" or cmd == "last" then
        local list = E.char.encounters
        local last = list[#list]
        if last then E.Fire("OPEN_RECAP", nil, last.id) else E.Print("No fights recorded yet.") end
    elseif cmd == "options" or cmd == "config" or cmd == "settings" or cmd == "opt" then
        E.Fire("TOGGLE_OPTIONS")
    elseif cmd == "test" then
        if rest:lower() == "clear" then E.Fire("TEST_CLEAR") else E.Fire("TEST_RUN") end
    elseif cmd == "revenge" then
        E.Fire("MANUAL_REVENGE", rest)
    elseif cmd == "debug" then
        E.P.debug = not E.P.debug
        E.debug = E.P.debug
        E.Print("debug %s", E.debug and "on" or "off")
    elseif cmd == "status" then
        E.Print("backend: %s, tracking: %s", E.Tracker and E.Tracker.backend or "?", tostring((E.IsTrackedArea())))
    else
        for _, line in ipairs(HELP) do DEFAULT_CHAT_FRAME:AddMessage(line) end
    end
end

SLASH_EASYPVP1 = "/easypvp"
SLASH_EASYPVP2 = "/epvp"
SlashCmdList.EASYPVP = SlashHandler

-------------------------------------------------------------------------------
--  "Are you sure": yes is the word on the button
-------------------------------------------------------------------------------
function E.Confirm(title, message, yes, onConfirm)
    E.Theme.Confirm(title, message, yes, onConfirm)
end

-------------------------------------------------------------------------------
--  Lifecycle
-------------------------------------------------------------------------------
E.RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    -- On Forever the second value is your surname; there it only tells your own
    -- characters apart in the saved data (E.CharKey) and is never an enemy's realm.
    local n, realm = UnitFullName("player")
    E.myName = E.PlainString(n) or E.PlainString((UnitName("player"))) or "Player"
    E.myRealm = E.PlainString(realm) or (GetNormalizedRealmName and E.PlainString(GetNormalizedRealmName())) or (GetRealmName and GetRealmName():gsub("%s+", "")) or "?"
    E.InitDB()
    E.Fire("DB_READY")
end)

E.RegisterEvent("PLAYER_LOGIN", function()
    -- Realm can be missing at ADDON_LOADED on some clients: fix the key late.
    local _, realm = UnitFullName("player")
    realm = E.PlainString(realm)
    if realm and realm ~= E.myRealm and E.db then
        local oldKey = E.CharKey()
        E.myRealm = realm
        local newKey = E.CharKey()
        if E.db.chars[oldKey] and not E.db.chars[newKey] then
            E.db.chars[newKey] = E.db.chars[oldKey]
            E.db.chars[oldKey] = nil
        end
        E.InitDB()
    end
    E.Fire("LOGIN")
end)

E.RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if #afterCombat == 0 then return end
    local queue = afterCombat
    afterCombat = {}
    for i = 1, #queue do
        local ok, err = pcall(queue[i])
        if not ok then E.ReportError("after combat", err) end
    end
end)
