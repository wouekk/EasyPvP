-------------------------------------------------------------------------------
--  EasyPvP / UI_Browser.lua
--  The Nemesis browser (searchable, sortable) and the Fight Recap, whose pages
--  are shown inside the PvP meter window (UI_Meter.lua).
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E
local T = E.Theme
local H = T.H

local B = {}
E.Browser = B

local pairs, ipairs, tostring, format, lower = pairs, ipairs, tostring, string.format, string.lower
local tsort = table.sort

local browser, recap
local selectedKey, selectedFight        -- the row clicked last in the browser; a fight's row also has its id
local items = {}

local OUTCOME_TEXT = {
    WIN = H.win .. "Killed|r",
    LOSS = H.red .. "Killed by|r",
    TRADE = H.trade .. "Traded|r",     -- you killed someone and died in the same fight
    DIED = H.red .. "You died|r",      -- nobody is named as the killer
}
local function DimOutcomes()           -- in a colour of the theme: written again when that changes
    OUTCOME_TEXT.ESCAPE = H.dim .. "Escaped|r"
    OUTCOME_TEXT.OTHER = H.dim .. "Killed by others|r"
end
DimOutcomes()

local function LevelText(lvl)
    if lvl == -1 then return "??" end
    return lvl and tostring(lvl) or "-"
end

local function RevengeText(r)
    if not r then return "" end
    if r.state == "AVENGED" then return H.trade .. "Avenged|r" end
    return H.red .. "Revenge|r"
end

local function NameText(name, class)
    return "|c" .. E.ClassHex(class) .. (name or "?") .. "|r"
end

-- "First Surname" of a player record, snapshot or revenge entry, else from the key
local function FullName(rec, key)
    return rec and rec.name and E.FullName(rec) or key and E.KeyName(key) or nil
end

-- A player by key: name with surname, class
local function Who(key, enc)
    local s = enc and enc.snapshot and enc.snapshot[key]
    local p = E.GetPlayer(key) or E.GetRevenge(key)
    local name = FullName(p, nil) or FullName(s, key) or "?"
    return name, (p and p.class) or (s and s.class), (p and p.name) or (s and s.name) or name
end

-- Did you take revenge on this player in this fight?
local function Avenged(enc, key)
    if type(enc.revenge) ~= "table" then return enc.revenge and true or false end
    for _, k in ipairs(enc.revenge) do if k == key then return true end end
    return false
end

-------------------------------------------------------------------------------
--  Data
-------------------------------------------------------------------------------
local SORTERS = {
    name = function(a, b) return (a.name or "") < (b.name or "") end,
    level = function(a, b)
        local la, lb = a.level == -1 and 999 or (a.level or 0), b.level == -1 and 999 or (b.level or 0)
        return la < lb
    end,
    record = function(a, b)
        local da, db = (a.losses or 0) - (a.wins or 0), (b.losses or 0) - (b.wins or 0)
        if da ~= db then return da < db end
        return (a.losses or 0) < (b.losses or 0)
    end,
    zone = function(a, b) return (a.zone or "") < (b.zone or "") end,
    lastSeen = function(a, b) return (a.seen or 0) < (b.seen or 0) end,
    revenge = function(a, b)
        local ra = a.revenge and (a.revenge.state == "ACTIVE" and 2 or 1) or 0
        local rb = b.revenge and (b.revenge.state == "ACTIVE" and 2 or 1) or 0
        if ra ~= rb then return ra < rb end
        return (a.seen or 0) < (b.seen or 0)
    end,
}

local function PlayerItem(key, p, r)
    p = p or {}
    r = r or E.GetRevenge(key)
    return {
        kind = "player", key = key,
        name = FullName(p.name and p or r, key),
        class = p.class or (r and r.class), level = p.level or (r and r.level),
        guild = p.guild or (r and r.guild),
        wins = p.wins or 0, losses = p.losses or 0, escapes = p.escapes or 0,
        zone = p.lastZone, seen = p.lastSeen or (r and r.last), revenge = r,
        lastKilledMe = p.lastKilledMe, lastKilledByMe = p.lastKilledByMe,
    }
end

local function Matches(it, q)
    if not q or q == "" then return true end
    local hay = lower((it.name or "") .. " " .. (it.guild or "") .. " " .. (it.zone or "") .. " " .. (it.class or "")
        .. (it.others or ""))
    return hay:find(q, 1, true) ~= nil
end

