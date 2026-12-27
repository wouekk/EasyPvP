-------------------------------------------------------------------------------
--  EasyPvP / UI_Meter.lua
--  The PvP meter: a small window with damage dealt and taken and your top
--  spells, live during a fight and frozen afterwards. "Recap" makes the same
--  window grow into the Fight Recap (UI_Browser.lua); the meter's numbers then
--  move to the bottom of its side column.
--
--  Mid-combat the damage-meter numbers are SECRET on the 12.x engine. They
--  are never compared or added here: they go straight into FontString /
--  StatusBar setters (which accept secrets), like EUI Damage Meters does.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E
local T = E.Theme
local H = T.H

local M = {}
E.Meter = M

local pcall, ipairs, min, max = pcall, ipairs, math.min, math.max
local IsSecret = E.IsSecret

local frame, mini
local escape                    -- shown while the recap is open: Escape hides it, and that closes the recap
local views = {}                -- where status, dealt and taken are shown: the small meter, the recap's side column
local rows = {}
local expanded = false
local hideTimer
local hideLater                 -- a fight ended while the recap was open: hide the small meter after it
local ScheduleHide

local COMPACT_W, ROWS_Y, ROW_H = 260, 122, 21
local EXPANDED_W, EXPANDED_H = 860, 620     -- wider than the usual 760: a list of fights beside a table

local function Store() return E.P.meter end

-- Number into a FontString, secret-safe.
local function SetNumber(fs, v)
    if v == nil then fs:SetText("0") return end
    if IsSecret(v) then
        if AbbreviateNumbers and pcall(function() fs:SetText(AbbreviateNumbers(v)) end) then return end
        if pcall(fs.SetFormattedText, fs, "%d", v) then return end
        fs:SetText("...")
        return
    end
    fs:SetText(E.FormatNumber(v))
end

local function SetSpellText(fs, id, name)
    if name then fs:SetText(name) return end
    if id ~= nil and C_Spell and C_Spell.GetSpellName then
        local ok = pcall(function() fs:SetText(C_Spell.GetSpellName(id) or "") end)
        if ok then return end
    end
    fs:SetText("?")
end

local function SetSpellIcon(tex, id, icon)
    if icon then tex:SetTexture(icon) return end
    if id ~= nil and C_Spell and C_Spell.GetSpellTexture then
        local ok = pcall(function() tex:SetTexture(C_Spell.GetSpellTexture(id) or 134400) end)
        if ok then return end
    end
    tex:SetTexture(134400)
end

local function SpellRow(i)
    local r = CreateFrame("Frame", nil, mini)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 12, -ROWS_Y - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", -12, 0)
    r.icon = T.Icon(r, 18)
    r.icon:SetPoint("LEFT")
    r.amount = T.Text(r, "sub", "text", "RIGHT")
    r.amount:SetPoint("RIGHT", -2, 0)
    r.name = T.Text(r, "sub", "dim")
    r.name:SetPoint("LEFT", 26, 0)
    r.name:SetPoint("RIGHT", -58, 0)
    -- hover: the spell's own tooltip (ids/names kept only when not secret)
    r:EnableMouse(true)
    T.TipBy(r, function(self)
        if self.spellID or self.spellName then E.Browser.ShowSpellTip(self, self.spellID, self.spellName, nil, "ANCHOR_LEFT")
        else GameTooltip:Hide() end
    end)
    return r
end

local function Close() if frame then frame:Hide() end end
M.Close = Close

