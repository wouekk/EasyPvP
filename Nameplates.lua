-------------------------------------------------------------------------------
--  EasyPvP / Nameplates.lua
--  Non-destructive overlay for enemy player nameplates. Two parts per plate:
--
--    * Revenge badge (pulsing icon): by default first in the marker strip, so
--      it stays clear of EUI's top-left faction / elite badge; a corner can
--      still be picked in Options.
--    * Marker strip, drawn with the raid-target markers' own art:
--        Cross   = hard matchup (tier pips under it, "??" for skull level)
--        Diamond = easy matchup
--        Skull   = killed you / you killed, within the last N minutes
--      The strip sits where a RAID MARKER sits on that plate:
--        - EllesmereUI Nameplates loaded: its own Raid Marker position, size
--          and offsets, placed by its exported helper (EllesmereNameplates_NS
--          .NP_PlaceSlotIcon) against its health bar, exactly like its marker.
--        - otherwise: right of the plate, like Blizzard's default plates.
--      Polestar has no nameplate marker placement of its own (its marker
--      option is a QoL keybind), so there is nothing of Polestar's to follow.
--      Real raid markers can't be set: SetRaidTarget is protected for addon
--      code on this engine (Polestar QoL/Buttons.lua and EUI note the same).
--
--  EUI compatibility: only OUR frames are parented/anchored. EUI's plate, its
--  settings and its exported getters are read only; nothing of EUI's is
--  re-parented, hooked or written. Forbidden plates are skipped. No protected
--  calls, so combat lockdown never blocks anything here.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E
local T = E.Theme

local NP = {}
E.Nameplates = NP

local pairs, ipairs, pcall, type, GetTime, time = pairs, ipairs, pcall, type, GetTime, time
local IsSecret, PlainBool = E.IsSecret, E.PlainBool

local ICON_REVENGE = "Interface\\Icons\\Ability_Warrior_Revenge"
-- Mark icons (default Skull / Cross / Diamond) come from E.MarkerFor: the
-- player picks them in the meter's Options tab.

-- Revenge badge corner -> { badge point, plate point, x sign, y sign }
NP.ANCHORS = {
    TOPLEFT     = { "BOTTOMLEFT",  "TOPLEFT",     1,  1 },
    TOP         = { "BOTTOM",      "TOP",         1,  1 },
    TOPRIGHT    = { "BOTTOMRIGHT", "TOPRIGHT",    1,  1 },
    LEFT        = { "RIGHT",       "LEFT",       -1,  1 },
    RIGHT       = { "LEFT",        "RIGHT",       1,  1 },
    BOTTOMLEFT  = { "TOPLEFT",     "BOTTOMLEFT",  1, -1 },
    BOTTOMRIGHT = { "TOPRIGHT",    "BOTTOMRIGHT", 1, -1 },
}
NP.ANCHOR_ORDER = { "STRIP", "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "RIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }

-------------------------------------------------------------------------------
--  EllesmereUI raid-marker settings (read only)
-------------------------------------------------------------------------------
local function EUINS()
    local n = _G.EllesmereNameplates_NS
    if type(n) == "table" and type(n.plates) == "table" then return n end
end

-- pos ("topright" | "right" | ... | "none"), size, x, y  -- or nil
local function EUIMarkerSettings()
    local n = EUINS()
    if not n or not n.GetRaidMarkerPos then return nil end
    local ok, pos = pcall(n.GetRaidMarkerPos)
    if not ok or type(pos) ~= "string" then return nil end
    local sz = 24
    if n.GetRaidMarkerSize then
        local ok2, s = pcall(n.GetRaidMarkerSize)
        if ok2 and type(s) == "number" then sz = s end
    end
    local x, y = 0, 0
    if n.GetAuraSlotOffsets then
        local ok3, ox, oy = pcall(n.GetAuraSlotOffsets, "raidMarker")
        if ok3 then x, y = ox or 0, oy or 0 end
    end
    return pos, sz, x, y
end
NP.EUIMarkerSettings = EUIMarkerSettings

-------------------------------------------------------------------------------
--  Pool
-------------------------------------------------------------------------------
local holder = CreateFrame("Frame", "EasyPvP_BadgeHolder", UIParent)
holder:Hide()

local pool, active = {}, {}   -- active[unit] = overlay
local count = 0