-- Everyone in a fight, for the search: names, guilds and classes
local function Everyone(enc)
    local out = {}
    for _, list in ipairs({ enc.enemies or {}, enc.assists or {}, { enc.killer } }) do
        for _, key in ipairs(list) do
            local s = enc.snapshot and enc.snapshot[key]
            out[#out + 1] = " " .. (FullName(s, key) or "") .. " " .. Who(key, enc)
            if s then out[#out + 1] = " " .. (s.guild or "") .. " " .. (s.class or "") end
        end
    end
    return table.concat(out)
end

local function BuildItems()
    wipe(items)
    local tab = E.P.browser.tab
    local q = browser and lower(browser.search:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
    if tab == "fights" then
        local list = E.char.encounters
        for i = #list, 1, -1 do
            local enc = list[i]
            local snap = enc.snapshot and enc.snapshot[enc.primary] or {}
            local it = { kind = "fight", enc = enc, key = enc.primary, name = enc.primary and Who(enc.primary, enc) or "?",
                class = snap.class, level = snap.level, zone = enc.zone, seen = enc.t, guild = snap.guild,
                others = q ~= "" and Everyone(enc) or nil }
            if Matches(it, q) then items[#items + 1] = it end
        end
        return items
    end
    if tab == "revenge" then
        for key, r in pairs(E.RevengeTable()) do
            local it = PlayerItem(key, E.GetPlayer(key), r)
            if Matches(it, q) then items[#items + 1] = it end
        end
    else
        for key, p in pairs(E.char.players) do
            if tab == "all" or (p.losses or 0) > 0 then
                local it = PlayerItem(key, p)
                if Matches(it, q) then items[#items + 1] = it end
            end
        end
    end
    local sortKey = E.P.browser.sort or "lastSeen"
    local fn = SORTERS[sortKey] or SORTERS.lastSeen
    local desc = E.P.browser.sortDesc
    tsort(items, function(a, b)
        if desc then return fn(b, a) end
        return fn(a, b)
    end)
    return items
end

-------------------------------------------------------------------------------
--  Browser window
-------------------------------------------------------------------------------
local W, HIGH = 820, 560
local COLUMNS = {
    { key = "name",     label = "Name",      x = 16,  width = 134 },
    { key = "level",    label = "Level",     x = 150, width = 42, justify = "RIGHT" },
    { key = "record",   label = "W - L",     x = 212, width = 66 },
    { key = "zone",     label = "Last zone", x = 286, width = 134 },
    { key = "lastSeen", label = "Seen",      x = 428, width = 66 },
    { key = "revenge",  label = "Revenge",   x = 502 },
}

local function MakeRow(list)
    local row = CreateFrame("Button", nil, list)
    T.Chosen(row)
    T.Hover(row)
    row.cells = {}
    for i, col in ipairs(COLUMNS) do row.cells[i] = T.Cell(row, col, i == 1 and "strong" or "sub", i == 1 and "text" or "dim") end
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, mouse)
        local it = self.item
        if not it then return end
        selectedKey, selectedFight = it.key, it.enc and it.enc.id
        if mouse == "LeftButton" then E.Fire("OPEN_RECAP", it.key, selectedFight) end
        B.Refresh()
    end)
    T.Tip(row, function(self, tip)
        local it = self.item
        if not it then return end
        tip:AddLine(it.name or "?", E.ClassColor(it.class))
        tip:AddLine(format("Level %s %s", LevelText(it.level), E.LocalizedClass(it.class)), 1, 1, 1)
        if it.guild then tip:AddLine(H.win .. "<" .. it.guild .. ">|r") end
        if it.kind == "player" then
            tip:AddLine(H.dim .. format("Won %d, lost %d, escaped %d", it.wins, it.losses, it.escapes) .. "|r")
        else
            tip:AddLine(OUTCOME_TEXT[it.enc.outcome] or it.enc.outcome)
            local more = {}
            for _, k in ipairs(it.enc.enemies or {}) do
                if k ~= it.key then
                    local name, class = Who(k, it.enc)
                    more[#more + 1] = NameText(name, class)
                end
            end
            if #more > 0 then tip:AddLine(H.faint .. "Also there:|r " .. table.concat(more, ", "), 1, 1, 1, true) end
        end
        tip:AddLine(H.faint .. "Click for the fight recap. Right-click to select.|r")
    end)
    return row
end

local function FillRow(row, it)
    local c = row.cells
    c[1]:SetText(NameText(it.name, it.class))
    c[2]:SetText(LevelText(it.level))
    if it.kind == "fight" then
        local enc = it.enc
        c[3]:SetText(enc.outcome == "OTHER" and H.dim .. "By others|r" or OUTCOME_TEXT[enc.outcome] or enc.outcome)
        c[6]:SetText(enc.revenge and (H.trade .. "Revenge!|r") or (enc.test and (H.faint .. "test|r") or ""))
    else
        c[3]:SetText(format("%s%d - %d|r", it.wins >= it.losses and H.win or H.red, it.wins, it.losses))
        c[6]:SetText(RevengeText(it.revenge))
    end
    c[4]:SetText(it.zone or "-")
    c[5]:SetText(E.FormatAgo(it.seen))
    row:SetChosen(it.key ~= nil and it.key == selectedKey and (it.enc and it.enc.id) == selectedFight)
end

local function SortBy(key)
    local P = E.P.browser
    if P.tab == "fights" then return end          -- the log is always newest first
    if P.sort == key then
        P.sortDesc = not P.sortDesc
    else
        P.sort = key
        P.sortDesc = (key == "lastSeen" or key == "revenge" or key == "record")
    end
    B.Refresh()
end

-- Is this text a word people search with (a zone, guild or class) and no name?
local function IsFilter(text)
    local q = lower(text)
    local function has(s) return type(s) == "string" and lower(s):find(q, 1, true) ~= nil end
    if has(E.GetLocation and (E.GetLocation())) then return true end
    for _, class in ipairs(E.CLASS_ORDER) do
        if lower(E.LocalizedClass(class)) == q or lower(class) == q then return true end
    end
    for _, t in ipairs({ E.char.players, E.RevengeTable() }) do
        for _, p in pairs(t) do if has(p.guild) or has(p.lastZone) then return true end end
    end
    for _, enc in ipairs(E.char.encounters) do if has(enc.zone) then return true end end
    return false
end

-- The player a button is about, and how it was named: the row you selected, else
-- a player whose name is in the search box, else your target. When several known
-- players have the name in the search box, it answers nil, "several".
local function Meant()
    if selectedKey then return selectedKey, "selected" end
    local q = (browser.search:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local found = q ~= "" and E.FindPlayers(q) or {}
    if #found == 1 then return found[1], "typed" end
    if #found > 1 then return nil, "several" end
    -- a word that only filters the list (a zone, a guild) leaves the target; an unknown name doesn't
    if q ~= "" and not IsFilter(q) then return nil, "unknown" end
    local info = E.Tracker.ReadUnit("target")
    if info then return info.key, "target", info end
    return nil, q ~= "" and "unknown" or nil
end

-- For the buttons: the same, but only a player who is on the Revenge list
local function MeantForRemoval()
    local key, how = Meant()
    return key and E.GetRevenge(key) and key or nil, key, how
end

local function Mark(key)
    E.SetRevenge(key, true)
    E.Print("Marked %s as a Revenge Target.", (Who(key)))
end

local function LooksLikeName(s) return type(s) == "string" and s:find("^[%a\128-\255']+$") ~= nil end

-- Marks the player somebody typed. An unknown name only becomes a new player
-- when it is whole and the player says yes.
local function MarkByName(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local found = E.FindPlayers(text)
    if #found == 1 then Mark(found[1]) return end
    if #found > 1 then
        local names = {}
        for i, key in ipairs(found) do names[i] = NameText(Who(key)) end
        E.Print("Several players are called that: %s. Type the full name, or pick one in the list.", table.concat(names, ", "))
        return
    end
    local first, surname = E.ParseName(E.CapitalizeName(text) or text)
    if IsFilter(text) then
        E.Print("\"%s\" is no player you have met. Pick someone in the list, or type a player's full name.", text)
        return
    end
    if not LooksLikeName(first) or (E.IS_FOREVER and not LooksLikeName(surname)) then
        E.Print("Nobody you have met is called \"%s\". To add somebody new, type the first name and the surname.", text)
        return
    end
    local name = E.FullName({ name = first, surname = surname })
    E.Confirm("Add " .. name .. "?", "You have not met this player yet. The name has to be exactly right for the mark to show.", "Add revenge",
        function()
            local p = E.TouchPlayer({ name = first, surname = surname })
            if p then Mark(p.key or E.MakeKey(first, nil, surname)) end
        end)
end

local function AddRevenge()
    local key, how, info = Meant()
    if key then
        if info and not E.GetPlayer(key) then E.TouchPlayer(info) end
        Mark(key)
    elseif how then MarkByName(browser.search:GetText())
    else E.Print("Select a player, type a name in the search box, or target one.") end
end

-- Asks first. After a yes the entry is gone; the player's fights stay.
local function AskRemoval(key)
    local name = Who(key)
    E.Confirm("Remove " .. name .. "?", E.P.revenge.accountWide
        and "Takes this player off the Revenge list of all your characters. Your fights stay."
        or "Takes this player off your Revenge list. Your fights stay.", "Remove",
        function()
            E.ClearRevenge(key)
            E.Print("Removed %s from Revenge.", name)
        end)
end

local function RemoveRevenge()
    local key, other, how = MeantForRemoval()
    if key then AskRemoval(key)
    elseif other then E.Print("%s is not on your Revenge list.", (Who(other)))
    elseif how == "several" then E.Print("Several players have that name. Pick one in the list.")
    else E.Print("Select a player on your Revenge list, type the name in the search box, or target one.") end
end

local function PaintButtons()
    local key = MeantForRemoval()
    browser.remove:SetLabel(key and "Remove " .. Who(key) or "Remove revenge")
    browser.remove:SetDead(not key)
    T.FreshTip(browser.add); T.FreshTip(browser.remove)
end

local PAGES = {
    { "revenge", "Revenge", "revenge", "Players who killed you, until you clear them." },
    { "killers", "Killers", "skull", "Everyone who has killed you." },
    { "all", "All players", "people", "Every enemy player you have met." },
    { "fights", "Fight log", "list", "Your fights, newest first." },
}

local function BuildBrowser()
    if browser then return browser end
    browser = T.Window({
        name = "EasyPvP_BrowserFrame", width = W, height = HIGH,
        store = E.P.browser, defPoint = "CENTER", defX = -120, defY = 40, escape = true,
    })
    local book = T.Book(browser.body, PAGES, function(key)
        E.P.browser.tab = key
        B.Refresh()
    end, function() browser:Hide() end)
    browser.book = book
    local opt = T.IconButton(book.head, "gear", 30, function() E.Fire("TOGGLE_OPTIONS") end, "Options")
    opt:SetPoint("RIGHT", book.close, "LEFT", -2, 0)
    local meter = T.IconButton(book.head, "meter", 30, function() E.Fire("TOGGLE_METER") end, "PvP meter")
    meter:SetPoint("RIGHT", opt, "LEFT", -2, 0)

    local c = book.page
    local add = T.Button(c, "Add revenge", 138, 30, AddRevenge, "gold", "revenge", "EasyPvP_BrowserAdd")
    add:SetPoint("TOPRIGHT")
    T.Tip(add, function(_, t)
        local key, how, info = Meant()
        if key then t:AddLine("Marks " .. (info and E.FullName(info) or (Who(key))) .. ".", 1, 1, 1)
        elseif how == "several" then t:AddLine("Several players have that name. Type the full name.", 1, 1, 1, true)
        elseif how then t:AddLine("Adds the name in the search box, if it is a player's full name.", 1, 1, 1, true) end
        t:AddLine("For the row you selected, else the name in the search box, else your target.", 0.7, 0.7, 0.7, true)
    end)
    browser.add = add
    browser:HookScript("OnHide", function(self) if not self:IsShown() then selectedKey, selectedFight = nil, nil end end)
    browser.search = T.Field(c, W - T.SIDE - T.PAD * 2 - 138 - 8, 30, "Search name, guild, zone or class", nil, "EasyPvP_BrowserSearch")
    browser.search:SetPoint("TOPLEFT")
    browser.search:HookScript("OnTextChanged", function() B.Refresh() end)

    browser.box = T.Table(c, COLUMNS, 34, MakeRow, FillRow, SortBy)
    browser.box:SetPoint("TOPLEFT", 0, -42)
    browser.box:SetPoint("BOTTOMRIGHT", 0, 40)

    local remove = T.Button(c, "Remove revenge", nil, 28, RemoveRevenge, "plain", nil, "EasyPvP_BrowserRemove")
    remove:SetPoint("BOTTOMLEFT")
    T.Tip(remove, function(_, t)
        local key, other = MeantForRemoval()
        if key then t:AddLine("Takes " .. Who(key) .. " off your Revenge list. Asks first.", 1, 1, 1, true)
        elseif other then t:AddLine(Who(other) .. " is not on your Revenge list.", 1, 1, 1, true)
        else t:AddLine("Nobody is chosen.", 1, 1, 1) end
        t:AddLine("For the row you selected, else the name in the search box, else your target.", 0.7, 0.7, 0.7, true)
    end)
    browser.remove = remove
    local clear = T.Button(c, "Clear all revenge", nil, 28, function()
        E.Confirm("Clear all revenge?", E.P.revenge.accountWide
            and "This empties the Revenge list of all your characters. Your fights stay."
            or "This empties this character's Revenge list. Your fights stay.", "Clear all",
            function() E.ClearAllRevenge() end)
    end, "quiet", nil, "EasyPvP_BrowserClear")
    clear:SetPoint("LEFT", remove, "RIGHT", 6, 0)
    browser.count = T.Text(c, "cap", "faint", "RIGHT")
    browser.count:SetPoint("BOTTOMRIGHT", -2, 8)

    browser:SetScript("OnShow", function() B.Refresh() end)
    local tab = E.P.browser.tab
    book:Open(book.nav[tab] and tab or "revenge")
    return browser
end

local lastPage, lastOrder          -- what the list showed last: page and search, and how it was sorted
function B.Refresh()
    if not browser or not browser:IsShown() then return end
    local P, box = E.P.browser, browser.box
    local tab = P.tab
    local page = tab .. "\n" .. lower(browser.search:GetText() or "")
    local order = page .. "\n" .. tostring(P.sort) .. tostring(P.sortDesc)
    if page ~= lastPage then selectedKey, selectedFight = nil, nil end
    BuildItems()
    local listed
    for _, it in ipairs(items) do
        if it.key == selectedKey and (it.enc and it.enc.id) == selectedFight then listed = true; break end
    end
    if not listed then selectedKey, selectedFight = nil, nil end
    box.list:SetItems(items, order ~= lastOrder)
    lastPage, lastOrder = page, order
    PaintButtons()
    if #items > 0 then box.empty:Say()
    elseif browser.search:GetText() ~= "" then box.empty:Say("Nobody found", "Try a shorter word, or another page.")
    elseif tab == "revenge" then box.empty:Say("No revenge targets", "Players who kill you show up here.")
    elseif tab == "fights" then box.empty:Say("No fights logged yet", "Fights with other players are kept here. Try /epvp test.")
    else box.empty:Say("Nobody here yet", "Players you fight show up here.") end
    box.heads[3].text:SetText(tab == "fights" and "Outcome" or "W - L")
    box:ShowSort(tab ~= "fights" and (P.sort or "lastSeen") or nil, P.sortDesc)
    browser.count:SetText(#items .. " shown")
    local n = 0
    for _, r in pairs(E.RevengeTable()) do if r.state == "ACTIVE" then n = n + 1 end end
    browser.book.nav.revenge.count:SetText(n > 0 and n or "")
end

function B.Toggle()
    BuildBrowser()
    browser:SetShown(not browser:IsShown())
end

-------------------------------------------------------------------------------
--  Fight Recap page
-------------------------------------------------------------------------------
local recapKey, recapEncID, recapTab = nil, nil, "taken"     -- no key: nothing was picked, the newest fight is shown
local recapEnc                          -- the fight on screen
local seenKey, seenEnc, seenTab         -- what the lists showed last
local encList = {}

-- Spell id for a row: its own, else looked up by name (works for spells the
-- client knows; ranks of the same spell share one tooltip text).
local nameToID = {}
local function ResolveSpellID(id, name)
    if type(id) == "number" then return id end
    if not name or name == "Melee" then return nil end
    if nameToID[name] ~= nil then return nameToID[name] or nil end
    local found = false
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        if ok and type(info) == "table" and type(info.spellID) == "number" then found = info.spellID end
    end
    nameToID[name] = found
    return found or nil
end
B.ResolveSpellID = ResolveSpellID

-- Game spell tooltip (with its debuff / effect text) plus our own lines below
-- Spell text the client hasn't loaded yet: ask for it and show the tooltip
-- again once it arrives (while the mouse is still on the same thing).
local tipArgs
local tipWaiter
local function WaitForSpellData(id)
    if not (C_Spell and C_Spell.RequestLoadSpellData and C_Spell.IsSpellDataCached) then return end
    local ok, cached = pcall(C_Spell.IsSpellDataCached, id)
    if not ok or cached then return end
    pcall(C_Spell.RequestLoadSpellData, id)
    if not tipWaiter then
        tipWaiter = CreateFrame("Frame")
        tipWaiter:SetScript("OnEvent", function(_, _, loadedID, success)
            local a = tipArgs
            if a and success and loadedID == a.id and GameTooltip:IsOwned(a.owner) then
                B.ShowSpellTip(a.owner, a.id, a.name, a.lines, a.anchor, a.school, true)
            end
        end)
        pcall(tipWaiter.RegisterEvent, tipWaiter, "SPELL_DATA_LOAD_RESULT")
    end
end

function B.ShowSpellTip(owner, id, name, lines, anchor, schoolMask, isRetry)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    id = ResolveSpellID(id, name)
    tipArgs = { owner = owner, id = id, name = name, lines = lines, anchor = anchor, school = schoolMask }
    local shown = false
    if id and GameTooltip.SetSpellByID then shown = pcall(GameTooltip.SetSpellByID, GameTooltip, id) end
    if not shown or GameTooltip:NumLines() == 0 then
        GameTooltip:SetText(name or "?", T.C.text[1], T.C.text[2], T.C.text[3])
        if name == "Melee" or name == "Attack" or name == "Auto Attack" then
            GameTooltip:AddLine("Auto attack (weapon swings).", 0.8, 0.8, 0.8, true)
        end
    end
    if id and not isRetry then WaitForSpellData(id) end
    -- what it is: school of magic and loss-of-control type
    local SI = E.SpellInfo
    if SI then
        local school, ctrl = SI.Get(id, name, schoolMask)
        local st = SI.SchoolText(school)
        local cl, cdesc = SI.ControlLabel(ctrl)
        if st or cl then GameTooltip:AddLine(" ") end
        if st then GameTooltip:AddLine(H.faint .. "School:|r " .. st, 1, 1, 1) end
        if cl then
            GameTooltip:AddLine(H.faint .. "Effect:|r " .. cl, 1, 1, 1)
            GameTooltip:AddLine(cdesc, 0.8, 0.8, 0.85, true)
        end
    end
    if lines and #lines > 0 then
        GameTooltip:AddLine(" ")
        for _, l in ipairs(lines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    end
    GameTooltip:Show()
end

-- A tooltip of words only, where there is no spell
local function PlainTip(owner, title, line)
    tipArgs = nil
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1, 1, true)
    if line then GameTooltip:AddLine(line, 0.85, 0.85, 0.9, true) end
    GameTooltip:Show()
end

local KIND_COLOR = {
    SLOW = "trade", COOLDOWN = "dealt", INTERRUPTED = "red",
    CAST = "dim", CC = "trade", INTERRUPT = "dealt", DEFENSIVE = "win", BUFF = "dealt", DEBUFF = "trade",
    IMMUNE = "red", MISS = "red", ERROR = "red", KILL = "win", DEATH = "red",
}
local KIND_LABEL = {
    SLOW = "Slow", COOLDOWN = "Cooldown", INTERRUPTED = "Interrupted",
    CAST = "Cast", CC = "CC", INTERRUPT = "Kick", DEFENSIVE = "Defensive", BUFF = "Buff", DEBUFF = "Debuff",
    IMMUNE = "Immune", MISS = "Miss", ERROR = "Error", KILL = "Kill", DEATH = "Death",
}
local KIND_ICONS = { KILL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", DEATH = 136198, ERROR = 132311, IMMUNE = 135896,
    SLOW = "Interface\\Icons\\Spell_Frost_FrostBolt02", COOLDOWN = "Interface\\Icons\\Spell_Nature_Lightning",
    INTERRUPTED = "Interface\\Icons\\Spell_Frost_IceShock" }

-- A player of the fight on screen. Rows are narrow and use the first name.
local function PlayerName(key, full)
    local name, class, first = Who(key, recapEnc)
    return NameText(full and name or first, class)
end

-- Damage by spell -------------------------------------------------------------
local DAMAGE_COLS = {
    { label = "Spell", x = 16,  width = 180 },
    { label = "Hits",  x = 212, width = 40, justify = "RIGHT" },
    { label = "Crits", x = 262, width = 40, justify = "RIGHT" },
    { label = "Total", x = 316, width = 60, justify = "RIGHT" },
    { label = "Share", x = 386, justify = "RIGHT" },
}
-- the game never tells how often your spells hit, only your casts are known
local DEALT_COLS = {
    DAMAGE_COLS[1],
    { label = "Casts", x = 262, width = 40, justify = "RIGHT" },
    DAMAGE_COLS[4], DAMAGE_COLS[5],
}

local function DamageRow(list, cols)
    local row = CreateFrame("Frame", nil, list)
    row.inset = 42
    row.bar = T.Fill(row, "BACKGROUND", "dealt", 0.16, 0)      -- its share of the damage
    row.bar:SetPoint("TOPLEFT", 1, -1); row.bar:SetPoint("BOTTOMLEFT", 1, 1)
    row.icon = T.Icon(row, 20)
    row.icon:SetPoint("LEFT", 14, 0)
    row.name = T.Text(row, "sub", "text")
    row.name:SetPoint("LEFT", 42, 0)
    row.name:SetWidth(160)
    row.cells = {}
    for i = 2, #cols do
        local total = cols[i].label == "Total"
        row.cells[i] = T.Cell(row, cols[i], total and "strong" or "sub", total and "text" or "dim")
    end
    T.Hover(row)
    row:EnableMouse(true)
    T.TipBy(row, function(self)
        local a = self.item
        B.ShowSpellTip(self, a.id, a.name, self.tipLines, nil, a.school)
    end)
    return row
end

local function FillDamage(row, a)
    local dealt = recapTab == "dealt"
    local pct = a.pct or 0
    row.icon:SetTexture(a.icon or E.Tracker.SpellIcon(a.id) or 135274)
    row.name:SetText(a.name or "?")
    local c = row.cells
    if dealt then c[2]:SetText(a.casts and tostring(a.casts) or "-")
    else
        local none = recap.counted and "-" or ""
        c[2]:SetText(a.hits and tostring(a.hits) or none)
        c[3]:SetText(a.crits and tostring(a.crits) or none)
    end
    c[#c - 1]:SetText(E.FormatNumber(a.total))
    c[#c]:SetText(format("%.0f%%", pct * 100))
    row.bar:SetWidth(math.max(1, ((row:GetWidth() or 450) - 2) * pct))
    T.Color(row.bar, dealt and "dealt" or "red", 0.16)
    row.tipLines = { format("%s%s:|r %s  (%.0f%%)", H.faint, dealt and "You dealt" or "Taken", E.FormatNumber(a.total), pct * 100) }
    if a.hits then row.tipLines[2] = format("%sHits:|r %d   %sCrits:|r %d", H.faint, a.hits, H.faint, a.crits or 0) end
    if a.casts then row.tipLines[#row.tipLines + 1] = format("%sCasts:|r %d", H.faint, a.casts) end
    if dealt and not a.casts then row.tipLines[#row.tipLines + 1] = H.faint .. "Auto attacks, pets and procs have no casts.|r" end
    if not dealt then row.tipLines[#row.tipLines + 1] = H.faint .. "Hits and crits come from the death recap only.|r" end
    if recapEnc and recapEnc.damageStatus == "partial" then
        row.tipLines[#row.tipLines + 1] = H.faint .. "Some of this fight's damage is missing.|r"
    end
end

-- Timeline ----------------------------------------------------------------------
local TIME_COLS = {
    { label = "Spell", x = 16,  width = 224 },
    { label = "Type",  x = 246, width = 72 },
    { label = "Time and who", x = 320, justify = "RIGHT" },
}

local function TimeRow(list)
    local row = CreateFrame("Frame", nil, list)
    row.inset = 42
    row.icon = T.Icon(row, 20)
    row.icon:SetPoint("LEFT", 14, 0)
    row.name = T.Text(row, "sub", "text")
    row.name:SetPoint("LEFT", 42, 0)
    row.name:SetWidth(198)
    row.type = T.Cell(row, TIME_COLS[2])
    row.when = T.Cell(row, TIME_COLS[3])
    T.Hover(row)
    row:EnableMouse(true)
    T.TipBy(row, function(self)          -- long lines are cut, the tooltip has them whole
        local a = self.item
        local plain = a.kind == "ERROR" or a.kind == "IMMUNE" or a.kind == "MISS" or a.kind == "KILL"
        if not a.id and (plain or not a.spell) then PlainTip(self, self.tip)
        else B.ShowSpellTip(self, a.id, a.spell, self.tipLines, nil, a.school) end
    end)
    return row
end

local function FillTime(row, a)
    local kind = H[KIND_COLOR[a.kind] or "dim"] .. (KIND_LABEL[a.kind] or a.kind) .. "|r"
    row.icon:SetTexture((a.id and E.Tracker.SpellIcon(a.id)) or KIND_ICONS[a.kind] or 134400)
    local cut = a.kind == "INTERRUPTED"          -- your own cast, stopped by an enemy
    local function person(key, full) return key == "player" and "you" or PlayerName(key, full) end
    local function doer(full)
        if a.dir == "out" then return H.win .. "You|r" end
        if a.kind == "KILL" then return H.faint .. "Someone else|r" end
        if a.by then return PlayerName(a.by, full) end
        return (cut or a.kind == "DEATH") and H.faint .. "unknown|r" or H.red .. "Enemy|r"
    end
    -- whom it was for, where that says something
    local onMe = a.on == "player" and a.dir == "out"
    local aimed = a.on and not onMe and not cut
        and not (a.dir == "in" and a.on == "player" and (a.kind == "DEBUFF" or a.kind == "DEATH"))
    local function words(full)
        local text = a.spell or "?"
        if cut then text = H.faint .. "Your|r " .. (a.spell or "cast") end
        if aimed then text = text .. H.faint .. (a.kind == "KILL" and not a.id and ":|r " or " on|r ") .. person(a.on, full) end
        if a.other then text = text .. H.faint .. " on a mob or friend|r" end
        if a.note then text = text .. "  " .. H.faint .. "(" .. a.note .. ")|r" end
        return text
    end
    row.name:SetText(words())
    row.tip = format("+%.1fs  %s\n%s", a.t or 0, doer(true), words(true))
    row.tipLines = { format("%s+%.1fs|r  %s  %s", H.faint, a.t or 0, cut and "You" or doer(true), kind) }
    local function add(head, text) row.tipLines[#row.tipLines + 1] = H.faint .. head .. "|r " .. text end
    if cut then add("By:", doer(true)) end
    if a.on and not cut then add("On:", onMe and "yourself" or person(a.on, true)) end
    if a.other then add("On:", "a mob or a friend") end
    if type(a.ends) == "number" and a.t then add("Ended:", format("+%.1fs, after %.1f s", a.ends, a.ends - a.t)) end
    if a.note then row.tipLines[#row.tipLines + 1] = a.note end
    -- CC / debuffs: say what kind of control it is (Stun, Fear, Root...)
    local control
    if E.SpellInfo and (a.kind == "CC" or a.kind == "SLOW" or a.kind == "DEBUFF" or a.kind == "BUFF" or a.kind == "INTERRUPT") then
        local _, ctrl = E.SpellInfo.Get(a.id, a.spell)
        control = E.SpellInfo.ControlLabel(ctrl)
    end
    row.type:SetText(control or kind)
    row.when:SetText(format("%s+%.1fs|r  %s", H.faint, a.t or 0, doer()))
end

-- Fights with this player ----------------------------------------------------------
local function FightRow(list)
    local row = CreateFrame("Button", nil, list)
    T.Chosen(row)
    T.Hover(row)
    row.top = T.Text(row, "strong")
    row.top:SetPoint("TOPLEFT", 15, -8); row.top:SetPoint("RIGHT", -8, 0)
    row.under = T.Text(row, "cap", "faint")
    row.under:SetPoint("TOPLEFT", 15, -26); row.under:SetPoint("RIGHT", -8, 0)
    row:SetScript("OnClick", function(self)
        recapEncID = self.item.id
        B.RefreshRecap()
    end)
    return row
end

local function FillFight(row, enc)
    local result = E.ResultFor(enc, recapKey)          -- how it went against this one player
    row.top:SetText((OUTCOME_TEXT[result] or result or "?") .. (Avenged(enc, recapKey) and ("  " .. H.trade .. "Revenge|r") or ""))
    row.under:SetText(E.FormatStamp(enc.t) .. ", " .. E.FormatDuration(enc.duration))
    row:SetChosen(enc.id == recapEncID)
end

-- Analysis: what could go better --------------------------------------------------
local TONE = { bad = "red", warn = "trade", tip = "dealt", good = "win" }
local TONE_ICON = { bad = 132311, warn = 132307, tip = 134400, good = 136814 }

local function AdviceRow(list)
    local row = CreateFrame("Frame", nil, list)
    row.inset = 54
    row.icon = T.Icon(row, 28)
    row.icon:SetPoint("TOPLEFT", 14, -10)
    row.label = T.Text(row, "cap", "faint", "RIGHT")
    row.label:SetPoint("TOPRIGHT", -15, -10)
    row.title = T.Text(row, "strong")
    row.title:SetPoint("TOPLEFT", 54, -9)
    row.title:SetPoint("RIGHT", row.label, "LEFT", -8, 0)
    row.text = T.Wrap(T.Text(row, "sub", "dim"), 380, 2)
    row.text:SetPoint("TOPLEFT", 54, -27)
    T.Hover(row)
    row:EnableMouse(true)
    T.TipBy(row, function(self)
        local f = self.item
        local title = H[TONE[f.sev] or "text"] .. f.title .. "|r"
        if f.id or f.spell then B.ShowSpellTip(self, f.id, f.spell, { title, f.text })
        else PlainTip(self, title, f.text) end
    end)
    return row
end

local function FillAdvice(row, f)
    local id = f.id or (f.spell and ResolveSpellID(nil, f.spell))
    row.icon:SetTexture((id and E.Tracker.SpellIcon(id)) or TONE_ICON[f.sev] or 134400)
    row.title:SetText(H[TONE[f.sev] or "text"] .. f.title .. "|r")
    row.label:SetText(E.Analysis.SEV_LABEL[f.sev] or "")
    row.text:SetText(f.text or "")
end

-- The page ---------------------------------------------------------------------------
local LIST_W, HEAD_H, SUM_H, GAP = 164, 62, 126, 12

function B.BuildRecapPanel(parent)
    if recap then return recap end
    recap = CreateFrame("Frame", "EasyPvP_RecapPanel", parent)

    -- the player
    local head = T.Card(recap)
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
    head:SetHeight(HEAD_H)
    recap.name = T.Text(head, "head")
    recap.name:SetPoint("TOPLEFT", 16, -12)
    recap.sub = T.Text(head, "sub", "dim")
    recap.sub:SetPoint("TOPLEFT", 16, -35)
    recap.revBtn = T.Button(head, "Mark revenge", 122, 28, function()
        if not recapKey then return end
        if E.GetRevenge(recapKey) then AskRemoval(recapKey) else E.SetRevenge(recapKey, true) end
    end, "plain", nil, "EasyPvP_RecapRevenge")
    recap.revBtn:SetPoint("RIGHT", -16, 0)
    recap.record = T.Text(head, "strong", "dim", "RIGHT")
    recap.record:SetPoint("TOPRIGHT", -152, -13)
    recap.revenge = T.Text(head, "sub", "faint", "RIGHT")
    recap.revenge:SetPoint("TOPRIGHT", -152, -35)
    recap.sub:SetPoint("RIGHT", recap.revenge, "LEFT", -10, 0)
    recap.name:SetPoint("RIGHT", recap.record, "LEFT", -10, 0)

    -- fights with this player
    local box = T.Table(recap, { { label = "Fights", x = 16 } }, 46, FightRow, FillFight)
    box:SetPoint("TOPLEFT", 0, -HEAD_H - GAP)
    box:SetPoint("BOTTOMLEFT")
    box:SetWidth(LIST_W)
    recap.encList = box.list

    -- the chosen fight
    local d = CreateFrame("Frame", nil, recap)
    d:SetPoint("TOPLEFT", LIST_W + GAP, -HEAD_H - GAP)
    d:SetPoint("BOTTOMRIGHT")
    local sum = T.Card(d)
    sum:SetPoint("TOPLEFT"); sum:SetPoint("TOPRIGHT")
    sum:SetHeight(SUM_H)
    recap.outcome = T.Text(sum, "head")
    recap.outcome:SetPoint("TOPLEFT", 16, -11)
    recap.when = T.Text(sum, "cap", "faint", "RIGHT")
    recap.when:SetPoint("TOPRIGHT", -16, -13)
    recap.outcome:SetPoint("RIGHT", recap.when, "LEFT", -10, 0)
    recap.where = T.Text(sum, "cap", "faint")
    recap.where:SetPoint("TOPLEFT", 16, -32)
    recap.where:SetPoint("RIGHT", -16, 0)
    local line = T.Line(sum, 0.18)
    line:SetPoint("TOPLEFT", 16, -52); line:SetPoint("TOPRIGHT", -16, -52)
    recap.kbIcon = T.Icon(sum, 18)
    recap.kbIcon:SetPoint("TOPLEFT", 16, -59)
    recap.kb = T.Text(sum, "sub", "dim")
    recap.kb:SetPoint("RIGHT", -16, 0)
    -- hover the killing blow line: the spell's own tooltip
    recap.kbHit = CreateFrame("Frame", nil, sum)
    recap.kbHit:SetPoint("TOPLEFT", 12, -56)
    recap.kbHit:SetPoint("RIGHT", -12, 0)
    recap.kbHit:SetHeight(23)
    recap.kbHit:EnableMouse(true)
    recap.kbHit:SetScript("OnEnter", function(self)
        local kb = self.kb
        if not kb then return end
        local lines = {}
        if kb.source then lines[#lines + 1] = H.faint .. "By:|r " .. kb.source end
        if kb.amount then lines[#lines + 1] = H.faint .. "Hit for:|r " .. E.FormatNumber(kb.amount) .. (kb.crit and " (crit)" or "") end
        if kb.overkill and kb.overkill > 0 then lines[#lines + 1] = H.red .. "Overkill:|r " .. E.FormatNumber(kb.overkill) end
        B.ShowSpellTip(self, kb.spellID, kb.spell, lines, nil, kb.school)
    end)
    recap.kbHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    recap.others = T.Text(sum, "sub", "dim")
    recap.others:SetPoint("TOPLEFT", 16, -81)
    recap.others:SetPoint("RIGHT", -16, 0)
    recap.totals = T.Text(sum, "sub", "dim")
    recap.totals:SetPoint("TOPLEFT", 16, -100)

    recap.view = T.Choice(d, { { "taken", "Taken" }, { "dealt", "Dealt" }, { "events", "Timeline" }, { "analysis", "Analysis" } }, 112,
        function() return recapTab end, function(v) recapTab = v; B.RefreshRecap() end)
    recap.view:SetPoint("TOPLEFT", 0, -SUM_H - 10)

    local function place(f)
        f:SetPoint("TOPLEFT", 0, -SUM_H - 10 - 28 - 10)
        f:SetPoint("BOTTOMRIGHT")
        return f
    end
    recap.taken = place(T.Table(d, DAMAGE_COLS, 28, function(l) return DamageRow(l, DAMAGE_COLS) end, FillDamage))
    recap.dealt = place(T.Table(d, DEALT_COLS, 28, function(l) return DamageRow(l, DEALT_COLS) end, FillDamage))
    recap.time = place(T.Table(d, TIME_COLS, 28, TimeRow, FillTime))
    recap.timeNote = T.Text(d, "cap", "faint")          -- what is missing from the timeline, and why
    recap.timeNote:SetPoint("BOTTOMLEFT", 2, 0)
    recap.timeNote:SetWidth(440)
    recap.advice = place(T.List(d, 66, AdviceRow, FillAdvice))
    recap.adviceEmpty = T.Empty(recap.advice)

    recap:SetScript("OnShow", function() B.RefreshRecap() end)
    return recap
end

local function EnemyLine(enc, keys, prefix)
    if not keys or #keys == 0 then return nil end
    local parts = {}
    local few = #(enc.enemies or {}) + #(enc.assists or {}) <= 2         -- more of them only fit by first name
    for _, k in ipairs(keys) do
        local name, class, first = Who(k, enc)
        parts[#parts + 1] = NameText(few and name or first, class)
    end
    return prefix .. table.concat(parts, ", ")
end

-- Why a timeline is short, or nil
local function TimeNote(enc)
    if enc.trimmed then return "An old fight: its timeline only keeps kills and deaths." end
    local what = enc.hiddenCasts and enc.hiddenAuras and "casts and buffs" or enc.hiddenCasts and "casts" or enc.hiddenAuras and "buffs"
    return what and "The game kept enemy " .. what .. " hidden in this fight." or nil
end

function B.RefreshRecap()
    if not recap or not recap:IsVisible() then return end
    local enc = recapEncID and E.GetEncounter(recapEncID)
    -- a player whose data was removed (test data cleared): back to the newest fight
    if recapKey and not enc and not E.GetPlayer(recapKey) and not E.GetRevenge(recapKey)
            and #E.EncountersForPlayer(recapKey, encList) == 0 then recapKey, recapEncID = nil, nil end
    if not recapKey then
        enc = enc or E.char.encounters[#E.char.encounters]
        recapKey = enc and enc.primary
        recapEncID = enc and enc.id
    end
    local p = E.GetPlayer(recapKey)
    local r = E.GetRevenge(recapKey)
    local snap = enc and enc.snapshot and enc.snapshot[recapKey]
    local class = (p and p.class) or (snap and snap.class) or (r and r.class)
    local name = recapKey and Who(recapKey, enc) or "No fights yet"
    local level = (p and p.level) or (snap and snap.level)
    recap.name:SetText("|c" .. E.ClassHex(class) .. name .. "|r")
    local guild = (p and p.guild) or (snap and snap.guild)
    local realm = p and p.realm and p.realm ~= "" and p.realm ~= E.myRealm and ("  " .. H.faint .. p.realm .. "|r") or ""
    if recapKey then
        recap.sub:SetText(format("Level %s %s%s%s", LevelText(level), E.LocalizedClass(class), guild and ("  " .. H.win .. "<" .. guild .. ">|r") or "", realm))
    else
        recap.sub:SetText(H.faint .. "Fights you have will show up here.|r")
    end
    if p then
        recap.record:SetText(format(H.win .. "%d W|r   " .. H.red .. "%d L|r   " .. H.dim .. "%d E|r", p.wins or 0, p.losses or 0, p.escapes or 0))
    else
        recap.record:SetText("")
    end
    recap.revenge:SetText(r and (RevengeText(r) .. format("  " .. H.faint .. "killed you %d, avenged %d|r", r.deaths or 0, r.avenged or 0)) or recapKey and H.faint .. "Not a revenge target|r" or "")
    recap.revBtn:SetLabel(r and "Clear revenge" or "Mark revenge")
    recap.revBtn:SetShown(recapKey ~= nil)

    -- fights with this player
    if recapKey then E.EncountersForPlayer(recapKey, encList) else wipe(encList) end
    if enc and #encList == 0 then encList[1] = enc end
    if not enc then enc = encList[1]; recapEncID = enc and enc.id end
    recapEnc = enc
    if recapKey ~= seenKey then           -- another player: from the top, or as far down as the picked fight
        local at = 1
        for i, x in ipairs(encList) do if x == enc then at = i end end
        recap.encList.offset = at > 6 and at - 1 or 0
    end
    recap.encList:SetItems(encList)
    local top = recapKey ~= seenKey or recapEncID ~= seenEnc or recapTab ~= seenTab
    seenKey, seenEnc, seenTab = recapKey, recapEncID, recapTab

    -- one of the three lists, for the view that is chosen
    recap.view:Refresh()
    recap.advice:SetShown(recapTab == "analysis")
    recap.time:SetShown(recapTab == "events")
    recap.taken:SetShown(recapTab == "taken")
    recap.dealt:SetShown(recapTab == "dealt")
    if not enc then
        recap.outcome:SetText(H.faint .. "No fights recorded.|r")
        recap.when:SetText(""); recap.where:SetText(""); recap.kb:SetText(""); recap.others:SetText(""); recap.totals:SetText("")
        recap.kbIcon:Hide()
        recap.kbHit.kb = nil
        recap.taken.list:SetItems({}); recap.dealt.list:SetItems({}); recap.time.list:SetItems({}); recap.advice:SetItems({})
        recap.taken.empty:Say(); recap.dealt.empty:Say(); recap.time.empty:Say(); recap.adviceEmpty:Say(); recap.timeNote:SetText("")
        return
    end

    local result = E.ResultFor(enc, recapKey)            -- against the player on this page, not the whole fight
    recap.outcome:SetText((OUTCOME_TEXT[result] or result or "?") .. "  " .. H.dim .. E.FormatDuration(enc.duration) .. "|r"
        .. (Avenged(enc, recapKey) and "  " .. H.trade .. "Revenge taken!|r" or "") .. (enc.test and "  " .. H.faint .. "(test)|r" or ""))
    recap.when:SetText(H.faint .. date("%Y-%m-%d %H:%M", enc.t) .. "|r")
    local coords = (enc.x and enc.y) and format(" (%.1f, %.1f)", enc.x * 100, enc.y * 100) or ""
    recap.where:SetText(H.faint .. (enc.zone or "Unknown zone") .. coords .. "|r"
        .. (enc.damageStatus == "partial" and H.dim .. "   Some damage is missing|r" or ""))

    local kb = enc.killingBlow
    recap.kbHit.kb = kb
    recap.kb:SetPoint("TOPLEFT", kb and 42 or 16, -61)
    if kb then
        recap.kbIcon:SetTexture(kb.icon or E.Tracker.SpellIcon(kb.spellID) or 135274)
        recap.kbIcon:Show()
        local who = kb.source or "?"
        local amt = kb.amount and (" for " .. H.text .. E.FormatNumber(kb.amount) .. "|r" .. (kb.crit and " (crit)" or "")) or ""
        local over = kb.overkill and kb.overkill > 0 and format(" " .. H.red .. "(%s overkill)|r", E.FormatNumber(kb.overkill)) or ""
        local label = (enc.outcome == "LOSS" or enc.outcome == "TRADE" or enc.outcome == "DIED") and "Killing blow: " or "Final blow: "
        recap.kb:SetText(label .. H.text .. (kb.spell or "?") .. "|r by " .. who .. amt .. over)
    else
        recap.kbIcon:Hide()
        recap.kb:SetText(H.faint .. ((result == "WIN" or result == "TRADE") and "The enemy went down during the fight."
            or result == "OTHER" and "The enemy was killed by someone else."
            or result == "ESCAPE" and (enc.outcome == "ESCAPE" and "Nobody died." or "This player got away.")
            or "The killing blow was not recorded.") .. "|r")
    end
    local lines = {}
    local l1 = EnemyLine(enc, enc.enemies, H.faint .. "Enemies:|r ")
    if l1 then lines[#lines + 1] = l1 end
    local l2 = EnemyLine(enc, enc.assists, H.faint .. "Assists:|r ")
    if l2 then lines[#lines + 1] = l2 end
    recap.others:SetText(table.concat(lines, "     "))
    local damage
    if enc.damageStatus == "hidden" then damage = H.dim .. "Damage not available|r"
    else
        local plus = enc.damageStatus == "partial" and "+" or ""
        damage = format(H.dealt .. "Dealt %s%s|r   " .. H.red .. "Taken %s%s|r", E.FormatNumber(enc.dealtTotal or 0), plus,
            E.FormatNumber(enc.takenTotal or 0), plus)
    end
    recap.totals:SetText(damage .. ((enc.hitsTaken and enc.hitsTaken > 0)
        and format("   " .. H.faint .. "hits on you %d (%d crit), mobs included|r", enc.hitsTaken, enc.critsTaken or 0) or ""))

    local note = recapTab == "events" and TimeNote(enc) or nil
    recap.timeNote:SetText(note or "")
    recap.time:SetPoint("BOTTOMRIGHT", 0, note and 20 or 0)
    if recapTab == "analysis" then
        local list = E.Analysis.Analyze(enc)
        recap.advice:SetItems(list, top)
        if #list == 0 then recap.adviceEmpty:Say("Nothing to improve", "This fight has no findings.") else recap.adviceEmpty:Say() end
        return
    end
    local box = recapTab == "events" and recap.time or recap[recapTab]
    local data = recapTab == "events" and enc.events or enc[recapTab] or {}
    if recapTab == "taken" then          -- without a death recap no spell has a count: no columns of dashes
        recap.counted = false
        for _, a in ipairs(data) do if a.hits then recap.counted = true end end
        box.heads[2]:SetShown(recap.counted); box.heads[3]:SetShown(recap.counted)
    end
    box.list:SetItems(data, top)
    if #data > 0 then box.empty:Say()
    elseif recapTab ~= "events" and enc.damageStatus == "hidden" then
        box.empty:Say("Not available", "The game never let addons read this fight's damage.")
    else box.empty:Say("Nothing recorded", "This fight has no data for this view.") end
end

-------------------------------------------------------------------------------
--  Recap hub: the pages of the grown meter window. Picking a fight or a player
--  opens it on the Fight recap page.
-------------------------------------------------------------------------------
local hub
local hubTab = "recap"

-- A table whose rows open a recap when clicked
local function TablePanel(parent, cols, fill, onClick)
    return T.Table(parent, cols, 34, function(list)
        local row = CreateFrame("Button", nil, list)
        row.cells = {}
        for i, col in ipairs(cols) do row.cells[i] = T.Cell(row, col, i == 2 and "strong" or "sub", i == 2 and "text" or "dim") end
        T.Hover(row)
        row:SetScript("OnClick", function(self) if self.item then onClick(self.item) end end)
        return row
    end, fill)
end

local FIGHT_COLS = {
    { label = "Result", x = 16, width = 96 }, { label = "Enemy", x = 118, width = 138 },
    { label = "Level", x = 256, width = 36, justify = "RIGHT" }, { label = "Time", x = 300, width = 40, justify = "RIGHT" },
    { label = "Zone", x = 360, width = 116 }, { label = "When", x = 484 },
}
local TOP_COLS = {
    { label = "#", x = 16, width = 22 }, { label = "Player", x = 46, width = 154 },
    { label = "Level", x = 204, width = 40, justify = "RIGHT" }, { label = "Killed you", x = 262, width = 62, justify = "RIGHT" },
    { label = "You killed", x = 340, width = 62, justify = "RIGHT" }, { label = "Last kill", x = 432 },
}

local function FightsUpdate(row, enc)
    local snap = enc.snapshot and enc.snapshot[enc.primary] or {}
    local c = row.cells
    c[1]:SetText((OUTCOME_TEXT[enc.outcome] or enc.outcome) .. (enc.revenge and ("  " .. H.trade .. "R|r") or ""))
    local more = enc.enemies and #enc.enemies > 1 and ("  " .. H.faint .. "+" .. (#enc.enemies - 1) .. "|r") or ""
    local name, class, first = "?", nil, nil
    if enc.primary then name, class, first = Who(enc.primary, enc) end
    c[2]:SetText(NameText(more ~= "" and first or name, class) .. more)
    local known = E.GetPlayer(enc.primary)
    c[3]:SetText(LevelText(snap.level or (known and known.level)))
    c[4]:SetText(E.FormatDuration(enc.duration))
    c[5]:SetText(enc.zone or "-")
    c[6]:SetText(E.FormatStamp(enc.t))
end

local function TopUpdate(row, it, idx)
    local c = row.cells
    c[1]:SetText(H.faint .. idx .. "|r")
    c[2]:SetText(NameText(it.name, it.class))
    c[3]:SetText(LevelText(it.level))
    c[4]:SetText(H.red .. it.losses .. "|r")
    c[5]:SetText(H.win .. it.wins .. "|r")
    local last = (hubTab == "killers") and it.lastKilledMe or it.lastKilledByMe
    local rev = RevengeText(it.revenge)
    c[6]:SetText((last and E.FormatStamp(last) or (H.faint .. "-|r")) .. (rev ~= "" and ("  " .. rev) or ""))
end

-- Info page: what every mark and colour means, filled from the live settings
local ICON_REVENGE = "Interface\\Icons\\Ability_Warrior_Revenge"

local function InfoEntries()
    local P = E.P
    local NPs = P.nameplates
    local me = E.MyClass()
    local hard, easy = {}, {}
    local row = E.Matchups()
    for _, class in ipairs(E.CLASS_ORDER) do
        local t = row[class] or 0
        local name = "|c" .. E.ClassHex(class) .. E.LocalizedClass(class) .. "|r"
        if t >= (NPs.minTier or 2) then hard[#hard + 1] = name .. " (" .. (E.TIER_NAMES[t] or t) .. ")" end
        if t == -1 then easy[#easy + 1] = name end
    end
    local above = {}                    -- hard by level, whatever the class
    if (P.levelDelta or 0) > 0 then above[#above + 1] = "players " .. P.levelDelta .. "+ levels above you" end
    if P.flagSkull then above[#above + 1] = H.high .. "??|r (skull-level) players" end
    local levels = #above > 0 and ", plus " .. table.concat(above, " and ") or ""
    local lvlDown = (P.easyLevelDelta or 0) > 0 and ("players " .. P.easyLevelDelta .. "+ levels below you") or ""
    local _, killTex, killName = E.MarkerFor("kill")
    local _, hardTex, hardName = E.MarkerFor("hard")
    local _, easyTex, easyName = E.MarkerFor("easy")
    local det = E.DetectedClass()
    local function off(on) return (NPs.enabled and on) and "" or "  " .. H.faint .. "(switched off)|r" end
    local R = E.P.revenge
    local alert = R.alertChat and R.alertSound and "a chat message and a sound" or R.alertChat and "a chat message" or R.alertSound and "a sound"
    local paid = R.onKill == "clear" and "Once you kill them they leave the list."
        or R.onKill == "keep" and "It stays after you kill them, until you clear it."
        or "Steady " .. H.trade .. "orange|r: avenged, you got them back."
    local function CN(c) return "|c" .. E.ClassHex(c) .. E.LocalizedClass(c) .. "|r" end
    local playing = (me ~= det)
        and ("You are playing " .. CN(det) .. ", but ratings follow " .. CN(me) .. " (set on the Marks page).")
        or ("Detected from your character. Ratings below follow " .. CN(me) .. "; change it on the Marks page.")
    return {
        { title = H.text .. "You are playing:|r  " .. CN(det), text = playing },
        { icon = killTex, title = H.text .. killName .. "|r, recent kill" .. off(NPs.showCross),
          text = "This player killed you (" .. H.red .. "killed you|r) or you killed them (" .. H.win .. "you killed|r) in the last "
              .. (NPs.crossMinutes or 15) .. " minutes. Shows on corpses too." },
        { icon = hardTex, pips = true, title = H.text .. hardName .. "|r, hard matchup" .. off(NPs.showHard),
          text = "Dangerous for a " .. E.LocalizedClass(me) .. ". Pips under it: " .. H.low .. "Low|r, " .. H.medium .. "Medium|r, " .. H.high .. "High|r. "
              .. "Shown for: " .. (#hard > 0 and table.concat(hard, ", ") or "no class at the moment") .. levels .. "." },
        { icon = easyTex, title = H.text .. easyName .. "|r, easy matchup" .. off(NPs.showEasy),
          text = "A fight you should win. Shown for " .. (lvlDown ~= "" and lvlDown or "nobody by level")
              .. (#easy > 0 and (" and for " .. table.concat(easy, ", ")) or "") .. ", strangers included." },
        { icon = ICON_REVENGE, ring = true, title = H.red .. "Revenge badge|r, your nemesis" .. off(NPs.showRevenge),
          text = "Pulsing red: killed you and not avenged yet"
              .. (alert and " (you get " .. alert .. " when they show up). " or ". ") .. paid },
        { title = H.text .. "Where the marks sit|r",
          text = "Where EllesmereUI shows raid markers on nameplates (top right by default), or right of the plate without it. "
              .. "If your group puts a real raid marker on the player, EasyPvP's marks step aside." },
        { title = H.text .. "Fights|r",
          text = H.win .. "Killed|r you won, " .. H.red .. "Killed by|r they killed you, " .. H.red .. "You died|r the killer is not known, " .. H.trade .. "Traded|r you both died, "
              .. H.dim .. "Killed by others|r not your win, " .. H.dim .. "Escaped|r nobody died. " .. H.trade .. "R|r marks a revenge fight. "
              .. "A kill counts as yours on your killing blow or an honorable kill." },
        { title = H.text .. "Recap|r",
          text = "Damage is between players only; the count of hits on you includes mobs. "
              .. "The timeline lists your casts, and enemy casts and buffs when the game shows them. "
              .. "Analysis lists what to improve: casts into immunity, heals you could interrupt, lockouts, unused defensives and more." },
    }
end

local function BuildInfoPanel(parent)
    local page = CreateFrame("Frame", nil, parent)       -- holds the scroll bar too
    local sf = T.Scroll(page)
    sf:SetAllPoints()
    local card = T.Card(sf.body)
    card:SetPoint("TOPLEFT")
    local rows = {}
    for i = 1, 8 do
        local r = CreateFrame("Frame", nil, card)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(24, 24)
        r.icon:SetPoint("TOPLEFT", 18, -14)
        r.ring = T.Fill(r, "BORDER", "red", 1)
        r.ring:SetPoint("TOPLEFT", r.icon, "TOPLEFT", -2, 2)
        r.ring:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 2, -2)
        r.pips = {}
        for p = 1, 3 do
            local t = T.Fill(r, "OVERLAY", T.COLORS.tier[p], 1)
            t:SetSize(5, 3)
            t:SetPoint("TOP", r.icon, "BOTTOM", (p - 2) * 6, -2)
            r.pips[p] = t
        end
        r.title = T.Text(r, "strong")
        r.text = T.Text(r, "sub", "dim")
        if i > 1 then
            r.line = T.Line(r, 0.16)
            r.line:SetPoint("TOPLEFT", 16, 0); r.line:SetPoint("TOPRIGHT", -14, 0)
        end
        rows[i] = r
    end
    function page.Top() sf:To(0) end
    function page.Refresh()
        local wide, y = sf:GetWidth(), 0
        local list = InfoEntries()
        for i, r in ipairs(rows) do
            local it = list[i]
            r:SetShown(it ~= nil)
            if it then
                local x = it.icon and 58 or 16
                r.icon:SetShown(it.icon ~= nil)
                if it.icon then
                    r.icon:SetTexture(it.icon)
                    r.icon:SetTexCoord(it.ring and 0.08 or 0, it.ring and 0.92 or 1, it.ring and 0.08 or 0, it.ring and 0.92 or 1)
                end
                r.ring:SetShown(it.ring == true)
                for _, p in ipairs(r.pips) do p:SetShown(it.pips == true) end
                r.title:SetPoint("TOPLEFT", x, -11)
                r.title:SetText(it.title)
                r.text:SetPoint("TOPLEFT", x, -30)
                T.Wrap(r.text, wide - x - 16, 6)
                r.text:SetText(it.text)
                local h = math.max(it.icon and 54 or 0, 30 + r.text:GetStringHeight() + 12)
                r:SetPoint("TOPLEFT", 0, -y)
                r:SetSize(wide, h)
                y = y + h
            end
        end
        card:SetSize(wide, y)
        sf:SetTall(y)
    end
    return page
end

-- Marks page: which raid marker each mark uses, and the mark switches
local MARK_ROWS = {
    { kind = "kill", label = "Recent kill (killed you / you killed)", show = function(P) return P.nameplates.showCross end,
      set = function(P, v) P.nameplates.showCross = v end },
    { kind = "hard", label = "Hard matchup", show = function(P) return P.nameplates.showHard end,
      set = function(P, v) P.nameplates.showHard = v end },
    { kind = "easy", label = "Easy matchup", show = function(P) return P.nameplates.showEasy end,
      set = function(P, v) P.nameplates.showEasy = v end },
}

local function BuildMarkOptions(parent)
    local f = CreateFrame("Frame", nil, parent)
    local as = T.Card(f)
    as:SetPoint("TOPLEFT"); as:SetPoint("TOPRIGHT")
    as:SetHeight(54)
    local label = T.Text(as, "strong")
    label:SetPoint("TOPLEFT", 16, -10)
    label:SetText("Rate matchups as")
    local detected = T.Text(as, "cap", "faint")
    detected:SetPoint("TOPLEFT", 16, -30)
    local pick = T.Pick(as, 28, function()
        local list = { { "AUTO", "Auto" } }
        for _, c in ipairs(E.CLASS_ORDER) do list[#list + 1] = { c, NameText(E.LocalizedClass(c), c) } end
        return list
    end, function() return E.char.classOverride or "AUTO" end, function(v)
        E.char.classOverride = (v ~= "AUTO") and v or nil
        E.Fire("OPTIONS_CHANGED")
    end)
    pick:SetPoint("RIGHT", -16, 0)

    local ROW = 84
    local card = T.Card(f)
    card:SetPoint("TOPLEFT", 0, -66); card:SetPoint("TOPRIGHT", 0, -66)
    card:SetHeight(#MARK_ROWS * ROW)
    local rows = {}
    for i, def in ipairs(MARK_ROWS) do
        local r = CreateFrame("Frame", nil, card)
        r:SetHeight(ROW)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW); r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW)
        if i > 1 then
            local line = T.Line(r, 0.16)
            line:SetPoint("TOPLEFT", 16, 0); line:SetPoint("TOPRIGHT", -14, 0)
        end
        local name = T.Text(r, "strong")
        name:SetPoint("TOPLEFT", 16, -13)
        name:SetText(def.label)
        r.current = T.Text(r, "cap", "faint")
        r.current:SetPoint("LEFT", name, "RIGHT", 8, 0)
        r.switch = T.Switch(r, function() return def.show(E.P) end, function(v) def.set(E.P, v); E.Fire("OPTIONS_CHANGED") end)
        r.switch:SetPoint("RIGHT", -16, 0)
        r.icons = {}
        for m = 1, 8 do
            local b = CreateFrame("Button", nil, r)
            b:SetSize(34, 34)
            b:SetPoint("TOPLEFT", 14 + (m - 1) * 40, -37)
            b.on = T.Round(b, "accent", 0.25, 0)
            b.ring = T.Edge(b, "accent", 1, 1)
            T.OnAccent(function(cr, cg, cb)
                b.on:SetColor({ cr, cg, cb }, 0.25)
                b.ring:SetColor({ cr, cg, cb }, 1)
            end)
            T.Hover(b)
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetSize(24, 24)
            b.icon:SetPoint("CENTER")
            b.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. m)
            b:SetScript("OnClick", function()
                E.P.nameplates.icons = E.P.nameplates.icons or {}
                E.P.nameplates.icons[def.kind] = m
                E.Fire("OPTIONS_CHANGED")
            end)
            T.Tip(b, function(_, t) t:AddLine(E.MARKER_NAMES[m], 1, 1, 1) end)
            r.icons[m] = b
        end
        rows[i] = r
    end
    local preview = T.Button(f, "Preview on target", nil, 28, function()
        if not E.Nameplates.ShowTestBadge() then E.Print("Target a unit with a visible nameplate first.") end
    end)
    preview:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -12)
    local reset = T.Button(f, "Reset to Skull, Cross and Diamond", nil, 28, function()
        E.P.nameplates.icons = { kill = E.MARKER_DEFAULTS.kill, hard = E.MARKER_DEFAULTS.hard, easy = E.MARKER_DEFAULTS.easy }
        E.Fire("OPTIONS_CHANGED")
    end)
    reset:SetPoint("LEFT", preview, "RIGHT", 6, 0)
    local more = T.Button(f, "All options", nil, 28, function() E.Fire("TOGGLE_OPTIONS") end, "quiet", "gear")
    more:SetPoint("LEFT", reset, "RIGHT", 6, 0)
    local note = T.Wrap(T.Text(f, "cap", "faint"), 600, 2)
    note:SetPoint("TOPLEFT", preview, "BOTTOMLEFT", 2, -12)
    note:SetText("These are drawings of the raid markers, visible only to you: addons can't set real raid markers. "
        .. "Picking the same icon for two marks works, but makes them harder to tell apart.")
    function f.Refresh()
        pick:Refresh()
        local det = E.DetectedClass()
        detected:SetText("Auto is the class you are playing: " .. NameText(E.LocalizedClass(det), det))
        for i, r in ipairs(rows) do
            r.switch:Refresh()
            local idx, _, name = E.MarkerFor(MARK_ROWS[i].kind)
            r.current:SetText(name)
            for m, b in ipairs(r.icons) do
                b.on:SetShown(m == idx); b.ring:SetShown(m == idx)
                b.icon:SetDesaturated(m ~= idx)
                b.icon:SetAlpha(m == idx and 1 or 0.55)
            end
        end
    end
    return f
end

local HUB_PAGES = {
    { "recap", "Fight recap", "swords", "What happened in a fight, spell by spell." },
    { "fights", "Last fights", "history", "Click a fight to open its recap." },
    { "killers", "Top killers", "skull", "Who killed you most often." },
    { "killed", "Top killed", "trophy", "Who you killed most often." },
    { "marks", "Marks", "marks", "Pick the raid marker drawn on enemy nameplates for each mark." },
    { "info", "Info", "info", "What every mark and colour means." },
}

function B.BuildHub(parent, onClose)
    if hub then return hub end
    local shown = {}
    hub = T.Book(parent, HUB_PAGES, function(key)
        hubTab = key
        for k, f in pairs(shown) do f:SetShown(k == key or (k == "top" and (key == "killers" or key == "killed"))) end
        if key == "info" and shown.info then shown.info.Top() end
        B.RefreshHub(true)
    end, onClose)
    E.Meter.AddFacts(hub.side)
    local small = T.IconButton(hub.head, "up", 30, function() E.Meter.Collapse() end, "Back to the small meter")
    small:SetPoint("RIGHT", hub.close, "LEFT", -2, 0)
    hub.small = small
    B.UpdateHub()

    shown.recap = B.BuildRecapPanel(hub.page)
    shown.fights = TablePanel(hub.page, FIGHT_COLS, FightsUpdate, function(enc) B.OpenRecap(enc.primary, enc.id) end)
    shown.top = TablePanel(hub.page, TOP_COLS, TopUpdate, function(it) B.OpenRecap(it.key) end)
    shown.info = BuildInfoPanel(hub.page)
    shown.marks = BuildMarkOptions(hub.page)
    for _, f in pairs(shown) do f:SetAllPoints() end
    hub.shown = shown
    hub:SetScript("OnShow", function() B.RefreshHub() end)
    hub:Open("recap")
    return hub
end

-- With the meter switched off there is no small meter to go back to
function B.UpdateHub()
    if hub then hub.small:SetShown(E.P.meter.enabled) end
end

-- top: another page was opened, so its list starts at the first row
function B.RefreshHub(top)
    if not hub or not hub:IsVisible() then return end
    if hubTab == "recap" then B.RefreshRecap() return end
    if hubTab == "info" or hubTab == "marks" then hub.shown[hubTab].Refresh() return end
    local hubItems = {}          -- its own table: both lists keep what they were given
    if hubTab == "fights" then
        for _, enc in ipairs(E.char.encounters) do hubItems[#hubItems + 1] = enc end
        tsort(hubItems, function(a, b) return (a.t or 0) > (b.t or 0) end)   -- newest first
    else
        local field = hubTab == "killers" and "losses" or "wins"
        for key, p in pairs(E.char.players) do
            if (p[field] or 0) > 0 then hubItems[#hubItems + 1] = PlayerItem(key, p) end
        end
        -- most kills first; with the same count, the newest kill first
        local stamp = hubTab == "killers" and "lastKilledMe" or "lastKilledByMe"
        tsort(hubItems, function(a, b)
            local ta, tb = a[stamp] or 0, b[stamp] or 0
            if a[field] ~= b[field] then return a[field] > b[field] end
            if ta ~= tb then return ta > tb end
            return (a.seen or 0) > (b.seen or 0)
        end)
    end
    local panel = hubTab == "fights" and hub.shown.fights or hub.shown.top
    panel.list:SetItems(hubItems, top)
    if #hubItems > 0 then panel.empty:Say()
    elseif hubTab == "fights" then panel.empty:Say("No fights yet", "Fights with other players are kept here.")
    elseif hubTab == "killers" then panel.empty:Say("Nobody has killed you yet", "Players who kill you are listed here.")
    else panel.empty:Say("No kills yet", "Players you kill are listed here.") end
end

-- The recap was closed: the next time it opens on the newest fight again
function B.ForgetChoice() recapKey, recapEncID, seenKey, seenEnc = nil, nil, nil, nil end

-- Opens the recap inside the meter window. Never called by a fight or a
-- death: only by clicks (meter, browser) and /epvp recap. Without a player and
-- a fight it shows the newest fight.
function B.OpenRecap(key, encID)
    recapKey = key
    recapEncID = encID
    if not key and encID then
        local enc = E.GetEncounter(encID)
        recapKey = enc and enc.primary
    end
    E.Meter.ShowRecap()
    hub:Open("recap")
end

-------------------------------------------------------------------------------
--  Manual revenge from chat: /epvp revenge Name
-------------------------------------------------------------------------------
E.On("MANUAL_REVENGE", function(name)
    if name and name:find("%S") then MarkByName(name) return end
    local info = E.Tracker.ReadUnit("target")
    if not info then E.Print("Usage: /epvp revenge <name> (or target an enemy player)") return end
    local p = E.TouchPlayer(info)
    Mark(p and p.key or info.key)
end)

-- A new target is the player's latest choice, so the row clicked before it lets go
E.RegisterEvent("PLAYER_TARGET_CHANGED", function()
    if not browser or not browser:IsShown() then return end
    if selectedKey and E.Tracker.ReadUnit("target") then
        selectedKey, selectedFight = nil, nil
        B.Refresh()
    else PaintButtons() end
end)

E.On("TOGGLE_BROWSER", B.Toggle)
E.On("OPEN_RECAP", B.OpenRecap)
E.On("REVENGE_CHANGED", function() B.Refresh(); B.RefreshHub() end)
E.On("ENCOUNTER_FINISHED", function() B.Refresh(); B.RefreshHub() end)
E.On("OPTIONS_CHANGED", function()
    B.UpdateHub()
    if hubTab == "marks" or hubTab == "info" then B.RefreshHub() end
end)
E.On("LOOKS_CHANGED", function()
    DimOutcomes()
    B.Refresh(); B.RefreshHub()
end)
E.On("ENCOUNTER_ADDED", function() B.Refresh() end)
E.On("DATA_CHANGED", function() B.Refresh(); B.RefreshHub() end)
