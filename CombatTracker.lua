-------------------------------------------------------------------------------
--  EasyPvP / CombatTracker.lua
--  Encounter state machine: IDLE -> ACTIVE -> FINISHING -> IDLE.
--
--  WoW Forever 1.60 (the 12.x engine) keeps the combat log closed to addons,
--  so fights are read from what the engine does hand out:
--    - enemy players: nameplate / target / focus / mouseover units
--    - damage: C_DamageMeter sessions, one per stretch of combat, read once
--      their values stop being secret after combat
--    - killer + killing blow: C_DeathRecap events
--    - your kills: PARTY_KILL, honor-kill chat lines, and players seen dead
--      whom you damaged
--    - your casts: UNIT_SPELLCAST_SENT / _SUCCEEDED / _INTERRUPTED. Casts of
--      enemies are secret except for a few spells the engine exempts, and
--      auras are secret in combat; a fight where that happened says so
--      (hiddenCasts / hiddenAuras)
--    - hits on you, misses and immunes: UNIT_COMBAT
--
--  An enemy only stays in the fight when something happened between you: damage,
--  a cast, a kill (see Touched). Being targeted or walking past is not a fight.
--
--  Every value the engine may hand back secret goes through E.Plain* guards
--  before Lua compares, indexes or adds it.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E

local Tr = {}
E.Tracker = Tr

local type, pairs, ipairs, pcall, tostring = type, pairs, ipairs, pcall, tostring
local GetTime, time, floor, max, min, wipe = GetTime, time, math.floor, math.max, math.min, wipe
local IsSecret, Plain, PlainString, PlainNumber, PlainBool = E.IsSecret, E.Plain, E.PlainString, E.PlainNumber, E.PlainBool

local HAS_DM = type(C_DamageMeter) == "table" and Enum and Enum.DamageMeterType ~= nil
Tr.backend = HAS_DM and "damagemeter" or "basic"

-- PLAYER_REGEN_DISABLED comes a moment before InCombatLockdown() says yes, and
-- the first hits land in that moment
local fighting = false
local function InCombat() return fighting or InCombatLockdown() end

-------------------------------------------------------------------------------
--  Spell categories (base spell IDs, resolved to localized names at login so
--  every rank matches).
--  kind: CC | SLOW | INTERRUPT | DEFENSIVE | COOLDOWN (offensive or mana)
-------------------------------------------------------------------------------
local CATEGORY_IDS = {
    -- Mage
    [118] = "CC", [122] = "CC", [120] = "SLOW", [2139] = "INTERRUPT", [1953] = "DEFENSIVE",
    [11958] = "DEFENSIVE", [45438] = "DEFENSIVE", [1463] = "DEFENSIVE", [11426] = "DEFENSIVE",
    [543] = "DEFENSIVE", [6143] = "DEFENSIVE", [12042] = "COOLDOWN", [12043] = "COOLDOWN",
    [12051] = "COOLDOWN", [11113] = "SLOW", [12355] = "CC",
    -- Rogue
    [1766] = "INTERRUPT", [1776] = "CC", [6770] = "CC", [2094] = "CC", [1833] = "CC", [408] = "CC",
    [1856] = "DEFENSIVE", [5277] = "DEFENSIVE", [2983] = "DEFENSIVE", [14185] = "DEFENSIVE",
    [14177] = "COOLDOWN",
    -- Warlock
    [5782] = "CC", [5484] = "CC", [6789] = "CC", [6358] = "CC", [19244] = "INTERRUPT",
    [710] = "CC", [18708] = "DEFENSIVE", [18223] = "SLOW",
    -- Priest
    [8122] = "CC", [15487] = "INTERRUPT", [605] = "CC", [17] = "DEFENSIVE", [9484] = "CC",
    [10060] = "COOLDOWN", [586] = "DEFENSIVE", [15286] = "DEFENSIVE",
    -- Paladin
    [853] = "CC", [642] = "DEFENSIVE", [1022] = "DEFENSIVE", [498] = "DEFENSIVE",
    [1044] = "DEFENSIVE", [20066] = "CC", [633] = "DEFENSIVE",
    -- Shaman
    [8042] = "INTERRUPT", [8177] = "DEFENSIVE", [8056] = "SLOW", [2484] = "SLOW", [16188] = "DEFENSIVE",
    -- Druid
    [339] = "CC", [5211] = "CC", [2637] = "CC", [22812] = "DEFENSIVE", [16979] = "INTERRUPT",
    [9005] = "CC", [22570] = "CC", [29166] = "COOLDOWN", [17116] = "DEFENSIVE",
    -- Warrior
    [100] = "CC", [20252] = "CC", [1715] = "SLOW", [12323] = "SLOW", [6552] = "INTERRUPT", [72] = "INTERRUPT",
    [5246] = "CC", [12809] = "CC", [871] = "DEFENSIVE", [18499] = "DEFENSIVE", [20230] = "DEFENSIVE",
    [676] = "CC", [5530] = "CC",
    -- Hunter
    [19503] = "CC", [1499] = "CC", [19386] = "CC", [5116] = "SLOW", [2974] = "SLOW", [19263] = "DEFENSIVE",
    [5384] = "DEFENSIVE", [19577] = "CC", [24394] = "CC", [781] = "DEFENSIVE",
    -- Racials / items
    [7744] = "DEFENSIVE", [20589] = "DEFENSIVE", [20594] = "DEFENSIVE", [20549] = "CC",
    [26297] = "COOLDOWN", [20572] = "COOLDOWN", [20600] = "DEFENSIVE",
    [5024] = "DEFENSIVE", [13237] = "CC", [4068] = "CC",
    -- PvP trinkets (Insignia), by class; other ranks match by name
    [5579] = "DEFENSIVE", [23273] = "DEFENSIVE", [23274] = "DEFENSIVE", [23276] = "DEFENSIVE", [23277] = "DEFENSIVE",
}
local categoryByName = {}

local function SpellName(id)
    if type(id) ~= "number" or IsSecret(id) then return nil end
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, id)
        if ok then return PlainString(n) end
    elseif GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id)
        if ok then return PlainString(n) end
    end
end
Tr.SpellName = SpellName

local function SpellIcon(id)
    if type(id) ~= "number" or IsSecret(id) then return nil end
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, id)
        if ok then return Plain(t) end
    elseif GetSpellTexture then
        local ok, t = pcall(GetSpellTexture, id)
        if ok then return Plain(t) end
    end
end
Tr.SpellIcon = SpellIcon

local function BuildCategories()
    for id, kind in pairs(CATEGORY_IDS) do
        local n = SpellName(id)
        if n then categoryByName[n] = kind end
    end
end

local function CategoryOf(spellID, spellName)
    local k = spellID and CATEGORY_IDS[spellID]
    if k then return k end
    return spellName and categoryByName[spellName]
end
Tr.CategoryOf = CategoryOf

-- The engine names auto attacks "Attack" (spell 88163, SWING_DAMAGE_SPELL_ID);
-- the death recap gives them no name at all.
local SWING_ID = 88163
local function SwingName() return SpellName(SWING_ID) or "Melee" end

-------------------------------------------------------------------------------
--  Unit reading
-------------------------------------------------------------------------------
local myFaction

-- Name, realm, surname. Forever's second value is the surname, and there are
-- no realms (see Core.lua, Identity helpers).
local function UnitNames(unit)
    local name, second = UnitName(unit)
    name, second = PlainString(name), PlainString(second)
    if not name then return nil end
    if E.IS_FOREVER then return name, nil, second end
    return name, second
end

-- Enemy player info for a unit token, or nil. Never errors on secret values.
local function ReadUnit(unit)
    if not unit or not UnitExists(unit) then return nil end
    if not PlainBool(UnitIsPlayer(unit)) then return nil end
    if PlainBool(UnitIsUnit(unit, "player")) ~= false then return nil end
    if not PlainBool(UnitCanAttack("player", unit)) then return nil end
    local name, realm, surname = UnitNames(unit)
    if not name then return nil end
    local info = { guid = PlainString(UnitGUID(unit)) }
    info.key, info.name, info.realm, info.surname = E.MakeKey(name, realm, surname)
    local _, class = UnitClass(unit)
    info.class = PlainString(class)
    info.level = PlainNumber(UnitLevel(unit))
    local guild = GetGuildInfo(unit)
    info.guild = PlainString(guild) or false
    local _, race = UnitRace(unit)
    info.race = PlainString(race)
    info.faction = PlainString((UnitFactionGroup(unit)))
    return info
end
Tr.ReadUnit = ReadUnit

local function UnitKey(unit)
    local name, realm, surname = UnitNames(unit)
    return name and (E.MakeKey(name, realm, surname)) or nil
end
Tr.UnitKey = UnitKey

-- Recently seen enemy players, for names in the death recap and the meter.
local seenByKey, seenByGUID = {}, {}
local SEEN_TTL = 600