local function MakeMarker(parent)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(20, 20)
    m.icon = m:CreateTexture(nil, "ARTWORK")
    m.icon:SetAllPoints()
    m.tag = m:CreateFontString(nil, "OVERLAY")
    T.SetFont(m.tag, 10)
    m.tag:SetPoint("TOP", m, "BOTTOM", 0, 0)
    m.pips = {}
    for i = 1, 3 do
        local p = m:CreateTexture(nil, "OVERLAY")
        p:SetTexture(T.WHITE)
        p:SetSize(4, 3)
        m.pips[i] = p
    end
    m.pips[2]:SetPoint("TOP", m, "BOTTOM", 0, -1)
    m.pips[1]:SetPoint("RIGHT", m.pips[2], "LEFT", -1, 0)
    m.pips[3]:SetPoint("LEFT", m.pips[2], "RIGHT", 1, 0)
    m:Hide()
    return m
end

local function CreateOverlay()
    count = count + 1
    local o = CreateFrame("Frame", "EasyPvP_Badge" .. count, holder)
    o:SetSize(1, 1)
    o:EnableMouse(false)

    -- Revenge badge
    local b = CreateFrame("Frame", nil, o)
    b:SetSize(18, 18)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetTexture(T.WHITE)
    b.bg:SetVertexColor(0, 0, 0, 0.85)
    b.bg:SetPoint("TOPLEFT", -1, 1)
    b.bg:SetPoint("BOTTOMRIGHT", 1, -1)
    b.ring = b:CreateTexture(nil, "BORDER")
    b.ring:SetTexture(T.WHITE)
    b.ring:SetPoint("TOPLEFT", -2, 2)
    b.ring:SetPoint("BOTTOMRIGHT", 2, -2)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(ICON_REVENGE)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.tag = b:CreateFontString(nil, "OVERLAY")
    T.SetFont(b.tag, 10)
    b.tag:SetPoint("LEFT", b, "RIGHT", 3, 0)
    b.anim = b:CreateAnimationGroup()
    b.anim:SetLooping("BOUNCE")
    local a = b.anim:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.45); a:SetDuration(0.7)
    b:Hide()
    o.badge = b

    -- Marker strip: [Skull][Cross|Diamond]
    o.strip = CreateFrame("Frame", nil, o)
    o.strip:SetSize(1, 1)
    o.skull = MakeMarker(o.strip)
    o.tier = MakeMarker(o.strip)
    return o
end

