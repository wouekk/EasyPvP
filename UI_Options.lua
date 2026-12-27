-------------------------------------------------------------------------------
--  EasyPvP / UI_Options.lua
--  /epvp options: nameplate marks, class matchups, revenge, what is tracked,
--  the meter and the look. One subject per page, changes are saved right away.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E
local T = E.Theme

local O = {}
E.Options = O

local ipairs, format, max = ipairs, string.format, math.max
local W, HIGH = 760, 580
local INNER = W - T.SIDE - T.PAD * 2
local frame, book
local widgets = {}              -- everything with a :Refresh()
local pages = {}

local function Changed() E.Fire("OPTIONS_CHANGED") end

-------------------------------------------------------------------------------
--  Pages of setting rows. at: a table in the profile, key: the field in it.
-------------------------------------------------------------------------------
local function Page(parent)
    local page = CreateFrame("Frame", nil, parent)       -- holds the scroll bar too
    page:SetAllPoints()
    local sf = T.Scroll(page)
    sf:SetAllPoints()
    local p = { page = page, scroll = sf }
    local y, card, cy = 0, nil, 0

    function p:Finish()
        if not card then return end
        card.last:Hide()
        card:SetHeight(cy + 2)
        y = y + cy + 2 + 22
        card = nil
        self.tall = y - 22
    end

    function p:Group(title)
        self:Finish()
        local h = T.Text(sf.body, "head")
        h:SetPoint("TOPLEFT", 2, -y)
        h:SetText(title)
        y = y + 26
        card = T.Card(sf.body)
        card:SetPoint("TOPLEFT", 0, -y)
        card:SetWidth(INNER)
        cy = 1
        return h
    end

    function p:Row(label, help)
        local r = CreateFrame("Frame", nil, card)
        local h = help and 54 or 44
        r:SetPoint("TOPLEFT", 1, -cy)
        r:SetSize(INNER - 2, h)
        r.label = T.Text(r, "strong")
        r.label:SetText(label)
        if help then r.label:SetPoint("TOPLEFT", 16, -10) else r.label:SetPoint("LEFT", 16, 0) end
        if help then
            r.help = T.Text(r, "cap", "faint")
            r.help:SetPoint("TOPLEFT", 16, -30)
            r.help:SetText(help)
        end
        card.last = T.Line(r, 0.16)
        card.last:SetPoint("BOTTOMLEFT", 16, 0); card.last:SetPoint("BOTTOMRIGHT", -14, 0)
        cy = cy + h
        return r
    end

    -- puts a control at the right of a new row; the help line ends before it
    local function put(label, help, make)
        local r = p:Row(label, help)
        local c = make(r)
        c:SetPoint("RIGHT", -16, 0)
        local gap = c.value and -74 or -14           -- a slider has its number at its left
        -- a width, not a second side: see T.Rewrite
        local room = INNER - 2 - 16 - 16 - c:GetWidth() + gap
        r.label:SetWidth(room)
        if r.help then r.help:SetWidth(room) end
        if c.Refresh then widgets[#widgets + 1] = c end
        return c
    end

    function p:Switch(label, help, at, key, after)
        return put(label, help, function(r)
            return T.Switch(r, function() return at[key] end, function(v) at[key] = v; (after or Changed)() end)
        end)
    end

    function p:Slider(label, help, lo, hi, step, at, key, fmt, after)
        return put(label, help, function(r)
            return T.Slider(r, 176, lo, hi, step, function() return at[key] end, function(v)
                if at[key] ~= v then at[key] = v; (after or Changed)() end
            end, fmt or function(v) return format("%d", v) end)
        end)
    end

    function p:Choice(label, help, values, cell, get, set)
        return put(label, help, function(r) return T.Choice(r, values, cell, get, set) end)
    end

    function p:Pick(label, help, values, get, set)
        return put(label, help, function(r) return T.Pick(r, 28, function() return values end, get, set) end)
    end

    -- A setting that does nothing while another one is off: its row is dimmed then
    function p:Needs(c, on)
        local r = c:GetParent()
        widgets[#widgets + 1] = { Refresh = function()
            local v = on() and true or false
            r:SetAlpha(v and 1 or 0.4)
            for _, b in ipairs(c.cells or { c }) do b:SetEnabled(v) end
        end }
    end

    function p:Button(label, help, text, onClick, name)
        return put(label, help, function(r) return T.Button(r, text, nil, 28, onClick, "plain", nil, name) end)
    end

    return p
end

local function Field(at, key) return function() return at[key] end, function(v) at[key] = v; Changed() end end

-------------------------------------------------------------------------------
local function Nameplates(p)
    local N = E.P.nameplates
    p:Group("Marks")
    p:Switch("Show marks on nameplates", nil, N, "enabled")
    p:Switch("Revenge badge", "Pulsing red badge on players who killed you.", N, "showRevenge")
    p:Switch("Hard matchup", "Which raid marker each mark uses is set on the Marks page of the recap.", N, "showHard")
    p:Choice("Show hard matchups from", nil, { { 1, "Low" }, { 2, "Medium" }, { 3, "High" } }, 72, Field(N, "minTier"))
    p:Switch("Threat pips", "One to three small bars under the mark: low, medium or high.", N, "showPips")
    p:Switch("Easy matchup", "On every enemy player rated Easy, strangers included.", N, "showEasy")
    p:Switch("Recent kills and deaths", "On players who killed you or you killed, with a small label.", N, "showCross")
    p:Slider("Recent means the last", nil, 1, 60, 1, N, "crossMinutes", function(v) return format("%d min", v) end)
    p:Switch("Hide in dungeons and raids", nil, N, "hideInInstances")
    p:Button("Try it", "Shows the marks on your target for 12 seconds.", "Preview on target", function()
        if not E.Nameplates.ShowTestBadge("revenge") then
            E.Print("Target a unit with a visible nameplate first.")
        end
    end, "EasyPvP_OptPreview")

    p:Group("Where the marks sit")
    p:Choice("Marker position", nil, { { "eui", "EllesmereUI" }, { "right", "Right" }, { "left", "Left" }, { "top", "Top" } }, 84, Field(N, "markerMode"))
    p:Slider("Marker size", "Not used when the position follows EllesmereUI.", 12, 40, 1, N, "crossSize")
    p:Slider("Marker nudge left or right", nil, -40, 40, 1, N, "markerX")
    p:Slider("Marker nudge up or down", nil, -40, 40, 1, N, "markerY")

    p:Group("Where the Revenge badge sits")
    local spots = {}
    for i, a in ipairs(E.Nameplates.ANCHOR_ORDER) do
        spots[i] = { a, ({ STRIP = "With the markers", TOPLEFT = "Top left", TOPRIGHT = "Top right",
            BOTTOMLEFT = "Bottom left", BOTTOMRIGHT = "Bottom right" })[a] or (a:sub(1, 1) .. a:sub(2):lower()) }
    end
    p:Pick("Badge position", "Size, scale and offset count when it is not with the markers.", spots, Field(N, "anchor"))
    p:Slider("Badge size", nil, 10, 32, 1, N, "size")
    p:Slider("Badge scale", nil, 0.5, 2, 0.05, N, "scale", function(v) return format("%.2f", v) end)
    p:Slider("Badge offset left or right", nil, -80, 80, 1, N, "x")
    p:Slider("Badge offset up or down", nil, -80, 80, 1, N, "y")
end

-- Five steps in one row, more than the usual four: the classes can then be
-- compared at a glance.
local RATINGS = { { -1, "Easy" }, { 0, "Off" }, { 1, "Low" }, { 2, "Medium" }, { 3, "High" } }

local function Matchups(p)
    local P = E.P
    local head = p:Group("")
    widgets[#widgets + 1] = { Refresh = function()        -- follows a class override
        head:SetText("How dangerous each class is for a " .. E.LocalizedClass(E.MyClass()))
    end }
    for _, class in ipairs(E.CLASS_ORDER) do
        p:Choice("|c" .. E.ClassHex(class) .. E.LocalizedClass(class) .. "|r", nil, RATINGS, 64,
            function() return E.Matchups()[class] or 0 end, function(v) E.Matchups()[class] = v; Changed() end)
    end
    p:Button("Starting ratings", "Puts this class back to EasyPvP's own ratings.", "Reset", function()
        local class = E.MyClass()
        E.Confirm("Reset the ratings?", "Your own ratings for playing a " .. E.LocalizedClass(class) .. " are replaced by EasyPvP's.", "Reset", function()
            local row = E.Matchups(class)
            for k, v in pairs(E.DefaultMatchups(class)) do row[k] = v end
            Changed()
        end)
    end, "EasyPvP_OptResetMatchups")

    local function levels(v) return v == 0 and "Off" or format("%d", v) end
    p:Group("Levels")
    p:Slider("High when this many levels above you", nil, 0, 10, 1, P, "levelDelta", levels)
    p:Slider("Easy when this many levels below you", nil, 0, 15, 1, P, "easyLevelDelta", levels)
    p:Switch("High when the level shows as ??", "Levels count before the class. Specs can't be read from a nameplate.", P, "flagSkull")
end

local function Revenge(p)
    local R = E.P.revenge
    local function seconds(v) return format("%d s", v) end
    p:Group("Who is on the list")
    p:Switch("Mark assists too", "Anyone who hit you shortly before you died.", R, "markAssists")
    p:Slider("Shortly before means", nil, 3, 30, 1, R, "assistWindow", seconds)
    p:Choice("When you kill them", nil, { { "downgrade", "Avenged" }, { "clear", "Clear" }, { "keep", "Keep" } }, 78, Field(R, "onKill"))
    p:Switch("Share the list across characters", "Off: each character keeps its own list.", R, "accountWide",
        function() E.Fire("REVENGE_CHANGED"); Changed() end)
    p:Group("Alerts")
    p:Switch("Chat message when one is near", "When their nameplate shows, or you target or mouse over them.", R, "alertChat")
    p:Switch("Sound when one is near", nil, R, "alertSound")
    local sounds = {}
    for i, s in ipairs(E.Nameplates.SOUNDS) do sounds[i] = { s[1], s[2] } end
    p:Needs(p:Pick("Which sound", "Pick one to hear it.", sounds, function() return R.sound end, function(v)
        R.sound = v
        E.Nameplates.PlayRevengeSound()
        Changed()
    end), function() return R.alertSound end)
    p:Slider("Alert again after", "For the same player.", 10, 600, 10, R, "alertThrottle", seconds)
    p:Switch("Sound when revenge is taken", nil, R, "confirmSound")
end

local function Fights(p)
    local K, M = E.P.tracking, E.P.meter
    p:Group("What is recorded")
    p:Switch("Battlegrounds", nil, K, "battlegrounds")
    p:Switch("Arenas", nil, K, "arenas")
    p:Switch("Duels", nil, K, "duels")
    p:Switch("Escapes", "Fights that end without a kill.", K, "recordEscapes")
    p:Group("PvP meter")
    local function used() return M.enabled end
    p:Switch("Use the meter", "When off, it never shows. Fights are still recorded and the recap still opens.", M, "enabled")
    p:Needs(p:Switch("Pop up when a fight starts", "When off, the meter still records and you open it when you want.", M, "autoShow"), used)
    p:Needs(p:Switch("Hide after a fight", format("%d seconds after it ends, also when you opened the meter yourself.", M.hideDelay or 20), M, "autoHide"), used)
    p:Needs(p:Switch("Lock its position", nil, M, "locked"), used)
end

local function Look(p)
    local P = E.P
    p:Group("Windows")
    p:Choice("Window size", nil, { { 0.85, "Small" }, { 1, "Normal" }, { 1.15, "Large" } }, 72,
        function() return P.scale end, function(v) P.scale = v; T.Rescale() end)
    p:Choice("Theme", "EllesmereUI's Custom Color goes first.", T.THEMES, 60,
        function() return P.theme end, function(v) P.theme = v; T.RefreshLooks() end)
    p:Slider("Window background", nil, 0.2, 1, 0.01, P, "windowAlpha", function(v) return format("%d%%", v * 100 + 0.5) end, T.RefreshLooks)
    if T.HasEUI() then
        p:Switch("Use EllesmereUI's font", "The accent colour and a custom background always follow EllesmereUI.", P, "euiFont", T.RefreshFonts)
    end
    p:Group("Minimap")
    p:Switch("Minimap button", nil, P.minimap, "show")
end

local PAGES = {
    { "nameplates", "Nameplates", "eye", "The marks EasyPvP draws on enemy players.", Nameplates },
    { "matchups", "Matchups", "scale", "Decides who gets the hard or the easy mark.", Matchups },
    { "revenge", "Revenge", "revenge", "Who you owe one, and when to tell you.", Revenge },
    { "fights", "Fights", "meter", "What is recorded, and how the meter behaves.", Fights },
    { "look", "Look", "palette", "Changes are saved right away.", Look },
}

-------------------------------------------------------------------------------
local function Build()
    if frame then return frame end
    frame = T.Window({
        name = "EasyPvP_OptionsFrame", width = W, height = HIGH,
        store = E.P.options, defPoint = "CENTER", defX = 0, defY = 20, escape = true,
    })
    book = T.Book(frame.body, PAGES, function(key)
        for k, p in pairs(pages) do p.page:SetShown(k == key) end
        O.Refresh()
        if pages[key] then pages[key].scroll:To(0) end
    end, function() frame:Hide() end)
    for _, d in ipairs(PAGES) do
        local p = Page(book.page)
        d[5](p)
        p:Finish()
        pages[d[1]] = p
    end
    local about = T.Text(book.side, "cap", "faint")
    about:SetPoint("BOTTOMLEFT", 20, 22)
    about:SetText("EasyPvP " .. E.VERSION)
    local source = T.Text(book.side, "cap", "faint")
    source:SetPoint("BOTTOMLEFT", 20, 38)
    source:SetText("Data: " .. (E.Tracker.backend or "?"))
    frame:SetScript("OnShow", function() O.Refresh() end)
    book:Open("nameplates")
    return frame
end

function O.Refresh()
    if not frame then return end
    for _, w in ipairs(widgets) do w:Refresh() end
    local p = pages[book.key]
    if p and frame:IsShown() then p.scroll:SetTall(max(1, p.tall)) end
end

function O.Toggle()
    Build()
    frame:SetShown(not frame:IsShown())
end

-- From a button in another window: never closes them, only brings them to the front
function O.Open()
    Build()
    frame:Show()
    frame:Raise()
end

E.On("TOGGLE_OPTIONS", O.Toggle)
E.On("OPEN_OPTIONS", O.Open)
-- also changed on the recap's Marks page
E.On("OPTIONS_CHANGED", function() if frame and frame:IsShown() then O.Refresh() end end)

-- A small entry in the game's AddOns settings list that opens this window.
E.On("LOGIN", function()
    E.RunOutOfCombat(function()
        if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
        local panel = CreateFrame("Frame", "EasyPvP_SettingsPanel")
        local title = T.Text(panel, "title")
        title:SetPoint("TOPLEFT", 16, -16)
        title:SetText("EasyPvP")
        local btn = T.Button(panel, "Open EasyPvP options", nil, 30, function()
            if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
            O.Toggle()
        end, "gold", nil, "EasyPvP_SettingsOpen")
        btn:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
        local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, panel, "EasyPvP")
        if ok and cat then pcall(Settings.RegisterAddOnCategory, cat) end
    end)
end)