local function Build()
    if frame then return frame end
    frame = T.Window({
        name = "EasyPvP_MeterFrame", width = COMPACT_W, height = ROWS_Y + 12, corner = 18,
        store = Store(), defPoint = "RIGHT", defX = -260, defY = -40,
        isLocked = function() return Store().locked end,
    })
    mini = CreateFrame("Frame", nil, frame.body)
    mini:SetAllPoints()

    local logo = T.Art(mini, "emblem", 28, 28)
    logo:SetPoint("TOPLEFT", 8, -6)
    local title = T.Text(mini, "strong")
    title:SetPoint("TOPLEFT", 40, -13)
    title:SetText("PvP meter")
    local close = T.IconButton(mini, "close", 24, Close, nil, "red")
    close:SetPoint("TOPRIGHT", -8, -8)
    frame.lock = T.IconButton(mini, "unlock", 24, function()
        Store().locked = not Store().locked
        M.UpdateLock()
    end, function() return Store().locked and "Locked. Click to unlock." or "Drag the window to move it. Click to lock it." end)
    frame.lock:SetPoint("RIGHT", close, "LEFT", -1, 0)
    local recap = T.Button(mini, "Recap", nil, 24, function() E.Browser.OpenRecap(nil, nil) end, "plain", nil, "EasyPvP_MeterRecap")
    recap:SetPoint("RIGHT", frame.lock, "LEFT", -5, 0)
    local line = T.Line(mini, 0.34)
    line:SetPoint("TOPLEFT", 0, -40); line:SetPoint("TOPRIGHT", 0, -40)

    local v = {}
    v.time = T.Text(mini, "sub", "dim", "RIGHT")
    v.time:SetPoint("TOPRIGHT", -13, -49)
    v.status = T.Text(mini, "sub")
    v.status:SetPoint("TOPLEFT", 12, -49); v.status:SetPoint("RIGHT", v.time, "LEFT", -8, 0)
    v.dealt = T.Bar(mini, 21, "dealt", "Dealt")
    v.dealt:SetPoint("TOPLEFT", 12, -69); v.dealt:SetPoint("RIGHT", -12, 0)
    v.taken = T.Bar(mini, 21, "red", "Taken")
    v.taken:SetPoint("TOPLEFT", 12, -93); v.taken:SetPoint("RIGHT", -12, 0)
    views[1] = v
    for i = 1, 6 do rows[i] = SpellRow(i) end

    frame:SetScript("OnShow", function() escape:SetShown(expanded); M.Refresh() end)
    -- not when only the whole interface was hidden (Alt-Z): the recap stays as it was
    frame:SetScript("OnHide", function(self)
        if self:IsShown() then return end
        if expanded then M.Collapse(true) end
        hideLater = false
    end)
    -- the recap closes with Escape, the small meter doesn't: they are one window
    escape = CreateFrame("Frame", "EasyPvP_RecapEscape", UIParent)
    escape:Hide()
    escape:SetScript("OnHide", function(self) if expanded and not self:IsShown() then Close() end end)
    T.CloseOnEscape(escape, "EasyPvP_RecapEscape", { notOwned = true })
    M.UpdateLock()
    return frame
end

-- The recap's side column shows the meter's numbers at its bottom.
function M.AddFacts(side)
    local rule = T.Line(side, 0.22)
    rule:SetPoint("BOTTOMLEFT", 16, 102); rule:SetPoint("BOTTOMRIGHT", -16, 102)
    local v = {}
    v.time = T.Text(side, "sub", "dim", "RIGHT")
    v.time:SetPoint("BOTTOMRIGHT", -17, 78)
    v.status = T.Text(side, "sub")
    v.status:SetPoint("BOTTOMLEFT", 16, 78); v.status:SetPoint("RIGHT", v.time, "LEFT", -8, 0)
    v.dealt = T.Bar(side, 21, "dealt", "Dealt")
    v.dealt:SetPoint("BOTTOMLEFT", 16, 46); v.dealt:SetPoint("RIGHT", -16, 0)
    v.taken = T.Bar(side, 21, "red", "Taken")
    v.taken:SetPoint("BOTTOMLEFT", 16, 22); v.taken:SetPoint("RIGHT", -16, 0)
    views[2] = v
end

function M.UpdateLock()
    if not frame then return end
    frame.lock.glyph:SetGlyph(Store().locked and "lock" or "unlock")
end

local RESULT = {          -- of the whole fight, with a name
    WIN = H.win .. "Won|r vs %s", LOSS = H.red .. "Lost|r vs %s", TRADE = H.trade .. "Traded|r with %s",
    DIED = H.red .. "You died|r vs %s",
}
local function DimResults()          -- in a colour of the theme: written again when that changes
    RESULT.ESCAPE = H.dim .. "Escaped|r vs %s"
    RESULT.OTHER = H.dim .. "Others killed|r %s"