local function Acquire()
    local o = pool[#pool]
    if o then pool[#pool] = nil return o end
    return CreateOverlay()
end

local function Reset(o)
    o.badge.anim:Stop()
    o.badge:Hide()
    o.skull:Hide()
    o.tier:Hide()
end

local function Release(unit)
    local o = active[unit]
    if not o then return end
    active[unit] = nil
    Reset(o)
    o:Hide()
    o:ClearAllPoints()
    o:SetParent(holder)
    o.key = nil
    pool[#pool + 1] = o
end

-------------------------------------------------------------------------------
--  Evaluation
-------------------------------------------------------------------------------
-- "killedMe" / "killedByMe" within the window, by player key
local function RecentKill(key)
    local P = E.P.nameplates
    if not P.showCross or not key then return nil end
    local p = E.GetPlayer(key)
    if not p then return nil end
    local cutoff = time() - (P.crossMinutes or 15) * 60
    local me, them = p.lastKilledMe or 0, p.lastKilledByMe or 0
    if me < cutoff and them < cutoff then return nil end
    return (me >= them) and "killedMe" or "killedByMe"
end
NP.RecentKill = RecentKill

-------------------------------------------------------------------------------
--  Painting
-------------------------------------------------------------------------------
local function PaintRevenge(o, plate, rev)
    local b = o.badge
    if not rev then b.anim:Stop(); b:Hide() return end
    local P = E.P.nameplates
    local C = T.COLORS
    local c = rev.state == "AVENGED" and C.avenged or C.revenge
    b:SetSize(P.size, P.size)
    b:SetScale(P.scale)
    b.ring:SetVertexColor(c[1], c[2], c[3], 1)
    b.tag:SetText(rev.state == "AVENGED" and "" or "REVENGE")
    b.tag:SetTextColor(c[1], c[2], c[3])
    b:ClearAllPoints()
    b.tag:ClearAllPoints()
    local an = NP.ANCHORS[P.anchor]
    if an then
        b.tag:SetPoint("LEFT", b, "RIGHT", 3, 0)
        b:SetPoint(an[1], plate, an[2], (P.x or 0) * an[3], (P.y or 0) * an[4])
    else
        -- "STRIP": PaintStrip sizes and places it beside the markers
        b.tag:SetPoint("BOTTOM", b, "TOP", 0, 2)
        b:SetScale(1)
    end
    b:Show()
    if rev.state == "ACTIVE" then b.anim:Play() else b.anim:Stop(); b:SetAlpha(1) end
end

local function PaintMarker(m, icon, sz, tagText, tier)
    m.icon:SetTexture(icon)
    m:SetSize(sz, sz)
    m.tag:SetText(tagText or "")
    local C = T.COLORS
    local showPips = tier and tier > 0 and E.P.nameplates.showPips
    for i = 1, 3 do
        local p = m.pips[i]
        if showPips and i <= tier then
            local c = C.tier[tier]
            p:SetVertexColor(c[1], c[2], c[3], 1)
            p:Show()
        else
            p:Hide()
        end
    end
    m:Show()
end

-- Places the strip where a raid marker goes on this plate.
-- Whether the unit carries a real raid marker (type() never reads a secret
-- value, the same check EUI's UpdateRaidIcon makes).
local function HasRealMarker(unit)
    return GetRaidTargetIndex and type(GetRaidTargetIndex(unit)) == "number"
end

-- Room to leave for a real raid marker in the same slot: our strip steps
-- aside (inward on the corners, outward on the sides) instead of covering it.
local function MarkerShift(pos, sz)
    local d = sz + 2
    if pos == "topright" or pos == "left" then return -d, 0
    elseif pos == "topleft" or pos == "right" then return d, 0
    elseif pos == "top" then return 0, d
    elseif pos == "bottom" then return 0, -d end
    return 0, 0
end

local function PlaceStrip(o, plate, unit, w, h)
    local P = E.P.nameplates
    local strip = o.strip
    strip:SetSize(w, h)
    strip:ClearAllPoints()
    local mode = P.markerMode or "eui"
    local mx, my = P.markerX or 0, P.markerY or 0
    if mode == "eui" then
        local n = EUINS()
        local eplate = n and n.plates[unit]
        -- same ownership check Polestar's nameplate icons use
        if eplate and eplate.nameplate and eplate.nameplate ~= plate then eplate = nil end
        local pos, msz, ex, ey = EUIMarkerSettings()
        if eplate and eplate.health and pos and pos ~= "none" and n.NP_PlaceSlotIcon then
            if HasRealMarker(unit) then
                local sx, sy = MarkerShift(pos, msz or h)
                mx, my = mx + sx, my + sy
            end
            local ok = pcall(n.NP_PlaceSlotIcon, eplate, strip, pos, (ex or 0) + mx, (ey or 0) + my, 0, h)
            if ok and strip:GetNumPoints() > 0 then return end
            strip:ClearAllPoints()
        end
        mode = "right"   -- no EUI plate: Blizzard's default marker side
    end
    if HasRealMarker(unit) then
        local sx, sy = MarkerShift(mode == "top" and "top" or mode, h)
        mx, my = mx + sx, my + sy
    end
    if mode == "left" then
        strip:SetPoint("RIGHT", plate, "LEFT", -2 + mx, my)
    elseif mode == "top" then
        strip:SetPoint("BOTTOM", plate, "TOP", mx, 2 + my)
    else
        strip:SetPoint("LEFT", plate, "RIGHT", 2 + mx, my)
    end
end

-- Strip order: [Revenge][Skull][Cross|Diamond]
local function PaintStrip(o, plate, unit, tier, reason, kill, rev)
    local P = E.P.nameplates
    local _, euiSize = EUIMarkerSettings()
    local sz = ((P.markerMode or "eui") == "eui" and euiSize) or P.crossSize or 22
    local showTier = tier and ((tier == -1 and P.showEasy) or (tier >= (P.minTier or 2) and P.showHard))
    local prev, w = nil, 0
    local function Chain(f, fw)
        f:ClearAllPoints()
        if prev then f:SetPoint("LEFT", prev, "RIGHT", 2, 0); w = w + 2
        else f:SetPoint("LEFT", o.strip, "LEFT", 0, 0) end
        prev, w = f, w + fw
    end
    if rev and not NP.ANCHORS[P.anchor] then
        local bs = math.max(10, sz - 6)     -- room for its ring inside the slot
        o.badge:SetSize(bs, bs)
        Chain(o.badge, bs + 4)
    end
    if kill then
        PaintMarker(o.skull, select(2, E.MarkerFor("kill")), sz,
            kill == "killedMe" and "|cffff5959killed you|r" or "|cff6bd99ayou killed|r")
        Chain(o.skull, sz)
    else
        o.skull:Hide()
    end
    if showTier then
        if tier == -1 then
            PaintMarker(o.tier, select(2, E.MarkerFor("easy")), sz, nil, nil)
        else
            PaintMarker(o.tier, select(2, E.MarkerFor("hard")), sz, reason == "skull" and "|cffff5533??|r" or nil, tier)
        end
        Chain(o.tier, sz)
    else
        o.tier:Hide()
    end
    if not prev then return end
    PlaceStrip(o, plate, unit, w, sz)
end

-------------------------------------------------------------------------------
--  Revenge sighting alert, throttled per target: when the nameplate shows, and
--  when you target or mouse over them. It doesn't need the marks to be on.
-------------------------------------------------------------------------------
-- The game's own sounds: { SOUNDKIT name, label, id }
NP.SOUNDS = {
    { "RAID_WARNING", "Raid warning", 8959 },
    { "READY_CHECK", "Ready check", 8960 },
    { "ALARM_CLOCK_WARNING_3", "Alarm clock", 12889 },
    { "RAID_BOSS_EMOTE_WARNING", "Boss warning", 12197 },
    { "UI_RAID_BOSS_WHISPER_WARNING", "Boss whisper", 37666 },
    { "PVP_THROUGH_QUEUE", "Battleground ready", 8459 },
    { "TELL_MESSAGE", "Whisper", 3081 },
}
function NP.PlayRevengeSound()
    local pick = NP.SOUNDS[1]
    for _, s in ipairs(NP.SOUNDS) do if s[1] == E.P.revenge.sound then pick = s end end
    E.Tracker.PlaySoundSafe(pick[1], pick[3])
end

local lastAlert = {}
local function AlertSighting(info, rev)
    if not rev or rev.state ~= "ACTIVE" then return end
    local R = E.P.revenge
    if not R.alertChat and not R.alertSound then return end
    local now = GetTime()
    if lastAlert[info.key] and now - lastAlert[info.key] < (R.alertThrottle or 120) then return end
    lastAlert[info.key] = now
    if R.alertChat then
        local lvl = info.level == -1 and "??" or tostring(info.level or "?")
        E.Print("|cffff3838Revenge target spotted:|r |c%s%s|r (%s %s)%s", E.ClassHex(info.class), E.FullName(info), lvl,
            E.LocalizedClass(info.class), info.guild and (" <" .. info.guild .. ">") or "")
    end
    if R.alertSound then NP.PlayRevengeSound() end
    E.Fire("REVENGE_SIGHTED", info)
end

-- "Hide in dungeons and raids" keeps the alerts quiet there too
local function QuietHere() return E.P.nameplates.hideInInstances and IsInInstance() and not E.IsTrackedArea() end

local function Sight(unit)
    if not E.P or not UnitExists(unit) or QuietHere() then return end
    -- a corpse is no danger; and not while you lie dead, right where they killed you
    if PlainBool(UnitIsDeadOrGhost(unit)) or PlainBool(UnitIsDead("player")) then return end
    local info = E.Tracker.ReadUnit(unit)
    if info then AlertSighting(info, E.GetRevenge(info.key)) end
end

-------------------------------------------------------------------------------
--  Update one plate
-------------------------------------------------------------------------------
local function Update(unit)
    Sight(unit)
    if not E.P or not E.P.nameplates.enabled or QuietHere() then Release(unit) return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then Release(unit) return end
    if not PlainBool(UnitIsPlayer(unit)) then Release(unit) return end

    local P = E.P.nameplates
    local info = E.Tracker.ReadUnit(unit)       -- attackable enemy player, or nil
    local key = info and info.key or E.Tracker.UnitKey(unit)
    local rev, tier, reason
    if info then
        E.Tracker.RememberSeen(info)
        rev = P.showRevenge and E.GetRevenge(info.key) or nil
        tier, reason = E.EvaluateMatchup(info.class, info.level)
    end
    -- the Skull also marks corpses and players no longer attackable
    local kill = RecentKill(key)
    local showTier = tier and ((tier == -1 and P.showEasy) or (tier >= (P.minTier or 2) and P.showHard))
    if not rev and not showTier and not kill then Release(unit) return end

    local o = active[unit]
    if not o then
        o = Acquire()
        active[unit] = o
    end
    o.key = key
    o:SetParent(plate)
    o:SetFrameStrata(plate:GetFrameStrata())
    o:SetFrameLevel(plate:GetFrameLevel() + 40)
    o:ClearAllPoints()
    o:SetPoint("CENTER", plate, "CENTER")
    o:Show()
    PaintRevenge(o, plate, rev)
    PaintStrip(o, plate, unit, tier, reason, kill, rev)
end

function NP.RefreshAll()
    for unit in pairs(active) do Release(unit) end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) then Update(u) end
    end
end

-- Several events can ask for it in one frame: once is enough
local due = false
local function RefreshSoon(sec)
    if due then return end
    due = true
    C_Timer.After(sec or 0, function() due = false; NP.RefreshAll() end)
end

-------------------------------------------------------------------------------
--  Test preview on your current target's plate (any unit, friendly too)
-------------------------------------------------------------------------------
local testOverlay
function NP.ShowTestBadge()
    local plate = C_NamePlate.GetNamePlateForUnit("target")
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then
        return false
    end
    testOverlay = testOverlay or CreateOverlay()
    local o = testOverlay
    o:SetParent(plate)
    o:SetFrameStrata(plate:GetFrameStrata())
    o:SetFrameLevel(plate:GetFrameLevel() + 40)
    o:ClearAllPoints()
    o:SetPoint("CENTER", plate, "CENTER")
    o:Show()
    PaintRevenge(o, plate, { state = "ACTIVE" })
    -- EUI's plate map is keyed by nameplateN, so find the target's token
    local unit = "target"
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) and PlainBool(UnitIsUnit(u, "target")) then unit = u; break end
    end
    PaintStrip(o, plate, unit, 3, nil, "killedMe", { state = "ACTIVE" })
    C_Timer.After(12, function()
        if testOverlay then Reset(testOverlay); testOverlay:Hide(); testOverlay:SetParent(holder) end
    end)
    return true
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
E.RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
    if IsSecret(unit) or not unit then return end
    -- EUI builds its plate on the same event: paint on the next frame so its
    -- health bar exists and the marker slot can be followed.
    C_Timer.After(0, function() if UnitExists(unit) then Update(unit) end end)
end)
E.RegisterEvent("PLAYER_TARGET_CHANGED", function() Sight("target") end)
E.RegisterEvent("UPDATE_MOUSEOVER_UNIT", function() Sight("mouseover") end)
E.RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    if IsSecret(unit) or not unit then return end
    Release(unit)
end)
E.RegisterEvent("UNIT_LEVEL", function(_, unit)
    if IsSecret(unit) or not unit then return end
    if unit:find("^nameplate") then Update(unit) end
end)
-- PvP switched on or off: a player becomes attackable, or stops being so
E.RegisterEvent("UNIT_FACTION", function(_, unit)
    if IsSecret(unit) or not unit then return end
    if unit == "player" then RefreshSoon()
    elseif unit:find("^nameplate") then Update(unit) end
end)
-- a real raid marker appearing in the same slot moves our strip aside
E.RegisterEvent("RAID_TARGET_UPDATE", function() RefreshSoon() end)
E.RegisterEvent("PLAYER_LEVEL_UP", function() C_Timer.After(0.2, NP.RefreshAll) end)
E.RegisterEvent("PLAYER_ENTERING_WORLD", function() C_Timer.After(0.5, NP.RefreshAll) end)
E.On("REVENGE_CHANGED", NP.RefreshAll)
E.On("OPTIONS_CHANGED", NP.RefreshAll)
E.On("ENCOUNTER_FINISHED", function() C_Timer.After(0.2, NP.RefreshAll) end)
E.On("DATA_CHANGED", NP.RefreshAll)
-- Skulls expire after the window: re-check once a minute
C_Timer.NewTicker(60, function()
    if not E.P then return end
    NP.RefreshAll()
    for key, at in pairs(lastAlert) do if GetTime() - at > 1800 then lastAlert[key] = nil end end
end)
-- Marker settings live in EllesmereUI's options: re-place when that panel closes
E.On("LOGIN", function()
    if EllesmereUI and EllesmereUI.RegisterOnHide then
        pcall(EllesmereUI.RegisterOnHide, EllesmereUI, function() C_Timer.After(0.1, NP.RefreshAll) end)
    end
end)