local function RememberSeen(info)
    if not info or not info.key then return end
    -- a record or revenge entry from before the surname was known is this player's
    if info.surname then E.AdoptSurname(info.name, info.surname, info.class) end
    info.seenAt = GetTime()
    seenByKey[info.key] = info
    if info.guid then seenByGUID[info.guid] = info end
end
Tr.RememberSeen = RememberSeen

-- By GUID, else by name. A name without a surname only counts when one single
-- player seen lately has it.
local function LookupSeen(name, guid)
    local function Fresh(info) return info and GetTime() - (info.seenAt or 0) < SEEN_TTL and info or nil end
    local info = Fresh(guid and seenByGUID[guid])
    if info or not name then return info end
    local found
    for _, i in pairs(seenByKey) do
        if Fresh(i) and E.SameName(i, name) then
            if found then return nil end
            found = i
        end
    end
    return found
end

-- A busy city shows thousands of players: who was not seen for half an hour is
-- forgotten. An open fight has its own list of enemies.
local FORGET = 1800
local closedDead = {}      -- [key] = when a fight they died in was closed
function Tr.ForgetOld()
    local now = GetTime()
    for _, list in ipairs({ seenByKey, seenByGUID }) do
        for k, info in pairs(list) do if now - (info.seenAt or 0) > FORGET then list[k] = nil end end
    end
    for k, at in pairs(closedDead) do if now - at > FORGET then closedDead[k] = nil end end
end
C_Timer.NewTicker(300, Tr.ForgetOld)

-------------------------------------------------------------------------------
--  Duels
-------------------------------------------------------------------------------
local duelActive = false

local function IsDuelLike(info, unit)
    if duelActive then return true end
    if info and info.faction and myFaction and info.faction == myFaction then
        -- Same faction outside a duel only happens in free-for-all areas.
        if unit and UnitIsPVPFreeForAll and PlainBool(UnitIsPVPFreeForAll(unit)) then return false end
        return true
    end
    return false
end

-------------------------------------------------------------------------------
--  Encounter state
-------------------------------------------------------------------------------
Tr.cur = nil
local cur
local finishing = false
local recapPending = false
local sessionID          -- the damage meter's id for the latest stretch of combat, when it told us