end
DimResults()

local function Named(rec, first)
    local name = rec and rec.name and (first and rec.name or E.FullName(rec)) or "?"
    return "|c" .. E.ClassHex(rec and rec.class) .. name .. "|r"
end

-- who, and for how long
local function StatusText(live, cur)
    if live.status then return live.status, E.FormatDuration(live.duration) end
    if cur then
        local names = {}
        for i = 1, min(2, #cur.order) do
            names[#names + 1] = Named(cur.enemies[cur.order[i]], #cur.order > 1)
        end
        local more = #cur.order > 2 and (" +" .. (#cur.order - 2)) or ""
        return ("%sFighting|r %s%s"):format(H.red, table.concat(names, ", "), more), E.FormatDuration(live.duration)
    end
    local enc = E.Tracker.lastEncounter
    if not enc then return H.faint .. "No PvP fight yet|r", "" end
    local snap = enc.snapshot and enc.snapshot[enc.primary]
    local name = Named(snap or enc.primary and { name = E.KeyName(enc.primary) }, true)          -- little room: the first name
    return (RESULT[enc.outcome] or RESULT.ESCAPE):gsub("%%s", function() return name end), E.FormatDuration(enc.duration)
end

-- How complete the numbers are: nil, "partial" or "hidden"
local function DamageStatus(live)
    if M.override or E.Tracker.cur then return live.damageStatus end
    return E.Tracker.lastEncounter and E.Tracker.lastEncounter.damageStatus
end

local function PaintView(v, live, status, lasted)
    local lost = DamageStatus(live)
    v.status:SetText(status)
    v.time:SetText(lasted)
    SetNumber(v.dealt.right, live.dealt)
    SetNumber(v.taken.right, live.taken)
    if live.pending then
        -- the engine hides per-target numbers mid-fight; player-only totals
        -- appear the moment combat ends (mob damage is never shown)
        v.dealt.right:SetText(H.faint .. "after fight|r")
        v.taken.right:SetText(H.faint .. "after fight|r")
        v.dealt:SetMinMaxValues(0, 1); v.dealt:SetValue(0)
        v.taken:SetMinMaxValues(0, 1); v.taken:SetValue(0)
    elseif lost == "hidden" then
        -- never readable: that is not the same as no damage
        for _, bar in ipairs({ v.dealt, v.taken }) do
            bar.right:SetText(H.faint .. "not available|r")
            bar:SetMinMaxValues(0, 1); bar:SetValue(0)
        end
    elseif live.secret then
        -- proportions need plain numbers: bars show the raw amounts engine-side
        pcall(function()
            v.dealt:SetMinMaxValues(0, 1); v.dealt:SetValue(1)
            v.taken:SetMinMaxValues(0, 1); v.taken:SetValue(1)
        end)
    else
        local d, t = live.dealt or 0, live.taken or 0
        local top = max(d, t, 1)
        v.dealt:SetMinMaxValues(0, top); v.dealt:SetValue(d)
        v.taken:SetMinMaxValues(0, top); v.taken:SetValue(t)
        if lost == "partial" and v == views[2] then          -- narrow: the "+" says it
            v.dealt.right:SetText(E.FormatNumber(d) .. "+")
            v.taken.right:SetText(E.FormatNumber(t) .. "+")
        elseif lost == "partial" then          -- some of it is missing: at least this much
            v.dealt.right:SetText(H.text .. "incomplete|r  " .. E.FormatNumber(d) .. "+")
            v.taken.right:SetText(H.text .. "incomplete|r  " .. E.FormatNumber(t) .. "+")
        end
    end
end

function M.Refresh()
    if not frame or not frame:IsShown() then return end
    local live = M.override and M.override() or E.Tracker.GetLive()
    local status, lasted = StatusText(live, E.Tracker.cur)
    for _, v in pairs(views) do PaintView(v, live, status, lasted) end
    if expanded then return end

    local n = min(Store().topSpells or 4, #rows)
    for i = 1, #rows do
        local r = rows[i]
        local sp = live.spells[i]
        if i <= n and sp then
            SetSpellIcon(r.icon, sp.id, sp.icon)
            SetSpellText(r.name, sp.id, sp.name)
            SetNumber(r.amount, sp.total)
            local id, name = E.PlainNumber(sp.id), E.PlainString(sp.name)
            local other = id ~= r.spellID or name ~= r.spellName
            r.spellID, r.spellName = id, name
            r:Show()
            if other then T.FreshTip(r) end          -- the rows change places under the mouse
        else
            r:Hide()
            T.FreshTip(r)
        end
    end
    frame:SetHeight(ROWS_Y + min(n, #live.spells) * ROW_H + 11)
end

-- Fight Recap lives inside this window: the meter grows into it.
function M.ShowRecap()
    Build()
    if hideTimer then hideTimer:Cancel(); hideTimer = nil; hideLater = true end
    local hub = E.Browser.BuildHub(frame.body, Close)
    expanded = true
    mini:Hide()
    frame:SetSize(EXPANDED_W, EXPANDED_H)
    frame:Show()
    hub:Show()
    escape:Show()
    M.Refresh()
end

function M.Collapse(silent)
    if not frame then return end
    -- no small meter to go back to: the window just closes (its OnHide comes here again)
    if not silent and not Store().enabled then frame:Hide() return end
    expanded = false
    escape:Hide()
    E.Browser.ForgetChoice()
    E.Browser.BuildHub(frame.body, Close):Hide()
    mini:Show()
    frame:SetSize(COMPACT_W, ROWS_Y + 12)
    if not silent then
        M.Refresh()
        if hideLater then ScheduleHide() end
    end
end

function M.IsRecapOpen() return expanded and frame and frame:IsShown() end

function M.Apply()
    if frame then T.ApplyPosition(frame, Store(), "RIGHT", -260, -40) end
end

-- Shows the small meter (or leaves the recap open). False when the meter is switched off.
function M.Show()
    if not Store().enabled then return false end
    Build()
    if hideTimer then hideTimer:Cancel(); hideTimer = nil end
    frame:Show()
    M.Refresh()
    return true
end

function M.Toggle()
    if frame and frame:IsShown() and (Store().enabled or not expanded) then frame:Hide() return end
    if not M.Show() then
        E.Print("The PvP meter is switched off. Turn on \"Use the meter\" in |cffe0484c/epvp options|r, page Fights. The recap still opens with |cffe0484c/epvp recap|r.")
    end
end

-- After a fight the small meter goes away again, whoever opened it. Not the
-- recap, and not while the mouse is on it: then it is tried again.
ScheduleHide = function(delay)
    if hideTimer then hideTimer:Cancel(); hideTimer = nil end
    hideLater = expanded
    if not Store().autoHide or expanded or not frame or not frame:IsShown() then return end
    hideTimer = C_Timer.NewTimer(delay or Store().hideDelay or 20, function()
        hideTimer = nil
        if expanded or E.Tracker.cur or M.override or not Store().autoHide then return end
        if frame:IsMouseOver() then ScheduleHide(3) else frame:Hide() end
    end)
end

-------------------------------------------------------------------------------
E.On("TOGGLE_METER", M.Toggle)
E.On("ENCOUNTER_STARTED", function() if Store().autoShow then M.Show() end end)
E.On("ENCOUNTER_UPDATE", M.Refresh)
E.On("LOOKS_CHANGED", function() DimResults(); M.Refresh() end)
E.On("METER_TICK", M.Refresh)
E.On("ENCOUNTER_FINISHED", function() M.Refresh(); ScheduleHide() end)
E.On("ENCOUNTER_DISCARDED", function() M.Refresh(); ScheduleHide() end)
E.On("OPTIONS_CHANGED", function()
    M.UpdateLock()
    if frame and frame:IsShown() and not expanded and not Store().enabled then frame:Hide() end
    M.Refresh()
end)
E.On("LOGIN", function()
    -- the meter shows the last saved fight until there is a new one
    local fights = E.char.encounters
    E.Tracker.lastEncounter = E.Tracker.lastEncounter or fights[#fights]
    T.RegisterMover("EasyPvP_Meter", "EasyPvP Meter", function() return Build() end, Store, M.Apply,
        function() return not Store().enabled end)
end)