-- Fights that ended while the meter still hid their numbers, and then new
-- combat began. They are saved when the numbers can be read by session id.
local parked = {}
-- The meter can go on in the session of a parked fight: then both read it
local function MarkShared()
    if not cur or not sessionID then return end
    for _, enc in ipairs(parked) do
        if enc.segments[#enc.segments].id == sessionID then enc.shared, cur.shared = true, true end
    end
end

local function AggAdd(agg, spellID, spellName, amount)
    local key = spellName or SpellName(spellID) or (spellID and tostring(spellID)) or SwingName()
    local a = agg[key]
    if not a then
        a = { name = key, id = spellID, icon = SpellIcon(spellID), total = 0 }
        agg[key] = a
    end
    a.total = a.total + amount
    return a
end

-- Your casts in the seconds before a fight is recognised (the opener lands
-- before the enemy counts as engaged); added to the timeline when it starts.
local preCasts = {}
local PRE_WINDOW = 8
local deathAt             -- when you died last
local AddPreCasts, AddEvent, BaselineAuras   -- defined with the timeline

local petNames, petGUIDs = {}, {}      -- pets you had this session: one can be gone when the fight is saved
local function NotePet()
    if not UnitExists("pet") then return end
    local name, guid = PlainString((UnitName("pet"))), PlainString(UnitGUID("pet"))
    if name then petNames[name] = true end
    if guid then petGUIDs[guid] = true end
end

-- at: when it began, if that was before now
local function StartEncounter(reason, at)
    NotePet()
    local zone, mapID, x, y = E.GetLocation()
    cur = {
        startTime = at or GetTime(),
        startStamp = time() - floor(GetTime() - (at or GetTime()) + 0.5),
        enemies = {},      -- [key] = info
        order = {},        -- keys in engage order
        byGUID = {},       -- [guid] = key
        touched = {},      -- [key] = true: something happened between you and them
        onMe = {},         -- [key] = true: had you targeted (counts only while damage can't be read)
        first = {},        -- [key] = when they joined
        active = {},       -- [key] = last time they had to do with the fight
        dead = {},         -- [key] = how we know: killingblow | honor | died | seen
        deadAt = {},
        segments = { { id = sessionID } },   -- one per stretch of combat, see Damage
        events = {},       -- timeline
        casts = {},        -- [spell name] = your casts
        usedBefore = {},   -- names of what you used on yourself just before it began
        hitsTaken = 0, critsTaken = 0,
        zone = zone, mapID = mapID, x = x, y = y,
        reason = reason,
    }
    Tr.cur = cur
    MarkShared()
    AddPreCasts()
    BaselineAuras()
    E.Fire("ENCOUNTER_STARTED", cur)
    if E.debug then E.Print("encounter started (%s)", tostring(reason)) end
end

local function AddEnemy(info)
    local key = info.key
    cur.enemies[key] = info
    cur.order[#cur.order + 1] = key
    cur.primary = cur.primary or key
    cur.first[key] = GetTime()
    if info.guid then cur.byGUID[info.guid] = key end
    -- someone new only becomes a player record once the fight is saved
    if E.GetPlayer(key) then E.TouchPlayer(info, cur.mapID, cur.x, cur.y, cur.zone) end
end

-- This enemy had to do with the fight just now: the fight's length goes by it
local function Active(key)
    if cur and key and cur.enemies[key] then cur.active[key] = GetTime() end
end

local function Touch(key)
    if cur and key then
        cur.touched[key] = true
        Active(key)
    end
end

local function Engage(info, unit, onMe)
    if not info or not info.key then return end
    if not E.IsTrackedArea() then return end
    if IsDuelLike(info, unit) and not E.P.tracking.duels then return end
    if not cur then StartEncounter("engage") end
    local key = info.guid and cur.byGUID[info.guid] or info.key
    local old = cur.enemies[key]
    if not old then
        AddEnemy(info)
        if unit then BaselineAuras(unit, key) end
        Active(key)
        E.Fire("ENCOUNTER_UPDATE", cur)
    else
        -- refresh what is newly readable
        old.level = info.level or old.level
        old.class = info.class or old.class
        old.guild = info.guild or old.guild
        if info.guid and not old.guid then old.guid = info.guid; cur.byGUID[info.guid] = key end
    end
    if onMe then
        cur.onMe[key] = true
        Active(key)
    end
end
Tr.Engage = Engage

-- Is the unit fighting us (or us it)? -> engaged, it has us targeted
local function IsEngaged(unit)
    local onMe = PlainBool(UnitIsUnit(unit .. "target", "player"))
    if onMe then return true, true end
    if InCombat() and (PlainBool(UnitIsUnit(unit, "target")) or PlainBool(UnitIsUnit(unit, "focus"))) then
        -- whom it targets can be hidden (nil): then being your target has to do
        return true, onMe == nil
    end
    return false
end

local SCAN_UNITS = { "target", "focus", "mouseover", "targettarget" }
local function ForEachCandidate(fn)
    for i = 1, #SCAN_UNITS do
        if UnitExists(SCAN_UNITS[i]) then fn(SCAN_UNITS[i]) end
    end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) then fn(u) end
    end
end

-- Dead for real: a Hunter's Feign Death also reads as dead.
local function IsReallyDead(unit)
    if not PlainBool(UnitIsDeadOrGhost(unit)) then return false end
    if UnitIsFeignDeath and PlainBool(UnitIsFeignDeath(unit)) then return false end
    return true
end

-- The key of an enemy of this fight, by unit
local function EnemyKeyOf(unit)
    if not cur or not unit or not UnitExists(unit) then return nil end
    if not PlainBool(UnitIsPlayer(unit)) then return nil end
    local guid = PlainString(UnitGUID(unit))
    local key = guid and cur.byGUID[guid] or UnitKey(unit)
    if key and cur.enemies[key] then return key end
end

-- How sure a death is yours: a killing blow and an honorable kill always are,
-- a corpse only when you damaged that player (decided in Finish).
local PROOF = { seen = 1, died = 1, honor = 2, killingblow = 3 }
local KILL_TEXT = { seen = "Killed", died = "Killed", honor = "Honorable kill", killingblow = "Killing blow" }

local function MarkEnemyDead(key, how)
    if not cur or not key or not cur.enemies[key] then return end
    local was = cur.dead[key]
    if was then
        if PROOF[how] > PROOF[was] then
            cur.dead[key] = how
            for _, ev in ipairs(cur.events) do
                if ev.kind == "KILL" and ev.on == key then ev.spell = KILL_TEXT[how] end
            end
        end
        return
    end
    cur.dead[key] = how
    cur.deadAt[key] = GetTime()
    Active(key)
    AddEvent({ dir = "out", kind = "KILL", on = key, spell = KILL_TEXT[how] })
    if E.debug then E.Print("enemy down: %s (%s)", key, how) end
    E.Fire("ENCOUNTER_UPDATE", cur)
end

-- A Hunter seen dead who is up again was only feigning
local function UnmarkFeigned(key, unit)
    if PROOF[cur.dead[key] or "honor"] > 1 or cur.enemies[key].class ~= "HUNTER" then return end
    if PlainBool(UnitIsDeadOrGhost(unit)) ~= false then return end
    cur.dead[key], cur.deadAt[key] = nil, nil
    for i = #cur.events, 1, -1 do
        if cur.events[i].kind == "KILL" and cur.events[i].on == key then table.remove(cur.events, i) end
    end
end

-- Did you cast at this player in the last seconds? Then a corpse nobody saw
-- fighting (killed with one spell) is a fight too.
local function JustAttacked(key)
    if cur and cur.touched[key] then return true end
    for _, c in ipairs(preCasts) do
        if c.on == key and GetTime() - c.at <= PRE_WINDOW and c.at > (closedDead[key] or 0) then return true end
    end
    return false
end

local function Scan()
    NotePet()
    ForEachCandidate(function(unit)
        local key = EnemyKeyOf(unit)
        if key then
            if IsReallyDead(unit) then MarkEnemyDead(key, "seen") return end
            if cur.dead[key] then UnmarkFeigned(key, unit) end
        end
        if not InCombat() then return end
        local info = ReadUnit(unit)
        if info then
            RememberSeen(info)
            if not PlainBool(UnitIsDeadOrGhost(unit)) then
                local engaged, onMe = IsEngaged(unit)
                if engaged then Engage(info, unit, onMe) end
            elseif IsReallyDead(unit) and JustAttacked(info.key) then
                Engage(info, unit)
                MarkEnemyDead(EnemyKeyOf(unit), "seen")
            end
        end
    end)
end

-------------------------------------------------------------------------------
--  Damage. The meter keeps one session per stretch of combat, and its numbers
--  are secret until combat ends. A fight can span several stretches: each one
--  is a segment here, read as soon as it is readable, by the meter's session id
--  where we know it.
-------------------------------------------------------------------------------
local function DMSession(meterType, id)
    if not HAS_DM or not meterType then return nil end
    if id and C_DamageMeter.GetCombatSessionFromID then
        local ok, s = pcall(C_DamageMeter.GetCombatSessionFromID, id, meterType)
        return ok and s or nil
    end
    if not C_DamageMeter.GetCombatSessionFromType then return nil end
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, meterType)
    return ok and s or nil
end

local function DMSpells(meterType, id, guid, creatureID)
    -- nothing back = no rows; a call that failed says nothing (nil)
    local ok, sd
    if id and C_DamageMeter.GetCombatSessionSourceFromID then
        ok, sd = pcall(C_DamageMeter.GetCombatSessionSourceFromID, id, meterType, guid, creatureID)
    else
        ok, sd = pcall(C_DamageMeter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current, meterType, guid, creatureID)
    end
    if not ok then return nil end
    return sd and sd.combatSpells or {}
end

-- The player can switch the game's damage meter off: then there is no data
local function MeterUsable()
    if not HAS_DM then return false end
    if C_CVar and C_CVar.GetCVarBool then
        local ok, on = pcall(C_CVar.GetCVarBool, "damageMeterEnabled")
        if ok and on == false then return false end
    end
    if not C_DamageMeter.IsDamageMeterAvailable then return true end
    local ok, usable = pcall(C_DamageMeter.IsDamageMeterAvailable)
    return not ok or usable ~= false
end

-- Your own name, asked once: every meter row is compared with it
local me
local function IsMe(name)
    if not me then
        local first, _, surname = UnitNames("player")
        if not first then return false end
        me = { name = first, surname = surname }
    end
    return name ~= nil and E.SameName(me, name)
end

-- One spell row in plain values, or nil when the game still hides it
local function PlainRow(sp)
    local det = sp.combatSpellDetails
    if IsSecret(sp.totalAmount) or IsSecret(sp.spellID) or (det and IsSecret(det.unitName)) then return nil end
    return {
        id = PlainNumber(sp.spellID), amount = PlainNumber(sp.totalAmount) or 0,
        unit = det and PlainString(det.unitName), class = det and PlainString(det.unitClassFilename),
        isPet = det and PlainBool(det.isPet), isMob = det and PlainBool(det.isMob),
    }
end

-- Everything one session says about you: raw = { taken = rows, dealt = rows }.
-- nil when it can't be read (yet). An empty session is a real zero.
local function ReadSession(id)
    if not MeterUsable() then return nil end
    local T = Enum.DamageMeterType
    local taken, enemies = DMSession(T.DamageTaken, id), DMSession(T.EnemyDamageTaken, id)
    if not taken or not enemies or IsSecret(taken.totalAmount) or IsSecret(enemies.totalAmount) then return nil end
    local raw = { taken = {}, dealt = {} }
    local mine = DMSpells(T.DamageTaken, id, UnitGUID("player"))
    if not mine then return nil end
    for _, sp in ipairs(mine) do
        local row = PlainRow(sp)
        if not row then return nil end
        raw.taken[#raw.taken + 1] = row
    end
    -- The DamageDone rows carry no target, so (like EllesmereUI Damage Meters'
    -- target breakdown) read EnemyDamageTaken: one source per enemy, each
    -- listing who hit it with what.
    for _, src in ipairs(enemies.combatSources or {}) do
        if IsSecret(src.name) or IsSecret(src.sourceGUID) then return nil end
        local guid = PlainString(src.sourceGUID)
        local isPlayer
        if guid then isPlayer = guid:find("^Player%-") ~= nil else isPlayer = PlainString(src.classFilename) ~= nil end
        if isPlayer then
            local attackers = DMSpells(T.EnemyDamageTaken, id, src.sourceGUID, src.sourceCreatureID)
            if not attackers then return nil end
            for _, sp in ipairs(attackers) do
                local det = sp.combatSpellDetails
                local who = det and det.unitName
                if IsSecret(who) then return nil end
                -- only you and your pet: a big fight has thousands of rows of others
                if IsMe(who) or (who and petNames[who]) then
                    local row = PlainRow(sp)
                    if not row then return nil end
                    row.victim, row.victimGUID = PlainString(src.name), guid
                    raw.dealt[#raw.dealt + 1] = row
                end
            end
        end
    end
    return raw
end

-- Is `new` the same session as `old`, read again later? Only asked when the
-- meter never told us its id: totals of one session never shrink.
local function Continues(old, new)
    for _, list in ipairs({ "taken", "dealt" }) do
        local sums = {}
        for _, r in ipairs(new[list]) do
            local k = tostring(r.id) .. "|" .. tostring(r.unit) .. "|" .. tostring(r.victim)
            sums[k] = (sums[k] or 0) + r.amount
        end
        for _, r in ipairs(old[list]) do
            local k = tostring(r.id) .. "|" .. tostring(r.unit) .. "|" .. tostring(r.victim)
            sums[k] = (sums[k] or 0) - r.amount
        end
        for _, left in pairs(sums) do if left < -0.5 then return false end end
    end
    return true
end

local lastRaw, lastID      -- the newest session of the fight before, and its id

-- What a session gained since `old` was read from it
local function Since(old, new)
    local had = {}
    local function K(r) return tostring(r.id) .. "|" .. tostring(r.unit) .. "|" .. tostring(r.victim) end
    local out = {}
    for _, list in ipairs({ "taken", "dealt" }) do
        wipe(had)
        for _, r in ipairs(old[list]) do had[K(r)] = (had[K(r)] or 0) + r.amount end
        out[list] = {}
        for _, r in ipairs(new[list]) do
            local before = min(had[K(r)] or 0, r.amount)
            if before > 0 then had[K(r)] = had[K(r)] - before end
            if r.amount > before then
                local c = {}
                for k, v in pairs(r) do c[k] = v end
                c.amount = r.amount - before
                out[list][#out[list] + 1] = c
            end
        end
    end
    return out
end

-- Reads what is readable now. True when nothing is missing any more.
local function ReadSegments(enc)
    local complete = true
    local n = #enc.segments
    for i, seg in ipairs(enc.segments) do
        local raw, full
        if seg.id then raw = ReadSession(seg.id) end
        if not raw and i == n and not enc.parked then raw = ReadSession(nil) end     -- the newest one is also the current one
        -- you were hit, yet the session has nobody in it: that is no real zero
        if raw and (seg.hits or 0) > 0 and #raw.taken + #raw.dealt == 0 then raw = nil end
        -- without an id, "current" can already be the next session, or still the one of the fight before
        if raw and not seg.id then
            if seg.raw and not Continues(seg.raw, raw) then raw = nil
            elseif lastRaw and Continues(lastRaw, raw) and Continues(raw, lastRaw) then raw = { taken = {}, dealt = {} } end
        end
        if raw and seg.id and seg.id == lastID and lastRaw and not enc.shared then full, raw = raw, Since(lastRaw, raw) end     -- goes on in the session of the fight before
        if raw then
            local before = enc.segments[i - 1]
            if not seg.id and before and not before.id and before.raw and #before.raw.taken + #before.raw.dealt > 0
                    and Continues(before.raw, raw) then
                before.raw = { taken = {}, dealt = {} }
            end
            seg.raw, seg.full = raw, full or raw
        end
        if not seg.raw then complete = false end
    end
    return complete
end

local function NewSegment()
    if not cur then return end
    ReadSegments(cur)          -- last chance: from here on the current session is a new one
    cur.segments[#cur.segments + 1] = {}
end

-- Enemies of the fight with this name (the meter may leave the surname out)
local function EnemiesNamed(enc, name, guid)
    local key = guid and enc.byGUID[guid]
    if key then return { key } end
    local out = {}
    for _, k in ipairs(enc.order) do
        if name and E.SameName(enc.enemies[k], name) then out[#out + 1] = k end
    end
    return out
end

local nothing = {}         -- a row that belongs to the other fight of a shared session
-- Fills dealt / taken from the rows read so far: PvP damage only. onHit(key,
-- mine) is called for every enemy a row is about.
local function SumDamage(enc, dealt, taken, onHit)
    local dealtTotal, takenTotal = 0, 0
    local lastID
    for _, seg in ipairs(enc.segments) do
        if seg.raw and not (seg.id and seg.id == lastID) then
            for _, r in ipairs(seg.raw.taken) do
                local who = EnemiesNamed(enc, r.unit)
                if enc.shared and #who == 0 then r = nothing end
                -- hurting yourself (Hellfire, falling off a flame) is no damage taken from an enemy
                if #who > 0 or not IsMe(r.unit) then
                    -- players and their pets; mobs and rows without a unit are dropped
                    if #who > 0 or (r.unit and r.isMob == false and (r.class or r.isPet)) then
                        AggAdd(taken, r.id, SpellName(r.id), r.amount)
                        takenTotal = takenTotal + r.amount
                        if onHit then onHit(who, r, false) end
                    end
                end
            end
            for _, r in ipairs(seg.raw.dealt) do
                local who = EnemiesNamed(enc, r.victim, r.victimGUID)
                if enc.shared and #who == 0 then r = nothing end
                if IsMe(r.unit) then
                    AggAdd(dealt, r.id, SpellName(r.id), r.amount)
                    dealtTotal = dealtTotal + r.amount
                    if onHit then onHit(who, r, true) end
                elseif onHit and r ~= nothing then
                    onHit(who, r, true)           -- your pet's damage counts for the kill, not in your numbers
                end
            end
        end
        lastID = seg.id or lastID
    end
    return dealtTotal, takenTotal
end

-- Live data for the meter. While combat keeps the numbers secret they can't be
-- told apart from mob damage either, so the meter waits (pending).
local live = { spells = {} }
function Tr.GetLive()
    wipe(live.spells)
    live.active = cur ~= nil
    live.secret = false
    live.pending = false
    live.damageStatus = nil
    if cur then
        live.duration = GetTime() - cur.startTime
        local complete = ReadSegments(cur)
        local dealt = {}
        live.dealt, live.taken = SumDamage(cur, dealt, {})
        live.pending = not complete and HAS_DM
        if not HAS_DM then live.damageStatus = "hidden" end
        for _, a in pairs(dealt) do live.spells[#live.spells + 1] = a end
        table.sort(live.spells, function(a, b) return a.total > b.total end)
        return live
    end
    -- idle: last finished encounter
    local enc = Tr.lastEncounter
    live.duration = enc and enc.duration or 0
    live.dealt = enc and enc.dealtTotal or 0
    live.taken = enc and enc.takenTotal or 0
    live.damageStatus = enc and enc.damageStatus
    for _, a in ipairs(enc and enc.dealt or {}) do live.spells[#live.spells + 1] = a end
    return live
end

-------------------------------------------------------------------------------
--  Death recap (killer, assists, killing blow)
-------------------------------------------------------------------------------
-- Your newest death in the current session
local function GetMyRecapID()
    local s = DMSession(HAS_DM and Enum.DamageMeterType.Deaths)
    local newest
    for _, src in ipairs(s and s.combatSources or {}) do
        if src.isLocalPlayer == true then   -- documented NeverSecret
            local id = PlainNumber(src.deathRecapID)
            if id and id ~= 0 and (not newest or id > newest) then newest = id end
        end
    end
    return newest
end

local lastRecapAt          -- newest timestamp of the recap used last, to spot an old one

local function ReadRecapEvents()
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil, "noapi" end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents, GetMyRecapID())
    if not ok or type(events) ~= "table" or #events == 0 then return nil, "empty" end
    -- Newest first. If it is still secret, retry later.
    local e1 = events[1]
    if IsSecret(e1.sourceName) or IsSecret(e1.sourceGUID) or IsSecret(e1.spellName) then return nil, "secret" end
    local at = PlainNumber(e1.timestamp)
    if at and at == lastRecapAt then return nil, "empty" end     -- still the death before this one
    lastRecapAt = at
    return events
end

-- A death-recap source -> (key, info) for an enemy PLAYER, or nil (mobs).
-- By GUID first, then by name; someone never seen is completed from the GUID
-- and the stored record.
local function ResolveName(name, guid)
    name = PlainString(name)
    guid = PlainString(guid)
    if not name and not guid then return nil end
    if guid and not guid:find("^Player%-") then return nil end
    if cur then
        local who = EnemiesNamed(cur, name, guid)
        if #who == 1 then return who[1], cur.enemies[who[1]] end
    end
    local seen = LookupSeen(name, guid)
    if seen then return seen.key, seen end
    if guid and GetPlayerInfoByGUID then
        local ok, _, class, _, race, _, nm, realm = pcall(GetPlayerInfoByGUID, guid)
        if not ok then class, race, nm, realm = nil, nil, nil, nil end
        local first, surname = E.ParseName(name)
        local gFirst, gSurname = E.ParseName(PlainString(nm))
        if not (first or gFirst) then return nil end
        local info = { guid = guid, class = PlainString(class), race = PlainString(race) }
        info.key, info.name, info.realm, info.surname = E.MakeKey(first or gFirst,
            not E.IS_FOREVER and (PlainString(realm) or surname) or nil, surname or gSurname)
        local known = E.GetPlayer(info.key)
        if known then
            info.level = known.level
            info.class = info.class or known.class
            info.guild = known.guild
            info.faction = known.faction
        end
        return info.key, info
    end
    return nil
end

-- Moves the start of the open fight back to `at`
local function StartEarlier(at)
    local by = cur.startTime - at
    if by <= 0 then return end
    cur.startTime = at
    cur.startStamp = cur.startStamp - floor(by + 0.5)
    for _, ev in ipairs(cur.events) do
        ev.t = ev.t + by
        if ev.ends then ev.ends = ev.ends + by end
    end
end

local function ProcessDeath(events)
    local killer, kb
    local assists, hits = {}, {}
    local newest = PlainNumber(events[1].timestamp)
    local window = E.P.revenge.assistWindow or 10
    local died = cur and cur.diedAt or deathAt or GetTime()
    -- the hits by players, newest first. `at` is when they landed: the recap
    -- itself can come seconds later.
    local list, first = {}, died
    for _, ev in ipairs(events) do
        local evType = PlainString(ev.event) or ""
        local key, info
        if not evType:find("HEAL") then key, info = ResolveName(ev.sourceName, ev.sourceGUID) end
        if key then
            local ts = PlainNumber(ev.timestamp)
            local ago = newest and ts and max(0, newest - ts) or 0
            local h = { ev = ev, key = key, info = info, at = died - ago, within = ago <= window, swing = evType == "SWING_DAMAGE" }
            list[#list + 1] = h
            if h.within then first = min(first, h.at) end
        end
    end
    for _, h in ipairs(list) do
        -- PvP only: the killing blow is the newest hit from a PLAYER; mob /
        -- elite / guard hits are skipped.
        local ev, key = h.ev, h.key
        local school = PlainNumber(ev.school) or PlainNumber(ev.spellSchool)
        local spell = PlainString(ev.spellName) or (h.swing and SwingName()) or "Unknown"
        local crit = PlainBool(ev.critical) or false
        if h.within then
            -- never seen coming: the fight began with their first hit
            if not cur then StartEncounter("death", first) end
            if not cur.enemies[key] then AddEnemy(h.info); cur.first[key] = h.at end
            cur.touched[key] = true
            cur.first[key] = min(cur.first[key], h.at)
            cur.active[key] = max(cur.active[key] or 0, h.at)
            if not kb then
                killer = key
                kb = { spell = spell, spellID = PlainNumber(ev.spellId) or (h.swing and SWING_ID) or nil,
                    amount = PlainNumber(ev.amount), overkill = PlainNumber(ev.overkill), crit = crit,
                    source = PlainString(ev.sourceName), school = school }
                kb.icon = SpellIcon(kb.spellID)
            elseif key ~= killer then
                assists[key] = true
            end
        end
        -- hits and crits per spell are only known from here
        local r = hits[spell] or { hits = 0, crits = 0, school = school }
        hits[spell] = r
        r.hits = r.hits + 1
        if crit then r.crits = r.crits + 1 end
    end
    if not cur then return end          -- nobody but mobs
    cur.recapHits = hits
    cur.died = true
    cur.diedAt = died
    StartEarlier(min(first, died))
    if not kb then return end
    cur.killer = killer
    cur.killingBlow = kb
    -- one death line: the one written when you died, now with the details
    local ev = cur.deathEvent
    if not ev then
        ev = { dir = "in", kind = "DEATH", on = "player", t = cur.diedAt - cur.startTime }
        AddEvent(ev)
    end
    ev.spell, ev.id, ev.by = kb.spell, kb.spellID, killer
    ev.note = "killing blow" .. (kb.amount and (" " .. kb.amount) or "")
    if E.P.revenge.markAssists then
        cur.assists = {}
        for _, key in ipairs(cur.order) do
            if assists[key] then cur.assists[#cur.assists + 1] = key end
        end
    end
end

local ScheduleFinish

local function TryRecap(attempt)
    local events, why = ReadRecapEvents()
    if not events and ((why == "secret" and attempt < 10) or (why == "empty" and attempt < 5)) then
        C_Timer.After(0.5, function() TryRecap(attempt + 1) end)
        return
    end
    if events then ProcessDeath(events) end
    recapPending = false
    -- a recap can come after combat ended: nothing else would close the fight then
    if cur and not InCombat() then ScheduleFinish() end
end

-------------------------------------------------------------------------------
--  Finish
-------------------------------------------------------------------------------
local function AggToList(agg)
    local list, total = {}, 0
    for _, a in pairs(agg) do
        list[#list + 1] = a
        total = total + a.total
    end
    table.sort(list, function(a, b) return a.total > b.total end)
    for _, a in ipairs(list) do a.pct = total > 0 and (a.total / total) or 0 end
    return list, total
end

local function PlaySoundSafe(kit, fallbackID)
    local id = (SOUNDKIT and kit and SOUNDKIT[kit]) or fallbackID
    if id then pcall(PlaySound, id, "Master") end
end
Tr.PlaySoundSafe = PlaySoundSafe

-- "partial" / "hidden" when stretches of combat could not be read, else nil
local function DamageStatus(enc)
    local got, lost = 0, 0
    for _, seg in ipairs(enc.segments) do
        if seg.raw then got = got + 1 else lost = lost + 1 end
    end
    if lost == 0 then return enc.shared and "partial" or nil end
    return got > 0 and "partial" or "hidden"
end

-- Cuts the fight down to its PvP part: enemies you really had to do with, and
-- the time from the first of them joining to the last thing they did.
local function Trim(enc)
    local kept, isKept = {}, {}
    for _, key in ipairs(enc.order) do
        if enc.touched[key] or (enc.status and enc.onMe[key]) then
            kept[#kept + 1] = key
            isKept[key] = true
        end
    end
    enc.order = kept
    if #kept == 0 then return end
    local from, to
    for _, key in ipairs(kept) do
        from = min(from or math.huge, enc.first[key])
        to = max(to or 0, enc.active[key] or enc.first[key], enc.deadAt[key] or 0)
    end
    -- your opener lands before they join
    for _, ev in ipairs(enc.events) do
        if ev.dir == "out" and isKept[ev.on] then from = min(from, enc.startTime + ev.t) break end
    end
    if enc.reason == "death" then from = enc.startTime end
    if enc.killer and enc.diedAt then to = max(to, enc.diedAt) end
    local shift = max(0, from - enc.startTime)
    enc.duration = max(1, to - enc.startTime - shift)
    enc.startStamp = enc.startStamp + floor(shift + 0.5)
    local events = {}
    for _, ev in ipairs(enc.events) do
        ev.t = ev.t - shift
        local stranger = (ev.by and not isKept[ev.by]) or (ev.on and ev.on ~= "player" and not isKept[ev.on])
        local final = ev.kind == "KILL" or ev.kind == "DEATH"
        if ev.ends then ev.ends = ev.ends - shift end
        if not stranger and ev.t >= -0.01 and (final or ev.t <= enc.duration + 1) then
            ev.t = floor(max(0, ev.t) * 100 + 0.5) / 100
            events[#events + 1] = ev
        end
    end
    for i, ev in ipairs(events) do ev.seq = i end           -- same moment: keep the order they came in
    table.sort(events, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.seq < b.seq end)
    for _, ev in ipairs(events) do ev.seq = nil end
    enc.events = events
end

local function Save(enc)
    for key in pairs(enc.dead) do closedDead[key] = max(closedDead[key] or 0, enc.closedAt or GetTime()) end
    enc.status = DamageStatus(enc)
    local newest = enc.segments[#enc.segments].full
    if newest and #newest.taken + #newest.dealt > 0 then
        lastRaw, lastID = newest, enc.segments[#enc.segments].id
    end
    local dealt, taken, hitByMe = {}, {}, {}
    SumDamage(enc, dealt, taken, function(who, row, mine)
        if #who == 0 and not mine and not row.isPet then
            -- somebody hit you without ever being your target
            local info = LookupSeen(row.unit)
            if info and not enc.enemies[info.key] then
                enc.enemies[info.key] = info
                enc.order[#enc.order + 1] = info.key
                enc.first[info.key] = enc.startTime
                who = { info.key }
            end
        elseif #who == 0 and row.isPet and #enc.order == 1 then
            who = enc.order
        end
        for _, key in ipairs(who) do
            enc.touched[key] = true
            if mine then hitByMe[key] = true end
        end
    end)

    -- whose kill was it?
    local killed, deadOther = {}, {}
    for _, key in ipairs(enc.order) do
        local how = enc.dead[key]
        if how then
            if PROOF[how] > 1 then enc.touched[key] = true end
            local mine = PROOF[how] > 1 or hitByMe[key]
                or (enc.status and (enc.touched[key] or enc.onMe[key]))     -- damage unknown: they fought you and died
            if mine then killed[#killed + 1] = key else deadOther[#deadOther + 1] = key end
        end
    end
    for _, ev in ipairs(enc.events) do
        if ev.kind == "KILL" then
            for _, key in ipairs(deadOther) do
                if ev.on == key then ev.dir = "in"; ev.spell = "Killed by someone else" end
            end
        end
    end

    Trim(enc)
    if #enc.order == 0 then
        E.Fire("ENCOUNTER_DISCARDED")
        return
    end
    local function OnlyKept(list)
        local out = {}
        for _, key in ipairs(enc.order) do
            for _, k in ipairs(list or {}) do if k == key then out[#out + 1] = key end end
        end
        return out
    end
    killed, deadOther = OnlyKept(killed), OnlyKept(deadOther)

    -- hit/crit counts from the death recap, casts from your own casts
    for spell, r in pairs(enc.recapHits or {}) do
        local a = taken[spell]
        if a then a.hits, a.crits, a.school = r.hits, r.crits, r.school end
    end
    for name, n in pairs(enc.casts) do
        if dealt[name] then dealt[name].casts = n end
    end
    local dealtList, dealtTotal = AggToList(dealt)
    local takenList, takenTotal = AggToList(taken)

    -- LOSS needs a player as the killer. TRADE: you killed someone AND were
    -- killed in the same fight (a Soulstone, DoTs after their death): both count.
    local outcome
    if enc.killer then outcome = #killed > 0 and "TRADE" or "LOSS"
    elseif #killed > 0 then outcome = "WIN"
    elseif enc.died then outcome = "DIED"
    elseif #deadOther > 0 then outcome = "OTHER"
    else outcome = "ESCAPE" end

    if outcome == "ESCAPE" and not E.P.tracking.recordEscapes then
        E.Fire("ENCOUNTER_DISCARDED")
        return
    end

    local primary = enc.killer or killed[1] or deadOther[1]
    if not primary then
        primary = enc.order[1]
        for _, key in ipairs(enc.order) do if key == enc.primary then primary = key end end
    end
    local record = {
        t = enc.startStamp,
        duration = floor(enc.duration * 10 + 0.5) / 10,
        outcome = outcome,
        enemies = enc.order,
        primary = primary,
        killer = enc.killer,
        assists = enc.assists,
        killed = killed,
        deadOther = #deadOther > 0 and deadOther or nil,
        killingBlow = enc.killingBlow,
        zone = enc.zone, mapID = enc.mapID, x = enc.x, y = enc.y,
        dealt = dealtList, taken = takenList,
        dealtTotal = dealtTotal, takenTotal = takenTotal,
        damageStatus = enc.status,
        events = enc.events,
        hitsTaken = enc.hitsTaken, critsTaken = enc.critsTaken,
        usedBefore = next(enc.usedBefore) and enc.usedBefore or nil,
        hiddenCasts = enc.hiddenCasts, hiddenAuras = enc.hiddenAuras,
        backend = Tr.backend,
        myLevel = UnitLevel("player"),
        myClass = E.DetectedClass(),
        snapshot = {},
    }
    if E.Analysis and E.Analysis.KnownDefensives then
        local ok, list = pcall(E.Analysis.KnownDefensives)
        if ok then record.knownDefensives = list end
        ok, list = pcall(E.Analysis.KnownInterrupts)
        if ok then record.knownInterrupts = list end
    end

    -- W/L per player, and class/level/guild as they were in this fight
    for _, key in ipairs(enc.order) do
        local info = enc.enemies[key]
        local p = E.TouchPlayer(info, enc.mapID, enc.x, enc.y, enc.zone)
        local lvl = info.level
        if not lvl or lvl == 0 then lvl = p and p.level end
        record.snapshot[key] = { name = info.name, surname = info.surname, class = info.class or (p and p.class),
            level = lvl, guild = info.guild or nil }
        if p then
            local r = E.ResultFor(record, key)
            if r == "WIN" or r == "TRADE" then
                p.wins = (p.wins or 0) + 1
                p.lastKilledByMe = time()
            end
            if r == "LOSS" or r == "TRADE" then
                p.losses = (p.losses or 0) + 1
                p.lastKilledMe = time()
            end
            if r == "ESCAPE" then p.escapes = (p.escapes or 0) + 1 end
            p.lastFight = record.t
        end
    end

    -- Revenge, in the order things happened: a kill before your death avenges
    -- first and the death then sets revenge again; a kill after it avenges.
    local diedAt = enc.killer and enc.diedAt or math.huge
    local avenged = {}
    local function Avenge(before)
        for _, key in ipairs(killed) do
            local r = E.GetRevenge(key)
            if r and r.state == "ACTIVE" and ((enc.deadAt[key] or 0) < diedAt) == before and E.AvengeTarget(key) then
                avenged[#avenged + 1] = key
            end
        end
    end
    Avenge(true)
    if enc.killer then
        E.SetRevenge(enc.killer)
        for _, key in ipairs(enc.assists or {}) do E.SetRevenge(key) end
        Avenge(false)
    end
    if #avenged > 0 then
        record.revenge = avenged
        local names = {}
        for i, key in ipairs(avenged) do names[i] = E.FullName(E.GetPlayer(key)) or E.KeyName(key) end
        E.Print("|cffff3838Revenge!|r %s %s been paid back.", table.concat(names, ", "), #names > 1 and "have" or "has")
        if E.P.revenge.confirmSound then PlaySoundSafe("UI_PERSONAL_LOOT_BANNER", 8960) end
    end

    E.AddEncounter(record)
    Tr.lastEncounter = record
    E.Fire("ENCOUNTER_FINISHED", record)
    if E.debug then E.Print("encounter finished: %s vs %d (%s)", outcome, #enc.order, Tr.backend) end
end

local function SaveParked(force)
    if InCombat() and not force then return end
    while parked[1] do
        if not ReadSegments(parked[1]) and MeterUsable() and not force then return end
        Save(table.remove(parked, 1))
    end
end


-- After combat, when no other fight is open
local function SaveParkedLater(waited)
    if not parked[1] or cur or InCombat() then return end
    SaveParked(waited >= 5)
    if parked[1] then C_Timer.After(0.5, function() SaveParkedLater(waited + 0.5) end) end
end

-- Something new begins. A short break is the same fight; after a longer one the
-- last fight is only still open because its numbers are late.
local function ParkIfOver()
    if not cur or not finishing or recapPending or not cur.combatEnded or GetTime() - cur.combatEnded <= 1 then return end
    ReadSegments(cur)          -- last chance without an id
    cur.parked = true
    cur.closedAt = GetTime()
    parked[#parked + 1] = cur
    cur = nil
    Tr.cur = nil
    finishing = false
    C_Timer.After(0.5, function() SaveParkedLater(0) end)
end

ScheduleFinish = function()
    if finishing or not cur then return end
    finishing = true
    local enc = cur
    local waited = 0
    local function step()
        if cur ~= enc then return end          -- parked, or gone
        if InCombat() then
            -- combat resumed: keep the encounter going
            finishing = false
            return
        end
        SaveParked(false)
        -- the meter unlocks its numbers a moment after combat
        local readable = ReadSegments(cur) or not MeterUsable()
        if (recapPending and waited < 6) or (not readable and waited < 5) then
            waited = waited + 0.5
            C_Timer.After(0.5, step)
            return
        end
        Scan()   -- last look for corpses: the killing blow often ends combat at once
        SaveParked(true)
        cur = nil
        Tr.cur = nil
        finishing = false
        Save(enc)
    end
    C_Timer.After(0.6, step)
end

-------------------------------------------------------------------------------
--  Ticker (only while in combat or an encounter is open)
-------------------------------------------------------------------------------
local ticker
local function Tick()
    Scan()
    if cur then E.Fire("METER_TICK") end
    if not InCombat() and not cur and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function EnsureTicker()
    if not ticker then ticker = C_Timer.NewTicker(0.5, Tick) end
end

-------------------------------------------------------------------------------
--  Kills: the engine's own events, and honor-kill chat
--  ("%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)")
-------------------------------------------------------------------------------
-- One of the game's format strings as a pattern -> pattern, which capture is
-- the first argument (translations may put them in another order: %2$s)
local function PatternFromFormat(fmt)
    if type(fmt) ~= "string" then return nil end
    local n, victim = 0, nil
    local p = fmt:gsub("%%(%d*)(%$?)[%d%.]*([sd])", function(pos, dollar, kind)
        n = n + 1
        if (dollar == "$" and tonumber(pos) or n) == 1 then victim = n end
        return kind == "s" and "\1" or "\2"
    end)
    if not victim then return nil end
    p = p:gsub("%%%%", "%%"):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("\1", "(.-)"):gsub("\2", "([%%d%%.,]+)")
    return "^" .. p .. "$", victim
end

local honorLines = {}
local function OnHonorGain(_, msg)
    msg = PlainString(msg)
    if not cur or not msg then return end
    for _, l in ipairs(honorLines) do
        local found = { msg:match(l.pattern) }
        local name = found[l.victim]
        if name then
            local who = EnemiesNamed(cur, name)
            if #who == 1 then MarkEnemyDead(who[1], "honor") end
            return
        end
    end
end

local function OnPartyKill(_, attacker, victim)
    attacker, victim = PlainString(attacker), PlainString(victim)
    if not attacker or not victim then return end
    NotePet()
    local mine = attacker == PlainString(UnitGUID("player")) or petGUIDs[attacker]
    local info = seenByGUID[victim]
    if mine and info and not (cur and cur.byGUID[victim]) then
        if GetTime() - (closedDead[info.key] or -60) < 10 and not JustAttacked(info.key) then return end          -- that kill is saved already
        ParkIfOver()
        Engage(info, UnitTokenFromGUID and PlainString(UnitTokenFromGUID(victim)) or nil)     -- dead before anyone saw you fight
        if cur and not InCombat() then ScheduleFinish() end
    end
    local key = cur and cur.byGUID[victim]
    if key then MarkEnemyDead(key, mine and "killingblow" or "died") end
end

local function OnUnitDied(_, guid)
    guid = PlainString(guid)
    local key = cur and guid and cur.byGUID[guid]
    if not key then return end
    local unit = UnitTokenFromGUID and PlainString(UnitTokenFromGUID(guid))
    if unit and UnitExists(unit) and UnitIsFeignDeath and PlainBool(UnitIsFeignDeath(unit)) then return end
    MarkEnemyDead(key, "died")
end

-------------------------------------------------------------------------------
--  Timeline: every cast, buff, debuff, immune / miss and error in the fight,
--  so a fight can be read back ("why couldn't I Polymorph him?").
--  Entry: { t, dir = "out" | "in", kind, spell, id, by = key, on = key | "player",
--           other = true (cast at a mob or friend), note, ends (buff gone) }
--  kind: CAST | CC | SLOW | INTERRUPT | INTERRUPTED (your cast, stopped) |
--        DEFENSIVE | COOLDOWN | BUFF | DEBUFF | IMMUNE | MISS | ERROR | KILL | DEATH
--  Values the engine keeps secret are skipped, never compared.
-------------------------------------------------------------------------------
local MAX_EVENTS = 400
local DR_WINDOW = 18   -- seconds: same CC on the same target -> 1/2, 1/4, immune

-- Buffs that explain an immunity or a failed CC (by base spell id; ranks
-- match by name). Note shown in the timeline.
local IMMUNITY_NOTES = {
    [642] = "immune to everything", [1020] = "immune to everything", [1022] = "immune to physical",
    [498] = "immune to everything", [11958] = "immune to everything", [45438] = "immune to everything",
    [18499] = "immune to fear / sap / incapacitate",
    [1044] = "immune to slows and roots", [8178] = "takes the next spell (Grounding)",
    [5277] = "dodging many melee attacks", [19263] = "dodging and parrying more",
    [6346] = "stops the next fear", [12043] = "next spell instant",
    [20594] = "immune to poison, disease and bleeds",
    [5487] = "shapeshifted: immune to Polymorph", [9634] = "shapeshifted: immune to Polymorph",
    [768] = "shapeshifted: immune to Polymorph", [783] = "shapeshifted: immune to Polymorph",
    [1066] = "shapeshifted: immune to Polymorph", [24858] = "shapeshifted: immune to Polymorph",
    [2645] = "shapeshifted: immune to Polymorph", [15473] = "Shadowform",
}
local immunityByName = {}
local function ImmunityNote(id, name)
    local n = id and IMMUNITY_NOTES[id]
    if n then return n end
    if name and not next(immunityByName) then
        for sid, note in pairs(IMMUNITY_NOTES) do
            local nm = SpellName(sid)
            if nm then immunityByName[nm] = note end
        end
    end
    return name and immunityByName[name]
end

AddEvent = function(ev)
    if not cur then return end
    local list = cur.events
    if #list >= MAX_EVENTS and ev.kind ~= "KILL" and ev.kind ~= "DEATH" then return end
    ev.t = ev.t or (GetTime() - cur.startTime)
    -- the same thing reported through two unit tokens (nameplate + target)
    local last = list[#list]
    if last and last.kind == ev.kind and last.id == ev.id and last.by == ev.by and last.on == ev.on
            and last.dir == ev.dir and last.spell == ev.spell and ev.t - last.t < 0.25 then
        return
    end
    list[#list + 1] = ev
    return ev
end

-- Your CC on the same target with the same spell inside the DR window
local function DRNote(targetKey, name, now)
    if not targetKey or not name then return nil end
    cur.dr = cur.dr or {}
    local k = targetKey .. "|" .. name
    local d = cur.dr[k]
    if not d or now - d.last > DR_WINDOW then d = { n = 0 } end
    d.n = d.n + 1
    d.last = now
    cur.dr[k] = d
    if d.n == 2 then return "DR: half duration"
    elseif d.n == 3 then return "DR: quarter duration"
    elseif d.n >= 4 then return "DR: target immune" end
end

-- What a unit is for one of your casts -> key of an enemy player, "player", or
-- nil; and true when it is a mob or a friend
local function CastTarget(unit)
    if not UnitExists(unit) then return nil end
    if PlainBool(UnitIsUnit(unit, "player")) then return "player" end
    if PlainBool(UnitIsPlayer(unit)) and PlainBool(UnitCanAttack("player", unit)) then
        return EnemyKeyOf(unit) or UnitKey(unit)
    end
    return nil, true
end

local sentTo = {}          -- [castGUID] = the name the client sent the cast at
local sentOrder = {}
local AIM_UNITS = { "target", "focus", "mouseover", "targettarget", "pet" }

local function OnSpellSent(_, unit, target, castGUID)
    if IsSecret(unit) or unit ~= "player" then return end
    castGUID = PlainString(castGUID)
    if not castGUID or IsSecret(target) then return end
    sentTo[castGUID] = target or ""
    sentOrder[#sentOrder + 1] = castGUID
    if #sentOrder > 30 then sentTo[table.remove(sentOrder, 1)] = nil end
end

local function AimedAt(castGUID)
    castGUID = PlainString(castGUID)
    local name = castGUID and sentTo[castGUID]
    if not name then          -- not told: go by your target, unless that is a corpse
        if UnitExists("target") and PlainBool(UnitIsDeadOrGhost("target")) then return nil end
        return CastTarget("target")
    end
    if name == "" then return nil end                         -- a spell without a target
    for _, unit in ipairs(AIM_UNITS) do
        if UnitExists(unit) then
            local first, realm, surname = UnitNames(unit)
            if first and (first == name or (surname and first .. " " .. surname == name) or (realm and first .. "-" .. realm == name)) then
                return CastTarget(unit)
            end
        end
    end
    if IsMe(name) then return "player" end
    local who = cur and EnemiesNamed(cur, name) or {}
    if #who == 1 then return who[1] end
    local seen = LookupSeen(name)
    if seen then return seen.key end
    return nil, true
end

local function LogCast(c)
    if c.name and not c.other then cur.casts[c.name] = (cur.casts[c.name] or 0) + 1 end
    if c.on and c.on ~= "player" then Touch(c.on) end
    AddEvent({ t = c.at - cur.startTime, dir = "out", kind = c.kind, spell = c.name, id = c.id, on = c.on, other = c.other,
        note = c.kind == "CC" and c.on ~= "player" and DRNote(c.on, c.name, c.at) or nil })
end

-- The fight begins with your first cast at a player. What you used on yourself
-- just before it is remembered, what you did to mobs is not part of it.
AddPreCasts = function()
    local from = cur.startTime - PRE_WINDOW
    for _, c in ipairs(preCasts) do
        if c.at >= from and c.on and c.on ~= "player" then cur.startTime = min(cur.startTime, c.at) break end
    end
    for _, c in ipairs(preCasts) do
        if c.at >= from and not c.other then
            if c.at >= cur.startTime then LogCast(c)
            elseif c.name then cur.usedBefore[c.name] = true end
        end
    end
    wipe(preCasts)
end

local function IsEnemyToken(unit)
    return unit:find("^nameplate") or unit == "target" or unit == "focus"
end

local function OnSpellcast(_, unit, castGUID, spellID)
    if IsSecret(unit) then
        if cur then cur.hiddenCasts = true end
        return
    end
    if not unit then return end
    if unit == "player" then
        local id = PlainNumber(spellID)
        if not id then return end
        local name = SpellName(id)
        local on, other = AimedAt(castGUID)
        local c = { at = GetTime(), id = id, name = name, kind = CategoryOf(id, name) or "CAST", on = on, other = other }
        if cur then LogCast(c) return end
        if #preCasts >= 12 then table.remove(preCasts, 1) end
        preCasts[#preCasts + 1] = c
        return
    end
    if not cur or not IsEnemyToken(unit) then return end
    local key = EnemyKeyOf(unit)
    if not key then return end
    if IsSecret(spellID) then cur.hiddenCasts = true return end
    local id = PlainNumber(spellID)
    if not id then return end
    local name = SpellName(id)
    local on
    if PlainBool(UnitIsUnit(unit .. "target", "player")) then on = "player" end
    if on then Touch(key) end
    AddEvent({ dir = "in", kind = CategoryOf(id, name) or "CAST", spell = name, id = id, by = key, on = on })
end

-- Your cast was stopped by somebody. Moving or cancelling names nobody.
local function OnInterrupted(_, unit, _, spellID, by)
    if not cur or IsSecret(unit) or unit ~= "player" then return end
    by = PlainString(by)
    if not by or by == PlainString(UnitGUID("player")) then return end
    local key = cur.byGUID[by]
    if not key then return end          -- a mob
    local id = PlainNumber(spellID)
    Touch(key)
    AddEvent({ dir = "in", kind = "INTERRUPTED", spell = SpellName(id), id = id, by = key })
end

-------------------------------------------------------------------------------
--  Auras: buffs of enemies, debuffs on you. A unit is read once in full; after
--  that UNIT_AURA says what came and went. cur.auras[key or "player"] =
--  { [auraInstanceID] = its timeline entry, or true when it has none }
-------------------------------------------------------------------------------
-- -> { [auraInstanceID] = { id, name } }, whether some were hidden
local function ReadAuras(unit, filter)
    local out, hidden = {}, false
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return out, true end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() ~= false then hidden = true end
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        if not ok then hidden = true break end
        if not a then break end
        local inst = PlainNumber(a.auraInstanceID)
        if IsSecret(a.spellId) or not inst then hidden = true
        else out[inst] = { id = PlainNumber(a.spellId), name = PlainString(a.name) or SpellName(PlainNumber(a.spellId)) } end
    end
    return out, hidden
end

local function AuraEvent(key, a, note)
    if key == "player" then
        return AddEvent({ dir = "in", kind = "DEBUFF", spell = a.name, id = a.id, on = "player", note = note })
    end
    return AddEvent({ dir = "in", kind = "BUFF", spell = a.name, id = a.id, by = key, note = note })
end

local function AuraGone(seen, inst)
    local ev = seen[inst]
    if type(ev) == "table" and not ev.ends then ev.ends = GetTime() - cur.startTime end
    seen[inst] = nil
end

-- Are you controlled by this debuff?
local function IsControl(a)
    if CategoryOf(a.id, a.name) == "CC" then return true end
    if not E.SpellInfo then return false end
    local _, ctrl = E.SpellInfo.Get(a.id, a.name)
    return ctrl ~= nil and ctrl ~= "SLOW" and ctrl ~= "INTERRUPT" and ctrl ~= "DISARM"
end

local function FullAuraRead(unit, key)
    cur.auras = cur.auras or {}
    local seen = cur.auras[key]
    local now, hidden = ReadAuras(unit, key == "player" and "HARMFUL" or "HELPFUL")
    if hidden then cur.hiddenAuras = true end
    if not seen then
        -- first look: only what matters of the things already up
        seen = {}
        cur.auras[key] = seen
        for inst, a in pairs(now) do
            local note = ImmunityNote(a.id, a.name)
            local cc = key == "player" and IsControl(a)
            seen[inst] = (cc and AuraEvent(key, a, "already up")) or (key ~= "player" and note and AuraEvent(key, a, note .. " (already up)")) or true
        end
        return
    end
    for inst, a in pairs(now) do
        if not seen[inst] then seen[inst] = AuraEvent(key, a, ImmunityNote(a.id, a.name)) or true end
    end
    if not hidden then
        for inst in pairs(seen) do if not now[inst] then AuraGone(seen, inst) end end
    end
end

BaselineAuras = function(unit, key)
    unit, key = unit or "player", key or "player"
    if not (cur.auras and cur.auras[key]) then FullAuraRead(unit, key) end
end

local function OnUnitAura(_, unit, info)
    if not cur then return end
    if IsSecret(unit) then cur.hiddenAuras = true return end
    if not unit then return end
    local key
    if unit == "player" then key = "player"
    elseif IsEnemyToken(unit) then key = EnemyKeyOf(unit) end
    if not key then return end
    local seen = cur.auras and cur.auras[key]
    if IsSecret(info) or (type(info) == "table" and IsSecret(info.isFullUpdate)) then cur.hiddenAuras = true return end
    if not seen or type(info) ~= "table" or info.isFullUpdate then FullAuraRead(unit, key) return end
    if IsSecret(info.addedAuras) or IsSecret(info.removedAuraInstanceIDs) then cur.hiddenAuras = true return end
    for _, a in ipairs(info.addedAuras or {}) do
        local inst = PlainNumber(a.auraInstanceID)
        local wanted
        if key == "player" then wanted = a.isHarmful else wanted = a.isHelpful end
        if IsSecret(wanted) or IsSecret(a.spellId) or not inst then cur.hiddenAuras = true
        elseif wanted and not seen[inst] then
            local aura = { id = PlainNumber(a.spellId), name = PlainString(a.name) or SpellName(PlainNumber(a.spellId)) }
            seen[inst] = AuraEvent(key, aura, ImmunityNote(aura.id, aura.name)) or true
        end
    end
    for _, inst in ipairs(info.removedAuraInstanceIDs or {}) do
        inst = PlainNumber(inst)
        if inst and seen[inst] then AuraGone(seen, inst) end
    end
end

-- Combat text: IMMUNE / MISS / RESIST / ... on you or on an enemy. A hit that
-- was swallowed whole arrives as a WOUND with the reason as its flag; its
-- amount is secret.
local MISS_ACTIONS = { IMMUNE = "IMMUNE", MISS = "MISS", DODGE = "MISS", PARRY = "MISS", RESIST = "MISS",
    EVADE = "MISS", BLOCK = "MISS", DEFLECT = "MISS", REFLECT = "IMMUNE", ABSORB = "MISS" }
local SWALLOWED = { ABSORB = true, BLOCK = true, RESIST = true }
local function OnUnitCombat(_, unit, action, flag, amount)
    if not cur or IsSecret(unit) or not unit then return end
    action, flag = PlainString(action), PlainString(flag)
    if not action then return end
    local onPlayer = unit == "player"
    if action == "WOUND" then
        local n = PlainNumber(amount)
        if SWALLOWED[flag or ""] and not (n and n > 0) then
            action = flag
        elseif onPlayer then
            cur.hitsTaken = cur.hitsTaken + 1
            local seg = cur.segments[#cur.segments]
            seg.hits = (seg.hits or 0) + 1
            if flag == "CRITICAL" then cur.critsTaken = cur.critsTaken + 1 end
            return
        end
    end
    if not onPlayer and not IsEnemyToken(unit) then return end
    local key = not onPlayer and EnemyKeyOf(unit) or nil
    if key and unit == "target" then Active(key) end          -- your auto attacks have no casts
    local kind = MISS_ACTIONS[action]
    if not kind then return end
    local text = action:sub(1, 1) .. action:sub(2):lower()
    if onPlayer then
        AddEvent({ dir = "in", kind = kind, spell = text, on = "player", note = "an attack on you" })
    elseif key then
        AddEvent({ dir = "out", kind = kind, spell = text, on = key,
            note = (kind == "IMMUNE") and "target was immune (see its buffs just before)" or nil })
    end
end

local lastError, lastErrorAt = nil, 0
local function OnUIError(_, _, msg)
    if not cur then return end
    msg = PlainString(msg)
    if not msg then return end
    local now = GetTime()
    if msg == lastError and now - lastErrorAt < 1.5 then return end
    lastError, lastErrorAt = msg, now
    AddEvent({ dir = "out", kind = "ERROR", spell = msg, on = EnemyKeyOf("target") })
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
E.On("DB_READY", function()
    BuildCategories()
    myFaction = PlainString((UnitFactionGroup("player")))
    for _, fmt in ipairs({ COMBATLOG_HONORGAIN or false, COMBATLOG_HONORGAIN_NO_RANK or false }) do
        local pattern, victim = PatternFromFormat(fmt)
        if pattern then honorLines[#honorLines + 1] = { pattern = pattern, victim = victim } end
    end
end)

E.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    myFaction = PlainString((UnitFactionGroup("player"))) or myFaction
    if not next(categoryByName) then BuildCategories() end
end)

E.RegisterEvent("PLAYER_REGEN_DISABLED", function()
    sessionID = nil
    ParkIfOver()
    fighting = true
    if cur and not cur.combatEnded then cur.segments = { {} }      -- opened a moment before its combat
    else NewSegment() end
    EnsureTicker()
    Scan()
end)

E.RegisterEvent("PLAYER_REGEN_ENABLED", function()
    fighting = false
    if not cur then SaveParkedLater(0) return end
    cur.combatEnded = GetTime()
    ReadSegments(cur)
    ScheduleFinish()
end)

-- The meter's numbers become readable when a restriction ends
E.RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function()
    if cur and not InCombat() then ReadSegments(cur) end
end)

-- Fires for the overall session (id 0) and for the current one
E.RegisterEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED", function(_, _, id)
    id = PlainNumber(id)
    if not id or id == 0 then return end
    sessionID = id
    local seg = cur and cur.segments[#cur.segments]
    if seg and (InCombat() or not seg.id) then
        seg.id = id
        MarkShared()
    end
end)

E.RegisterEvent("PLAYER_TARGET_CHANGED", function()
    local info = ReadUnit("target")
    if info then
        RememberSeen(info)
        if InCombat() and not PlainBool(UnitIsDeadOrGhost("target")) then
            local engaged, onMe = IsEngaged("target")
            if engaged then EnsureTicker(); Engage(info, "target", onMe) end
        end
    end
end)

E.RegisterEvent("UNIT_TARGET", function(_, unit)
    -- an enemy player turning onto us
    if not InCombat() or IsSecret(unit) or not unit or not IsEnemyToken(unit) then return end
    if not PlainBool(UnitIsUnit(unit .. "target", "player")) then return end
    local info = ReadUnit(unit)
    if info then EnsureTicker(); Engage(info, unit, true) end
end)

E.RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    if not cur or IsSecret(unit) or not unit then return end
    local key = EnemyKeyOf(unit)
    if key and IsReallyDead(unit) then MarkEnemyDead(key, "seen") end
end)

E.RegisterEvent("PLAYER_DEAD", function()
    if not E.IsTrackedArea() then return end
    ParkIfOver()
    recapPending = true
    deathAt = GetTime()
    if cur then
        cur.died = true
        cur.diedAt = deathAt
        cur.deathEvent = AddEvent({ dir = "in", kind = "DEATH", spell = "You died", on = "player" })
        ScheduleFinish()
    end
    -- killed by someone we never engaged: TryRecap opens and closes that fight
    C_Timer.After(0.3, function() TryRecap(1) end)
end)

-- A /reload right after a fight must not lose it
E.RegisterEvent("PLAYER_LOGOUT", function()
    SaveParked(true)
    if not cur or not finishing then return end
    if recapPending then
        local events = ReadRecapEvents()
        if events then ProcessDeath(events) end
        recapPending = false
    end
    ReadSegments(cur)
    Scan()
    local enc = cur
    cur, Tr.cur, finishing = nil, nil, false
    Save(enc)
end)

E.RegisterEvent("DUEL_REQUESTED", function() duelActive = true end)
E.RegisterEvent("DUEL_INBOUNDS", function() duelActive = true end)
E.RegisterEvent("DUEL_FINISHED", function() C_Timer.After(1, function() duelActive = false end) end)

E.RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN", OnHonorGain)
E.RegisterEvent("UNIT_PET", NotePet)
E.RegisterEvent("PARTY_KILL", OnPartyKill)
E.RegisterEvent("UNIT_DIED", OnUnitDied)
E.RegisterEvent("UNIT_SPELLCAST_SENT", OnSpellSent)
E.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", OnSpellcast)
E.RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", OnInterrupted)
E.RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP", OnInterrupted)
E.RegisterEvent("UNIT_AURA", OnUnitAura)
E.RegisterEvent("UNIT_COMBAT", OnUnitCombat)
E.RegisterEvent("UI_ERROR_MESSAGE", OnUIError)
