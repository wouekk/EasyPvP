-------------------------------------------------------------------------------
--  EasyPvP / Theme.lua
--  The look shared by Marcin's addons (VISUAL_IDENTITY.md), and the widgets
--  every window is built from. The base is Handyman's Theme.lua.
--    * dark surfaces, thin lines and small corners, in one of four themes (THEMES);
--    * gold means the one thing to press next, and the logo;
--    * the accent (EllesmereUI's own, live) means chosen or switched on;
--    * red means a problem or a loss.
--  On EllesmereUI's Custom Color background our surfaces turn
--  see-through and EllesmereUI paints the window (see paintWindow).
--  EllesmereUI is only read, through its public functions; none of its frames
--  or settings are touched. Also holds the Unlock Mode bridge.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E

local T = {}
E.Theme = T

local type, ipairs, pairs, pcall, floor, max, min = type, ipairs, pairs, pcall, math.floor, math.max, math.min

local MEDIA = "Interface\\AddOns\\EasyPvP\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
T.MEDIA = MEDIA
T.WHITE = WHITE

-------------------------------------------------------------------------------
--  Tokens
-------------------------------------------------------------------------------
local function hex(h)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

-- The four themes a player can pick from in the settings. Only surfaces, lines
-- and plain text differ; gold, red and the accent are the same in all of them.
local THEMES = {
    gray  = { top = "1F1F20", bottom = "161617", side = "0E0E0F", card = "28282A", raised = "37373A", well = "0B0B0C",
              line = "96969C", corner = "B4B4BA", text = "F3F3F4", dim = "B6B6BA", faint = "919196" },
    black = { top = "0E0E0F", bottom = "080809", side = "030303", card = "171718", raised = "262628", well = "000000",
              line = "85858B", corner = "A2A2A8", text = "F3F3F4", dim = "B0B0B4", faint = "87878C" },
    brown = { top = "1D1813", bottom = "110E0B", side = "0C0A08", card = "261F18", raised = "342B21", well = "0B0907",
              line = "B08A55", corner = "F0C869", text = "F4EFE6", dim = "B9AE9E", faint = "8E8474" },
    blue  = { top = "1A2133", bottom = "121826", side = "0B101B", card = "212A40", raised = "303B57", well = "080C15",
              line = "8491B0", corner = "AEBAD6", text = "F1F4FB", dim = "B3BCD1", faint = "8D98B2" },
}
T.THEMES = { { "brown", "Brown" }, { "gray", "Gray" }, { "black", "Black" }, { "blue", "Blue" } }

-- top, bottom: the window. side: the side column. raised: plain buttons, a switch
-- that is off. well: text fields. line: lines and edges. corner: window corners.
T.C = {
    ink     = hex("1C1408"),  -- words on gold
    gold    = hex("F0C869"),
    red     = hex("F27A6E"),
    accent  = hex("5CC8B4"),  -- only without EllesmereUI
    -- how a fight went, and whose damage it is
    win     = hex("8FCB8A"),
    trade   = hex("E6A562"),  -- both died; also a revenge that is settled
    dealt   = hex("7FB2E6"),
}
for name, h in pairs(THEMES.brown) do T.C[name] = hex(h) end

-- On a Custom Color background: the same names, see-through. The last number
-- scales the strength a surface asks for.
local GLASS = {
    side = { 0, 0, 0, 0.40 }, card = { 1, 1, 1, 0.043 }, raised = { 1, 1, 1, 0.10 },
    well = { 0, 0, 0, 0.47 }, line = { 1, 1, 1, 0.42 },
}
local glass = false
local painted = {}      -- [texture, text or shape] = { colour, strength }: what a theme or Custom Color changes
                        -- (strong keys: a shape may have no other)

-- Colours of the marks on nameplates (Nameplates.lua); not part of the windows
T.COLORS = {
    revenge  = { 1.00, 0.22, 0.22 },
    avenged  = { 1.00, 0.60, 0.15 },
    tier     = { [1] = { 0.70, 0.70, 0.70 }, [2] = { 1.00, 0.82, 0.20 }, [3] = { 1.00, 0.35, 0.20 } },
}

-- T.H.win and so on: the colours as codes, for text with several of them in it
T.H = {}
local function code(c) return ("|cff%02x%02x%02x"):format(c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5) end
for name, c in pairs(T.C) do T.H[name] = code(c) end
T.H.low, T.H.medium, T.H.high = code(T.COLORS.tier[1]), code(T.COLORS.tier[2]), code(T.COLORS.tier[3])

-- name = { size, weight }
local STYLE = {
    hero = { 34, "SemiBold" }, title = { 22, "SemiBold" }, head = { 15, "SemiBold" },
    body = { 13, "Medium" }, strong = { 13, "SemiBold" }, sub = { 12, "Regular" }, cap = { 11, "Regular" },
}

local ICON = {}
for i, n in ipairs({ "swords", "skull", "trophy", "info", "marks", "gear", "close", "check",
    "choose", "revenge", "people", "list", "eye", "scale", "shield", "palette",
    "lock", "unlock", "search", "recap", "history", "meter", "plus", "down",
    "up", "inbox", "clock", "place" }) do
    ICON[n] = { ((i - 1) % 8) / 8, floor((i - 1) / 8) / 8 }
end

T.PAD = 24
local CORNER = 8               -- the piece of a rounded shape that never stretches

local strings, accentHooks, shells, fitted, bars = {}, {}, {}, {}, {}
T.windows = shells

-------------------------------------------------------------------------------
--  EllesmereUI: accent and font
-------------------------------------------------------------------------------
function T.HasEUI()
    return type(EllesmereUI) == "table" and not EUI_CLIENT_BLOCKED
end

function T.GetAccent()
    if T.HasEUI() and EllesmereUI.GetAccentColor then
        local ok, r, g, b = pcall(EllesmereUI.GetAccentColor)
        if ok and type(r) == "number" then return r, g, b end
    end
    if T.skin and T.skin.GetAccentColor then
        local ok, r, g, b = pcall(T.skin.GetAccentColor)
        if ok and type(r) == "number" then return r, g, b end
    end
    local a = T.C.accent
    return a[1], a[2], a[3]
end

function T.OnAccent(fn)
    accentHooks[#accentHooks + 1] = fn
    fn(T.GetAccent())
end

-- Words that lie on the accent: dark or cream, whichever is easier to read
function T.OnAccentWords()
    local r, g, b = T.GetAccent()
    local light = 0.2126 * r ^ 2.2 + 0.7152 * g ^ 2.2 + 0.0722 * b ^ 2.2
    return light > 0.18 and "ink" or "text"
end

-- Inter has no Chinese or Korean letters; those clients keep the game's font.
-- Names in another alphabet than the client's: see the font families below.
local LOCALE = GetLocale and GetLocale() or "enUS"
local GAMEFONT = LOCALE == "koKR" or LOCALE == "zhCN" or LOCALE == "zhTW"

local function ask(fn)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn)
    if ok then return v end
end

-- path, outline flag, shadow
local function fontFor(weight)
    if E.P and E.P.euiFont and T.HasEUI() then
        local path = ask(EllesmereUI.GetFontPath)
        if type(path) == "string" and path ~= "" then
            return path, ask(EllesmereUI.GetFontOutlineFlag) or "", ask(EllesmereUI.GetFontUseShadow) ~= false
        end
    end
    return not GAMEFONT and (MEDIA .. "Fonts\\Inter-" .. weight .. ".ttf") or nil, "", true
end

-- A text takes a font FAMILY: the game looks at the letters in it and picks the
-- member font for that alphabet, also when the text is secret. That way a Korean,
-- Chinese or Russian name shows on every client. Two rules of this engine:
-- a plain SetFont on a text pins its font for good, so texts only ever get
-- SetFontObject; and a shadow only draws when the font object carries it.
local ALPHABETS = { "roman", "russian", "korean", "simplifiedchinese", "traditionalchinese" }
local GAME_FILES = {
    russian = "Fonts\\FRIZQT___CYR.TTF", korean = "Fonts\\2002.TTF",
    simplifiedchinese = "Fonts\\ARKai_T.ttf", traditionalchinese = "Fonts\\blei00d.TTF",
}
-- the alphabet this client's own language is written in
local OWN = ({ ruRU = "russian", koKR = "korean", zhCN = "simplifiedchinese", zhTW = "traditionalchinese" })[LOCALE]
local families, familyCount = {}, 0

-- Our file over the game's. SetFont can answer false for a file the game has not
-- read yet (fresh start), so T.RefreshFonts asks again until it says yes.
local function dress(f)
    if not f.path or f.loaded then return end
    f.loaded = true
    for _, member in ipairs(f.ours) do
        local ok, answer = pcall(member.SetFont, member, f.path, f.size, f.flags)
        if not ok or answer == false then f.loaded = false end
    end
end

-- own: a number for a text field, which gets a family of its own
local function family(path, size, flags, shadow, own)
    local key = table.concat({ path or "", size, flags, shadow and 1 or 0, own or "" }, "|")
    local f = families[key]
    if f then dress(f) end
    if f ~= nil then return f end
    families[key] = false
    if not CreateFontFamily then return false end
    local inter = path and path:find(MEDIA, 1, true) == 1       -- Inter has Cyrillic letters too
    local members, takes = {}, {}
    for i, a in ipairs(ALPHABETS) do
        takes[a] = a == "roman" or a == OWN or (a == "russian" and inter)
        members[i] = { alphabet = a, height = size, flags = flags,
            file = (a == "roman" or a == OWN) and (STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF") or GAME_FILES[a] }
    end
    familyCount = familyCount + 1
    local ok, object = pcall(CreateFontFamily, "EasyPvP_Font" .. familyCount, members)
    if not (ok and object) then return false end
    f = { object = object, path = path, size = size, flags = flags, ours = {} }
    local function shade(o)
        o:SetShadowOffset(shadow and 1 or 0, shadow and -1 or 0)
        o:SetShadowColor(0, 0, 0, shadow and 0.5 or 0)
    end
    shade(object)
    for _, a in ipairs(ALPHABETS) do
        local member = object:GetFontObjectForAlphabet(a)
        if member then
            shade(member)
            if takes[a] then f.ours[#f.ours + 1] = member end
        end
    end
    dress(f)
    families[key] = f
    return f
end

local function setFont(fs, path, size, flags, shadow, own)
    local f = family(path, size, flags, shadow, own)
    if not f then                                -- no families: one font for everything
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags)
        if path then pcall(fs.SetFont, fs, path, size, flags) end
        fs:SetShadowOffset(shadow and 1 or 0, shadow and -1 or 0)
        fs:SetShadowColor(0, 0, 0, shadow and 0.5 or 0)
        return
    end
    -- colour and side stay the text's own; a colour can be secret, so it is only passed on
    local r, g, b, a = fs:GetTextColor()
    local side = fs:GetJustifyH()
    fs:SetFontObject(f.object)
    if side then fs:SetJustifyH(side) end
    if r ~= nil then pcall(fs.SetTextColor, fs, r, g, b, a) end
end

local function applyFont(fs)
    local path, flags, shadow = fontFor(fs._epWeight)
    setFont(fs, path, fs._epSize, flags, shadow and not fs._epFlat, fs._epField)
end

local function track(fs, style)
    local s = STYLE[style] or STYLE.body
    fs._epSize, fs._epWeight = s[1], s[2]
    applyFont(fs)
    strings[#strings + 1] = fs
end

-- Dark words on gold or on the accent carry no shadow
function T.Flat(fs, flat)
    if (fs._epFlat or false) ~= flat then
        fs._epFlat = flat
        applyFont(fs)
    end
end

-- Text outside the windows (nameplate marks), at any size
function T.SetFont(fs, size)
    fs._epSize, fs._epWeight = size, "SemiBold"
    applyFont(fs)
    strings[#strings + 1] = fs
end

-- The game can leave a text blank that got its words before its window was laid
-- out, above all one held at its left AND right side (seen 27 Dec 2026: the side
-- menu had no labels). Give fixed words one side and a width, never two sides.
-- As a second net, each text gets its words again once, when it is first in view.
local rewriting
function T.Rewrite()
    if rewriting then return end
    rewriting = true
    C_Timer.After(0, function()
        rewriting = nil
        for _, fs in ipairs(strings) do
            if not fs._epSeen and not fs.HasFocus and fs.GetText and fs:IsVisible() then
                fs._epSeen = true
                local t = fs:GetText()
                if t ~= nil and not E.IsSecret(t) and t ~= "" then fs:SetText(""); fs:SetText(t) end
            end
        end
    end)
end

local function remember(region, name, alpha)
    if THEMES.brown[name] then
        local p = painted[region] or {}
        p[1], p[2] = name, alpha
        painted[region] = p
    else
        painted[region] = nil
    end
end

-- The colour a surface really gets, and a note to paint it again
local function mix(region, name, alpha)
    remember(region, name, alpha)
    local g = glass and GLASS[name]
    if g then return g[1], g[2], g[3], alpha * g[4] end
    local c = type(name) == "table" and name or T.C[name]
    return c[1], c[2], c[3], alpha
end

function T.Color(region, name, alpha)
    if region:GetObjectType() == "Texture" then
        region:SetVertexColor(mix(region, name, alpha or 1))
    else
        local c = T.C[name]
        remember(region, name, alpha or 1)
        region:SetTextColor(c[1], c[2], c[3], alpha or 1)
    end
    return region
end

-------------------------------------------------------------------------------
--  Small movements: one driver, asleep when nothing moves
-------------------------------------------------------------------------------
local moves, driver = {}, CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self, dt)
    local busy
    for key, m in pairs(moves) do
        m.t = m.t + dt
        local p = min(1, m.t / m.dur)
        if p >= 1 then moves[key] = nil else busy = true end
        m.fn(1 - (1 - p) ^ 3)
    end
    if not busy and not next(moves) then self:Hide() end
end)
function T.Move(key, dur, fn)
    moves[key] = { t = 0, dur = dur, fn = fn }
    driver:Show()
end

-- Fades a texture (or slice) to an alpha
local function fade(obj, to, dur)
    local from = obj._epA or 0
    if from == to then return end
    T.Move(obj, dur or 0.12, function(p)
        obj._epA = from + (to - from) * p
        obj:SetAlpha(obj._epA)
    end)
end

-------------------------------------------------------------------------------
--  Shapes
-------------------------------------------------------------------------------
function T.Fill(parent, layer, name, alpha, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetTexture(WHITE)
    return T.Color(t, name or "well", alpha)
end

function T.Art(parent, file, w, h, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetTexture(MEDIA .. file)
    if w then t:SetSize(w, h) end
    return t
end

-- c1 is left or top
local function gradient(t, dir, c1, a1, c2, a2)
    remember(t)
    if t.SetGradient and CreateColor then
        local from, to = CreateColor(c1[1], c1[2], c1[3], a1), CreateColor(c2[1], c2[2], c2[3], a2)
        if dir == "VERTICAL" then from, to = to, from end
        if pcall(t.SetGradient, t, dir, from, to) then return end
    end
    t:SetVertexColor(c1[1], c1[2], c1[3], (a1 + a2) / 2)
end
T.Gradient = gradient

local Slice = {}
Slice.__index = Slice
function Slice:SetColor(name, alpha)
    local r, g, b, a = mix(self, name, alpha or 1)
    for _, t in ipairs(self) do t:SetVertexColor(r, g, b, a) end
    if self._epA then self:SetAlpha(self._epA) end      -- a new colour also resets the alpha
    return self
end
function Slice:SetAlpha(a)
    self._epA = a
    for _, t in ipairs(self) do t:SetAlpha(a) end
end
function Slice:SetShown(v) for _, t in ipairs(self) do t:SetShown(v) end end

-- Nine pieces of a square picture, so its corners keep their size.
-- cut: the corner in the picture (0 to 0.5), px: on screen, out: beyond the frame
function T.Slice(frame, file, px, cut, layer, sub, out)
    local s, o = setmetatable({}, Slice), out or 0
    local at = { 0, cut, 1 - cut, 1 }
    local grid = {}
    for row = 1, 3 do
        for col = 1, 3 do
            local t = T.Art(frame, file, nil, nil, layer or "BACKGROUND", sub)
            t:SetTexCoord(at[col], at[col + 1], at[row], at[row + 1])
            s[#s + 1], grid[row * 10 + col] = t, t
        end
    end
    local function corner(id, point, x, y)
        grid[id]:SetSize(px, px)
        grid[id]:SetPoint(point, frame, point, x, y)
    end
    corner(11, "TOPLEFT", -o, o); corner(13, "TOPRIGHT", o, o)
    corner(31, "BOTTOMLEFT", -o, -o); corner(33, "BOTTOMRIGHT", o, -o)
    local function between(id, a, pa, b, pb)
        grid[id]:SetPoint("TOPLEFT", grid[a], pa)
        grid[id]:SetPoint("BOTTOMRIGHT", grid[b], pb)
    end
    between(12, 11, "TOPRIGHT", 13, "BOTTOMLEFT")
    between(32, 31, "TOPRIGHT", 33, "BOTTOMLEFT")
    between(21, 11, "BOTTOMLEFT", 31, "TOPRIGHT")
    between(23, 13, "BOTTOMLEFT", 33, "TOPRIGHT")
    between(22, 11, "BOTTOMRIGHT", 33, "TOPLEFT")
    return s
end

local function round(frame, name, alpha, sub, layer)
    return T.Slice(frame, "round", CORNER, 0.25, layer, sub):SetColor(name, alpha)
end
local function edge(frame, name, alpha, sub, layer)
    return T.Slice(frame, "edge", CORNER, 0.25, layer or "BORDER", sub):SetColor(name, alpha)
end

T.Round, T.Edge = round, edge

-- A capsule for things up to 24 high
local function pill(frame, h, name, layer, sub)
    local s = setmetatable({}, Slice)
    local l, m, r = T.Art(frame, "pill", h / 2, h, layer, sub), T.Art(frame, "pill", nil, nil, layer, sub), T.Art(frame, "pill", h / 2, h, layer, sub)
    l:SetTexCoord(0, 0.25, 0, 1); m:SetTexCoord(0.25, 0.75, 0, 1); r:SetTexCoord(0.75, 1, 0, 1)
    l:SetPoint("LEFT"); r:SetPoint("RIGHT")
    m:SetPoint("TOPLEFT", l, "TOPRIGHT"); m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    s[1], s[2], s[3] = l, m, r
    return s:SetColor(name)
end

function T.Glyph(parent, name, size, colour, layer)
    local t = T.Art(parent, "icons", size, size, layer or "ARTWORK", 2)
    function t:SetGlyph(n)
        local c = ICON[n]
        self:SetTexCoord(c[1], c[1] + 0.125, c[2], c[2] + 0.125)
    end
    t:SetGlyph(name)
    return T.Color(t, colour or "dim")
end

-- A game icon in a thin frame
function T.Icon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    T.Fill(f, "BACKGROUND", "line", 0.75):SetAllPoints()
    local dark = T.Fill(f, "BORDER", "well", 1)
    dark:SetPoint("TOPLEFT", 1, -1); dark:SetPoint("BOTTOMRIGHT", -1, 1)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetPoint("TOPLEFT", 2, -2); f.tex:SetPoint("BOTTOMRIGHT", -2, 2)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function f:SetTexture(p) self.tex:SetTexture(p) end
    return f
end

function T.Text(parent, style, colour, justify, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    track(fs, style)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return T.Color(fs, colour or "text")
end

-- Several lines at most, then the game cuts it
function T.Wrap(fs, width, lines)
    fs:SetWidth(width)
    fs:SetWordWrap(true)
    fs:SetJustifyV("TOP")
    fs:SetSpacing(3)
    if fs.SetMaxLines then fs:SetMaxLines(lines) end
    return fs
end

function T.Line(parent, alpha, layer)
    local t = T.Fill(parent, layer or "BORDER", "line", alpha or 0.18)
    t:SetHeight(1)
    return t
end

function T.Card(parent, colour)
    local f = CreateFrame("Frame", nil, parent)
    f.fill = round(f, colour or "card", 0.92, -2)
    f.edge = edge(f, "line", 0.24, 0)
    return f
end

-- show(frame) puts the tooltip up. Kept on the frame, so a row that gets another
-- item under a resting mouse can show it again (T.FreshTip).
function T.TipBy(frame, show)
    frame.ShowTip = show
    frame:HookScript("OnEnter", show)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

function T.Tip(frame, fn)
    T.TipBy(frame, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        fn(self, GameTooltip)
        GameTooltip:Show()
    end)
end

-- After a frame's contents changed: its tooltip, when it is the one on screen, follows
function T.FreshTip(frame)
    if not frame.ShowTip or not GameTooltip:IsOwned(frame) then return end
    if frame:IsShown() then frame:ShowTip() else GameTooltip:Hide() end
end

local function click()
    if SOUNDKIT then pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
end

-------------------------------------------------------------------------------
--  Buttons
--  gold: the one thing to do next. plain: the rest. quiet: no box until hover.
-------------------------------------------------------------------------------
local LOOK = {
    gold  = { fill = "gold", a = 1, words = "ink", line = 0, hover = 0.22 },
    plain = { fill = "raised", a = 1, words = "text", line = 0.30, hover = 0.08 },
    quiet = { fill = "raised", a = 0, words = "dim", line = 0, hover = 0.08 },
}

-- Dresses a button frame
function T.Dress(b, text, kind, glyph)
    b.fill = round(b, "raised", 1, 0)
    b.edge = edge(b, "line", 0.3, 0)
    b.glow = round(b, "text", 1, 1, "ARTWORK")
    b.glow:SetAlpha(0)
    b.down = round(b, "well", 1, 2, "ARTWORK")
    b.down:SetAlpha(0)
    b.text = T.Text(b, "strong", "text", "CENTER")
    if glyph then
        b.glyph = T.Glyph(b, glyph, 16, "text", "OVERLAY")
        b.glyph:SetPoint("RIGHT", b.text, "LEFT", -6, 0)
    end
    b.text:SetPoint("CENTER", glyph and 11 or 0, 0)
    b.text:SetText(text or "")
    function b:Paint()
        local k = LOOK[self.kind]
        local dead = self.dead
        self.fill:SetColor(dead and "raised" or k.fill, dead and k.a * 0.45 or k.a)
        self.edge:SetColor("line", dead and k.line * 0.5 or k.line)
        T.Color(self.text, dead and "faint" or k.words)
        if self.glyph then T.Color(self.glyph, dead and "faint" or k.words) end
        T.Flat(self.text, self.kind == "gold" and not dead)
    end
    function b:SetKind(v) if self.kind ~= v then self.kind = v; self:Paint() end end
    function b:SetDead(v) self.dead = v and true or nil; self:Paint() end
    b.kind = kind or "plain"
    b:Paint()
    b:HookScript("OnEnter", function(self) if not self.dead then fade(self.glow, LOOK[self.kind].hover) end end)
    b:HookScript("OnLeave", function(self) fade(self.glow, 0); self.down:SetAlpha(0) end)
    b:HookScript("OnMouseDown", function(self) if not self.dead then self.down:SetAlpha(0.25) end end)
    b:HookScript("OnMouseUp", function(self) self.down:SetAlpha(0) end)
    return b
end

-- width nil: as wide as its words
function T.Button(parent, text, width, height, onClick, kind, glyph, name)
    local b = CreateFrame("Button", name, parent)
    b:SetSize(width or 60, height or 28)
    T.Dress(b, text, kind, glyph)
    local function fit(self)
        if not width then self:SetWidth(floor(self.text:GetStringWidth() + 0.5) + (glyph and 46 or 26)) end
    end
    function b:SetLabel(s) if self.text:GetText() ~= s then self.text:SetText(s); fit(self) end end
    b.Fit = fit
    fit(b)
    if not width then fitted[#fitted + 1] = b end
    b:SetScript("OnClick", function(self, ...) click(); if onClick then onClick(self, ...) end end)
    b:SetScript("OnEnable", function(self) self:SetDead(false) end)
    b:SetScript("OnDisable", function(self) self:SetDead(true) end)
    return b
end

-- A button that opens a menu with ticks. rows() gives { label, note, tip, on, dead, click }.
-- One menu is open at a time; a click anywhere else closes it.
local menu
local ROW_H = 30
local function buildMenu()
    menu = CreateFrame("Button", nil, UIParent)
    menu:SetAllPoints(UIParent)
    menu:SetFrameStrata("FULLSCREEN")
    menu:RegisterForClicks("AnyDown")
    menu:SetScript("OnClick", function() menu:Hide() end)
    menu:SetScript("OnHide", function() menu:Hide(); menu.owner = nil end)
    menu.panel = CreateFrame("Frame", nil, menu)
    menu.panel:EnableMouse(true)
    menu.panel:SetClampedToScreen(true)
    T.Slice(menu.panel, "shadow", 26, 0.47, "BACKGROUND", -8, 14):SetColor({ 0, 0, 0 }, 0.7)
    round(menu.panel, "bottom", 1, -2)
    round(menu.panel, "card", 1, -1)
    edge(menu.panel, "line", 0.6, 0)
    menu.rows = {}
end

local function menuRow(i)
    local r = CreateFrame("Button", nil, menu.panel)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H); r:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * ROW_H)
    r.box = CreateFrame("Frame", nil, r)
    r.box:SetSize(16, 16)
    r.box:SetPoint("LEFT", 10, 0)
    round(r.box, "well", 1, 0)
    r.box.on = round(r.box, "accent", 1, 1)
    T.OnAccent(function(cr, cg, cb) r.box.on:SetColor({ cr, cg, cb }, 1) end)
    edge(r.box, "line", 0.5, 2)
    r.tick = T.Glyph(r.box, "check", 14, "ink", "OVERLAY")
    r.tick:SetPoint("CENTER")
    r.name = T.Text(r, "body")
    r.name:SetPoint("LEFT", 36, 0)
    r.note = T.Text(r, "cap", "faint", "RIGHT")
    r.note:SetPoint("RIGHT", -10, 0)
    T.Hover(r)
    r:SetScript("OnClick", function(self)
        if self.item.dead then return end
        click()
        self.item.click()
        if menu.owner and menu.owner.single then menu:Hide() else menu:Fill() end
    end)
    r:HookScript("OnEnter", function(self)
        if not self.item.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.item.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

function T.Drop(parent, height, rows)
    local b
    b = T.Button(parent, "", nil, height, function()
        if not menu then buildMenu() end
        function menu:Fill()
            local list, wide = rows(), 150
            for i = 1, max(#list, #self.rows) do
                local it = list[i]
                self.rows[i] = self.rows[i] or menuRow(i)
                local r = self.rows[i]
                r:SetShown(it ~= nil)
                if it then
                    r.item = it
                    r.name:SetText(it.label)
                    r.note:SetText(it.note or "")
                    T.Color(r.name, it.dead and "faint" or "text")
                    r.box:SetAlpha(it.dead and 0.35 or 1)
                    r.box.on:SetShown(it.on)
                    r.tick:SetShown(it.on)
                    T.Color(r.tick, T.OnAccentWords())
                    wide = max(wide, r.name:GetStringWidth() + r.note:GetStringWidth() + 80)
                end
            end
            self.panel:SetSize(wide, max(1, #list) * ROW_H + 8)
        end
        -- on the window itself: closes with it and has its scale. On the button, a
        -- scrolling page would cut the menu off at its edge
        local w = b
        while w:GetParent() and w:GetParent() ~= UIParent do w = w:GetParent() end
        menu:SetParent(w)
        menu:SetFrameStrata("FULLSCREEN")
        menu.panel:ClearAllPoints()
        menu.panel:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -4)
        menu.owner = b
        menu:Fill()
        menu:Show()
    end, "plain", "choose")
    return b
end

-- The same menu for one choice out of many: values() gives { { value, label }, ... }
function T.Pick(parent, height, values, getter, setter)
    local b
    b = T.Drop(parent, height, function()
        local rows = {}
        for i, v in ipairs(values()) do
            rows[i] = { label = v[2], on = getter() == v[1], click = function() setter(v[1]); b:Refresh() end }
        end
        return rows
    end)
    b.single = true
    function b:Refresh()
        for _, v in ipairs(values()) do if v[1] == getter() then self:SetLabel(v[2]) end end
    end
    b:Refresh()
    return b
end

function T.IconButton(parent, glyph, size, onClick, tip, hot)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.back = round(b, "text", 1, 0)
    b.back:SetAlpha(0)
    b.glyph = T.Glyph(b, glyph, 16, "dim")
    b.glyph:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self) fade(self.back, 0.09); T.Color(self.glyph, hot or "text") end)
    b:SetScript("OnLeave", function(self) fade(self.back, 0); T.Color(self.glyph, "dim") end)
    b:SetScript("OnClick", function(self, ...) click(); onClick(self, ...) end)
    if tip then T.Tip(b, function(_, t) t:AddLine(type(tip) == "function" and tip() or tip, 1, 1, 1, true) end) end
    return b
end

-- The knob of a switch that is on: dark on a very light accent, or it disappears
local function knobColour()
    local r, g, b = T.GetAccent()
    return 0.2126 * r ^ 2.2 + 0.7152 * g ^ 2.2 + 0.0722 * b ^ 2.2 > 0.6 and "well" or "text"
end

function T.Switch(parent, getter, setter)
    local c = CreateFrame("CheckButton", nil, parent)
    c:SetSize(38, 20)
    c.off = pill(c, 20, "raised", "BACKGROUND", 0)
    c.on = pill(c, 20, "raised", "BACKGROUND", 1)
    T.OnAccent(function(r, g, b) c.on:SetColor({ r, g, b }, 0.9) end)
    c.knob = T.Art(c, "circle", 14, 14, "ARTWORK", 1)
    local function paint()
        local a, z, p = T.C.faint, T.C[knobColour()], c._epP
        c.knob:SetVertexColor(a[1] + (z[1] - a[1]) * p, a[2] + (z[2] - a[2]) * p, a[3] + (z[3] - a[3]) * p, 1)
    end
    local function place(p)
        c._epP = p
        c.on:SetAlpha(p)
        c.knob:ClearAllPoints()
        c.knob:SetPoint("LEFT", 3 + 18 * p, 0)
        paint()
    end
    function c:Refresh()
        local v = getter() and true or false
        self:SetChecked(v)
        local to, from = v and 1 or 0, self._epP
        if from == nil or not self:IsVisible() then place(to)
        elseif from ~= to and self._epTo ~= to then T.Move(self, 0.16, function(p) place(from + (to - from) * p) end) end
        self._epTo = to
    end
    c:SetScript("OnClick", function(self)
        click()
        setter(self:GetChecked() and true or false)
        self:Refresh()
    end)
    c:Refresh()
    T.OnAccent(paint)          -- also runs after a change of theme
    return c
end

-- One of a few: values = { { value, label }, ... }
function T.Choice(parent, values, cell, getter, setter)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(cell * #values + 4, 28)
    round(f, "well", 0.9, -1)
    edge(f, "line", 0.24, 0)
    f.cells = {}
    for i, v in ipairs(values) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(cell, 24)
        b:SetPoint("LEFT", 2 + (i - 1) * cell, 0)
        b.back = round(b, "accent", 1, 0)
        T.OnAccent(function(r, g, bb) b.back:SetColor({ r, g, bb }, 0.9) end)
        b.text = T.Text(b, "body", "dim", "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(v[2])
        b:SetScript("OnClick", function() click(); setter(v[1]); f:Refresh() end)
        f.cells[i] = b
    end
    function f:Refresh()
        for i, v in ipairs(values) do
            local on = getter() == v[1]
            self.cells[i].back:SetShown(on)
            T.Color(self.cells[i].text, on and T.OnAccentWords() or "dim")
            T.Flat(self.cells[i].text, on and T.OnAccentWords() == "ink")
        end
    end
    T.OnAccent(function() f:Refresh() end)
    return f
end

function T.Slider(parent, width, minV, maxV, step, getter, setter, fmt)
    local s = CreateFrame("Slider", nil, parent)
    s:SetSize(width, 20)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    pill(s, 6, "raised", "BACKGROUND", 0)
    s:SetThumbTexture(MEDIA .. "circle")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(16, 16)
    T.Color(thumb, "text")
    local fill = T.Fill(s, "BORDER", "accent", 1)
    fill:SetHeight(4)
    fill:SetPoint("LEFT", 2, 0); fill:SetPoint("RIGHT", thumb, "CENTER")
    T.OnAccent(function(r, g, b) fill:SetVertexColor(r, g, b, 0.9) end)
    s.value = T.Text(s, "strong", "text", "RIGHT")
    s.value:SetPoint("RIGHT", s, "LEFT", -12, 0)
    s:SetScript("OnValueChanged", function(self, v)
        v = floor(v * 100 + 0.5) / 100
        self.value:SetText(fmt(v))
        if self.ready then setter(v) end
    end)
    s:HookScript("OnMouseDown", function(self) self.held = true end)
    s:HookScript("OnMouseUp", function(self) self.held = nil end)
    s:HookScript("OnHide", function(self) self.held = nil end)
    function s:Refresh()
        if self.held then return end          -- never move it under the player's hand
        self.ready = nil
        self:SetValue(getter())
        self.value:SetText(fmt(getter()))
        self.ready = true
    end
    s:Refresh()
    return s
end

-- A text field. bare: its box only shows under the mouse or while typing.
local fieldFont = 0
function T.Field(parent, width, height, hint, bare, name)
    local eb = CreateFrame("EditBox", name, parent)
    eb:SetSize(width, height)
    eb:SetAutoFocus(false)
    fieldFont = fieldFont + 1    -- a box never shares its font object
    eb._epField = fieldFont
    track(eb, bare and "sub" or "body")
    T.Color(eb, bare and "dim" or "text")
    eb:SetTextInsets(bare and 6 or 10, bare and 6 or 10, 0, 0)
    eb.back = round(eb, "well", 0.85, -1)
    eb.edge = edge(eb, "line", 0.30, 0)
    eb.lit = edge(eb, "accent", 1, 1)
    eb.lit:SetAlpha(0)
    T.OnAccent(function(r, g, b) eb.lit:SetColor({ r, g, b }, 0.9) end)
    if bare then eb.back:SetShown(false); eb.edge:SetShown(false) end
    local function box(self, over)
        if not bare then return end
        local on = over or self:HasFocus() or false
        self.back:SetShown(on); self.edge:SetShown(on)
    end
    eb.hint = T.Text(eb, bare and "sub" or "body", "faint")
    eb.hint:SetPoint("LEFT", bare and 6 or 10, 0)
    if width then eb.hint:SetWidth(width - (bare and 12 or 20)) end
    eb.hint:SetText(hint or "")
    local function empty(self) self.hint:SetShown(self:GetText() == "" and not self:HasFocus()) end
    eb:SetScript("OnEnter", function(self) box(self, true) end)
    eb:SetScript("OnLeave", function(self) box(self) end)
    eb:SetScript("OnEditFocusGained", function(self) fade(self.lit, 1); box(self); empty(self) end)
    eb:SetScript("OnTextChanged", empty)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- save(text) runs when the writing is done
    function eb:OnDone(save)
        self:SetScript("OnEditFocusLost", function(s) save(s:GetText()); fade(s.lit, 0); box(s); empty(s) end)
    end
    eb:OnDone(function() end)
    empty(eb)
    return eb
end

-------------------------------------------------------------------------------
--  Lists and pages that scroll
-------------------------------------------------------------------------------
local function scrollBar(parent)
    local sb = CreateFrame("Slider", nil, parent)
    sb:SetOrientation("VERTICAL")
    sb:SetWidth(8)
    sb:SetMinMaxValues(0, 0)
    sb:SetValue(0)
    sb:SetThumbTexture(WHITE)
    local t = sb:GetThumbTexture()
    t:SetSize(3, 36)
    T.Color(t, "line", 0.55)
    return sb
end

-- Rows in one card. rowHeight: a number, or a function of the item.
-- make(parent) -> row; fill(row, item, number). bare: without the card.
function T.List(parent, rowHeight, make, fill, bare)
    local list = bare and CreateFrame("Frame", nil, parent) or T.Card(parent)
    list.rows, list.items, list.offset = {}, {}, 0
    local sb = scrollBar(list)
    sb:SetValueStep(1)
    if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(true) end
    sb:SetPoint("TOPRIGHT", -2, -8)
    sb:SetPoint("BOTTOMRIGHT", -2, 8)

    local function tall(item) return type(rowHeight) == "function" and rowHeight(item) or rowHeight end

    -- how much room all rows need
    function list:Need()
        local h = 4
        for _, item in ipairs(self.items) do h = h + tall(item) end
        return h
    end

    function list:Refresh()
        local room, items = self:GetHeight() - 4, self.items
        -- the last row that can be the first one on screen
        local last, h = #items, 0
        while last > 0 and (last == #items or h + tall(items[last]) <= room) do
            h, last = h + tall(items[last]), last - 1
        end
        self.offset = min(self.offset, last)
        sb.busy = true
        sb:SetMinMaxValues(0, last)
        sb:SetValue(self.offset)
        sb.busy = nil
        sb:SetShown(last > 0)
        local y, i = 0, 1
        while true do
            local item = items[i + self.offset]
            local rh = item and tall(item)
            if not item or i > 1 and y + rh > room then break end
            local row = self.rows[i]
            if not row then
                row = make(self)
                row.rule = T.Line(row, 0.16)
                row.rule:SetPoint("BOTTOMLEFT", row.inset or 14, 0)
                row.rule:SetPoint("BOTTOMRIGHT", -14, 0)
                row:SetPoint("RIGHT", self, "RIGHT", -1, 0)
                self.rows[i] = row
            end
            row:SetHeight(rh)
            row:SetPoint("TOPLEFT", 1, -2 - y)
            row:Show()
            local under = items[i + self.offset + 1]
            y, i = y + rh, i + 1
            row.rule:SetShown(under ~= nil and y + tall(under) <= room)
            row.item = item
            fill(row, item, i - 1 + self.offset)
        end
        for n = i, #self.rows do self.rows[n]:Hide() end
        for _, row in ipairs(self.rows) do T.FreshTip(row) end
    end
    -- top: another list than before, so start at its first row again
    function list:SetItems(items, top)
        self.items = items
        if top then self.offset = 0 end
        self:Refresh()
    end
    sb:SetScript("OnValueChanged", function(_, v)
        if sb.busy then return end
        list.offset = floor(v + 0.5)
        list:Refresh()
    end)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(self, d) self.offset = max(0, self.offset - d); self:Refresh() end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

-- A list with a line of headings above it, in one card.
-- cols: { label, x, width, justify, key }; without a width it runs to the edge.
-- onSort(key): makes the headings with a key buttons.
function T.Table(parent, cols, rowHeight, make, fill, onSort)
    local box = T.Card(parent)
    box.cols, box.heads = cols, {}
    for i, col in ipairs(cols) do
        local h = CreateFrame(onSort and col.key and "Button" or "Frame", nil, box)
        h:SetHeight(28)
        h:SetPoint("TOPLEFT", col.x, 0)
        if col.width then h:SetWidth(col.width) else h:SetPoint("RIGHT", -16, 0) end
        h.text = T.Text(h, "cap", "faint", col.justify)
        h.text:SetPoint(col.justify or "LEFT")
        h.text:SetText(col.label)
        if onSort and col.key then
            h.arrow = T.Glyph(h, "down", 12, "text")
            if col.justify == "RIGHT" then h.arrow:SetPoint("RIGHT", h.text, "LEFT", -2, 0)
            else h.arrow:SetPoint("LEFT", h.text, "RIGHT", 2, 0) end
            h.arrow:Hide()
            h:SetScript("OnClick", function() click(); onSort(col.key) end)
            h:SetScript("OnEnter", function() T.Color(h.text, "text") end)
            h:SetScript("OnLeave", function() T.Color(h.text, h.on and "text" or "faint") end)
        end
        box.heads[i] = h
    end
    -- key: sorted by that column; nil: by none of them
    function box:ShowSort(key, down)
        for i, col in ipairs(cols) do
            local h = self.heads[i]
            if h.arrow then
                h.on = col.key == key
                h.arrow:SetShown(h.on)
                h.arrow:SetGlyph(down and "down" or "up")
                T.Color(h.text, h.on and "text" or "faint")
            end
        end
    end
    local line = T.Line(box, 0.30)
    line:SetPoint("TOPLEFT", 1, -28); line:SetPoint("TOPRIGHT", -1, -28)
    box.list = T.List(box, rowHeight, make, fill, true)
    box.list:SetPoint("TOPLEFT", 0, -29); box.list:SetPoint("BOTTOMRIGHT")
    box.empty = T.Empty(box.list)
    return box
end

-- One text of a table row, under its heading
function T.Cell(row, col, style, colour)
    local fs = T.Text(row, style or "sub", colour or "dim", col.justify)
    fs:SetPoint("LEFT", col.x - 1, 0)
    if col.width then fs:SetWidth(col.width) else fs:SetPoint("RIGHT", -15, 0) end
    return fs
end

-- What an empty list says: a glyph, a short title and one sentence
function T.Empty(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(340, 100)
    f:SetPoint("CENTER")
    f.glyph = T.Glyph(f, "inbox", 28, "line")
    f.glyph:SetPoint("TOP")
    f.head = T.Text(f, "head", "text", "CENTER")
    f.head:SetPoint("TOP", 0, -38)
    f.line = T.Wrap(T.Text(f, "sub", "dim", "CENTER"), 330, 2)
    f.line:SetPoint("TOP", 0, -60)
    function f:Say(head, line)
        self:SetShown(head ~= nil)
        self.head:SetText(head or ""); self.line:SetText(line or "")
    end
    f:Hide()
    return f
end

-- A chosen row: the accent, fading to the right, and a bar at its left
function T.Chosen(row)
    row.wash = T.Fill(row, "BACKGROUND", "accent", 1, 0)
    row.wash:SetPoint("TOPLEFT", 2, -1); row.wash:SetPoint("BOTTOMRIGHT", -2, 1)
    row.mark = T.Fill(row, "ARTWORK", "accent", 1)
    row.mark:SetPoint("TOPLEFT", 2, -1); row.mark:SetPoint("BOTTOMLEFT", 2, 1)
    row.mark:SetWidth(2)
    T.OnAccent(function(r, g, b)
        gradient(row.wash, "HORIZONTAL", { r, g, b }, 0.18, { r, g, b }, 0)
        row.mark:SetVertexColor(r, g, b, 1)
    end)
    function row:SetChosen(v) self.wash:SetShown(v); self.mark:SetShown(v) end
    row:SetChosen(false)
end

-- Bar texture: the one EllesmereUI Damage Meters is set to (read only, from
-- the globals it publishes), so our bars look like its bars.
function T.GetBarTexture()
    local db, tex = _G._EDM_DB, _G._EDM_BarTextures
    if type(db) == "table" and type(db.profile) == "table" and type(db.profile.dm) == "table"
            and type(tex) == "table" and T.HasEUI() and EllesmereUI.ResolveTexturePath then
        local key = db.profile.dm.barTexture
        if type(key) == "string" and key ~= "none" then
            local ok, path = pcall(EllesmereUI.ResolveTexturePath, tex, key, nil)
            if ok and type(path) == "string" and path ~= "" then return path end
        end
    end
    return WHITE
end

-- A bar with words on it. Its values may be secret: they only go into setters.
function T.Bar(parent, height, colour, label)
    local s = CreateFrame("StatusBar", nil, parent)
    s:SetHeight(height)
    s:SetStatusBarTexture(T.GetBarTexture())
    s.colour = colour
    bars[#bars + 1] = s
    s:SetMinMaxValues(0, 1)
    s:SetValue(0)
    s:SetStatusBarColor(T.C[colour][1], T.C[colour][2], T.C[colour][3], 0.45)
    T.Fill(s, "BACKGROUND", "well", 0.85):SetAllPoints()
    s.left = T.Text(s, "sub", "text")
    s.left:SetPoint("LEFT", 8, 0)
    s.left:SetText(label)
    s.right = T.Text(s, "strong", "text", "RIGHT")
    s.right:SetPoint("RIGHT", -8, 0)
    return s
end

-- The light behind a row under the mouse; also counts its buttons
function T.Hover(row, ...)
    row.light = T.Fill(row, "BACKGROUND", "text", 1, 1)
    row.light:SetAllPoints()
    row.light:SetAlpha(0)
    row.light._epA = 0
    for _, f in ipairs({ row, ... }) do
        f:HookScript("OnEnter", function() fade(row.light, 0.045) end)
        f:HookScript("OnLeave", function() fade(row.light, 0) end)
    end
end

-- A page taller than its window. Build in .body, then call SetTall(height)
function T.Scroll(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    sf.body = CreateFrame("Frame", nil, sf)
    sf.body:SetSize(100, 100)
    sf:SetScrollChild(sf.body)
    local sb = scrollBar(parent)
    sb:SetPoint("TOPLEFT", sf, "TOPRIGHT", 6, 0)
    sb:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 6, 0)
    sb:SetScript("OnValueChanged", function(_, v) sf:SetVerticalScroll(v) end)
    function sf:SetTall(h)
        self.body:SetSize(self:GetWidth(), h)
        if self.UpdateScrollChildRect then self:UpdateScrollChildRect() end
        self:SetOver(h - self:GetHeight())
    end
    function sf:SetOver(over)              -- how much of it is out of sight
        over = max(0, over)
        sb:SetMinMaxValues(0, over)
        sb:SetShown(over > 0)
        self.over = over
    end
    function sf:To(v) sb:SetValue(max(0, min(self.over or 0, v))) end
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(_, d)
        local from = sb:GetValue()
        local to = max(0, min(sf.over or 0, (sf.to or from) - d * 60))
        sf.to = to
        T.Move(sf, 0.18, function(p) sb:SetValue(from + (to - from) * p); if p >= 1 then sf.to = nil end end)
    end)
    return sf
end

-------------------------------------------------------------------------------
--  Windows
-------------------------------------------------------------------------------
function T.SavePosition(frame, store)
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if not point then return end
    store.pos = { point = point, relPoint = relPoint, x = floor(x + 0.5), y = floor(y + 0.5) }
end

function T.ApplyPosition(frame, store, defPoint, defX, defY)
    frame:ClearAllPoints()
    local p = store and store.pos
    if p and p.point then
        frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        frame:SetPoint(defPoint or "CENTER", UIParent, defPoint or "CENTER", defX or 0, defY or 0)
    end
end

local function unlockMode()
    if not (T.HasEUI() and EllesmereUI.IsUnlockModeActive) then return false end
    local ok, active = pcall(EllesmereUI.IsUnlockModeActive, EllesmereUI)
    return ok and active
end

-- Has the player chosen Custom Color for windows like ours?
local function customColour()
    local S = T.skin
    if not (S and S.Shell and S.GetStyle) then return false end
    if S.IsEnabled and not ask(S.IsEnabled) then return false end
    return ask(S.GetStyle) == "modern"
end

-- Our metal, or the player's own colour painted by EllesmereUI. S.Shell fades
-- every texture on the frame it gets, so it gets an empty one behind the rest.
local function paintWindow(w)
    if glass and not w.shelled then
        w.shelled = pcall(T.skin.Shell, w.shell, { noTopBar = true, noBorder = true })
    end
    local shell = glass and w.shelled or false
    local a = E.P.windowAlpha
    w.shell:SetShown(shell)
    w.shell:SetAlpha(a)
    w.metal:SetShown(not shell)
    gradient(w.back, "VERTICAL", T.C.top, a, T.C.bottom, a)
end

-- Escape hides this named frame
function T.CloseOnEscape(frame, name, opts)
    if not (T.HasEUI() and EllesmereUI.RegisterEscapeClose and pcall(EllesmereUI.RegisterEscapeClose, frame, opts)) then
        tinsert(UISpecialFrames, name)
    end
end

-- opts: name, width, height, store (.pos), strata, defPoint/defX/defY, corner
-- (size of the corner pieces), escape, isLocked(). Build in .body.
function T.Window(opts)
    local w = CreateFrame("Frame", opts.name, UIParent)
    w:SetSize(opts.width, opts.height)
    w:SetFrameStrata(opts.strata or "MEDIUM")
    w:SetFrameLevel(5)
    w:SetToplevel(true)
    w:SetClampedToScreen(true)
    w:EnableMouse(true)
    w:SetScale(E.P.scale or 1)
    w:Hide()

    local function layer(level)
        local f = CreateFrame("Frame", nil, w)
        f:SetAllPoints()
        f:SetFrameLevel(w:GetFrameLevel() + level)
        return f
    end
    T.Slice(layer(-1), "shadow", 26, 0.47, "BACKGROUND", -8, 18):SetColor({ 0, 0, 0 }, 0.7)
    w.metal, w.shell = layer(0), layer(0)
    w.shell:Hide()
    w.back = T.Fill(w.metal, "BACKGROUND", "bottom", 1, -7)
    w.back:SetAllPoints()
    local grain = w.metal:CreateTexture(nil, "BACKGROUND", nil, -6)
    grain:SetTexture(MEDIA .. "grain", "REPEAT", "REPEAT")
    grain:SetHorizTile(true); grain:SetVertTile(true)
    grain:SetAllPoints()
    T.Color(grain, "line", 0.045)
    w.body = layer(1)
    w.body:SetScript("OnShow", T.Rewrite)

    -- a dark line, a light line, and the corners
    local top = layer(12)
    for _, l in ipairs({ { 1, "well", 1 }, { 0, "line", 0.55 } }) do
        local o = l[1]
        local function side(a, b, vertical)
            local t = T.Fill(top, "BORDER", l[2], l[3], o)
            local function pin(p)
                t:SetPoint(p, w, p, p:find("LEFT") and -o or o, p:find("TOP") and o or -o)
            end
            pin(a); pin(b)
            if vertical then t:SetWidth(1) else t:SetHeight(1) end
        end
        side("TOPLEFT", "TOPRIGHT"); side("BOTTOMLEFT", "BOTTOMRIGHT")
        side("TOPLEFT", "BOTTOMLEFT", true); side("TOPRIGHT", "BOTTOMRIGHT", true)
    end
    local cs = opts.corner or 28
    for p, c in pairs({ TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 }, BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } }) do
        local t = T.Art(top, "corner", cs, cs, "ARTWORK", 1)
        t:SetTexCoord(c[1], c[2], c[3], c[4])
        t:SetPoint(p)
        T.Color(t, "corner", 0.8)
    end

    -- Dragging stops while EllesmereUI's Unlock Mode owns the positions
    w:SetMovable(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function()
        if unlockMode() or (opts.isLocked and opts.isLocked()) then return end
        w.moving = true
        w:StartMoving()
    end)
    w:SetScript("OnDragStop", function()
        if not w.moving then return end
        w.moving = nil
        w:StopMovingOrSizing()
        if opts.store then T.SavePosition(w, opts.store) end
    end)
    T.ApplyPosition(w, opts.store, opts.defPoint, opts.defX, opts.defY)

    if opts.escape then T.CloseOnEscape(w, opts.name) end
    shells[#shells + 1] = w
    paintWindow(w)
    return w
end

-- The accent's light lying on a line
function T.Glow(parent, line, width, x)
    local g = T.Art(parent, "glow", width, 34, "BACKGROUND", 3)
    g:SetPoint("BOTTOM", line, "TOPLEFT", x, 0)
    local bright = T.Art(parent, "glow", width, 2, "ARTWORK", 3)
    bright:SetPoint("CENTER", line, "LEFT", x, 0)
    T.OnAccent(function(r, gg, b)
        g:SetVertexColor(r, gg, b, 0.20)
        bright:SetVertexColor(r, gg, b, 0.95)
    end)
end

-- The inside of a large window: a side column with the logo and the pages, a
-- header, and room for the page. pages: { { key, name, glyph, what it is for }, ... }
-- onOpen(key) shows the page's content; build it in .page. .side is the column.
T.SIDE, T.HEAD = 184, 78
T.NAME = "|cffe0484cEasy|rPvP"
-- An entry with a run function is no page: it does that instead of opening one.
function T.Book(parent, pages, onOpen, onClose)
    local b = CreateFrame("Frame", nil, parent)
    b:SetAllPoints()
    local side = CreateFrame("Frame", nil, b)
    side:SetPoint("TOPLEFT"); side:SetPoint("BOTTOMLEFT")
    side:SetWidth(T.SIDE)
    T.Fill(side, "BACKGROUND", "side", 0.62, -2):SetAllPoints()
    local edgeLine = T.Fill(side, "BORDER", "line", 0.28)
    edgeLine:SetWidth(1)
    edgeLine:SetPoint("TOPRIGHT"); edgeLine:SetPoint("BOTTOMRIGHT")
    local logo = T.Art(side, "emblem", 48, 48)       -- EasyPvP's own logo, in its own colours
    logo:SetPoint("TOPLEFT", 14, -16)
    local word = T.Text(side, "title")
    word:SetPoint("LEFT", logo, "RIGHT", 10, 0)
    word:SetText(T.NAME)
    b.side, b.nav = side, {}

    local head = CreateFrame("Frame", nil, b)
    head:SetPoint("TOPLEFT", T.SIDE, 0); head:SetPoint("TOPRIGHT")
    head:SetHeight(T.HEAD)
    b.head = head
    b.title = T.Text(head, "title")
    b.title:SetPoint("TOPLEFT", T.PAD, -17)
    b.sub = T.Text(head, "sub", "dim")
    b.sub:SetPoint("TOPLEFT", T.PAD, -46)
    local line = T.Line(head, 0.34)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    T.Glow(head, line, 300, 120)
    b.close = T.IconButton(head, "close", 30, onClose, nil, "red")
    b.close:SetPoint("TOPRIGHT", -16, -20)

    b.page = CreateFrame("Frame", nil, b)
    b.page:SetPoint("TOPLEFT", T.SIDE + T.PAD, -T.HEAD - 20)
    b.page:SetPoint("BOTTOMRIGHT", -T.PAD, T.PAD)

    local function navButton(i, d)
        local n = CreateFrame("Button", nil, side)
        n:SetPoint("TOPLEFT", 1, -T.HEAD - 14 - (i - 1) * 42)
        n:SetPoint("TOPRIGHT", -1, -T.HEAD - 14 - (i - 1) * 42)
        n:SetHeight(40)
        n.wash = T.Fill(n, "BACKGROUND", "accent", 1, 1)
        n.wash:SetAllPoints()
        n.bar = T.Fill(n, "ARTWORK", "accent", 1)
        n.bar:SetPoint("TOPLEFT"); n.bar:SetPoint("BOTTOMLEFT")
        n.bar:SetWidth(3)
        n.glyph = T.Glyph(n, d[3], 18, "dim")
        n.glyph:SetPoint("LEFT", 22, 0)
        n.text = T.Text(n, "body", "dim")
        n.text:SetPoint("LEFT", 52, 0)
        n.text:SetText(d[2])
        n.count = T.Text(n, "strong", "text", "RIGHT")
        n.count:SetPoint("RIGHT", -16, 0)
        T.Hover(n)
        function n:Paint()
            local on = b.key == d[1]
            self.wash:SetShown(on); self.bar:SetShown(on)
            T.Color(self.text, on and "text" or "dim")
            if on then self.glyph:SetVertexColor(T.GetAccent()) else T.Color(self.glyph, "dim") end
        end
        T.OnAccent(function(r, g, bb)
            gradient(n.wash, "HORIZONTAL", { r, g, bb }, 0.20, { r, g, bb }, 0)
            n.bar:SetVertexColor(r, g, bb, 1)
            n:Paint()
        end)
        n:SetScript("OnClick", function() click(); if d.run then d.run() else b:Open(d[1]) end end)
        b.nav[d[1]] = n
    end
    for i, d in ipairs(pages) do navButton(i, d) end

    function b:Open(key)
        local moved = self.key ~= key
        self.key = key
        for _, d in ipairs(pages) do
            self.nav[d[1]]:Paint()
            if d[1] == key then self.title:SetText(d[2]); self.sub:SetText(d[4]) end
        end
        if moved and self:IsVisible() then
            T.Move(self, 0.16, function(a) self.page:SetAlpha(a) end)
        end
        onOpen(key)
        T.Rewrite()
    end
    return b
end

-- "Are you sure": one small window, used by E.Confirm
local asked
function T.Confirm(title, line, yes, onYes)
    if not asked then
        asked = T.Window({ name = "EasyPvP_Confirm", width = 380, height = 148, strata = "DIALOG", defY = 120, corner = 20, escape = true })
        local f = asked.body
        local g = T.Art(f, "emblem", 38, 38)
        g:SetPoint("TOPLEFT", 15, -16)
        asked.title = T.Text(f, "head")
        asked.title:SetPoint("TOPLEFT", 64, -18)
        asked.title:SetWidth(296)
        asked.line = T.Wrap(T.Text(f, "sub", "dim"), 294, 2)
        asked.line:SetPoint("TOPLEFT", 64, -40)
        asked.no = T.Button(f, "Cancel", 80, 30, function() asked:Hide() end, "quiet")
        asked.no:SetPoint("BOTTOMRIGHT", -18, 18)
        asked.yes = T.Button(f, "", nil, 30, function() asked:Hide(); asked.go() end, "gold")
        asked.yes:SetPoint("RIGHT", asked.no, "LEFT", -6, 0)
    end
    asked.title:SetText(title)
    asked.line:SetText(line)
    asked.yes:SetLabel(yes)
    asked.go = onYes
    asked:Show()
    asked:Raise()
end

-- Another theme: new values in the same tables, then everything painted with one
-- of them is painted again. What is faded in or out stays so.
local themed = "brown"
local function useTheme()
    local name = THEMES[E.P.theme] and E.P.theme or "brown"
    if name == themed then return false end
    themed = name
    for key, h in pairs(THEMES[name]) do
        local c, new = T.C[key], hex(h)
        c[1], c[2], c[3] = new[1], new[2], new[3]
        T.H[key] = code(c)
    end
    for obj, p in pairs(painted) do
        if obj.SetColor then obj:SetColor(p[1], p[2])
        else
            T.Color(obj, p[1], p[2])
            if obj._epA then obj:SetAlpha(obj._epA) end    -- a new colour also resets the alpha
        end
    end
    return true
end

function T.RefreshLooks()
    if not E.P then return end
    local was = glass
    glass = customColour()
    if glass ~= was then
        for region, p in pairs(painted) do
            if GLASS[p[1]] then (region.SetColor or T.Color)(region, p[1], p[2]) end
        end
    end
    local other = useTheme()
    for _, w in ipairs(shells) do paintWindow(w) end
    local r, g, b = T.GetAccent()
    for _, fn in ipairs(accentHooks) do pcall(fn, r, g, b) end
    local tex = T.GetBarTexture()
    for _, s in ipairs(bars) do
        local c = T.C[s.colour]
        s:SetStatusBarTexture(tex)
        s:SetStatusBarColor(c[1], c[2], c[3], 0.45)
    end
    if other then E.Fire("LOOKS_CHANGED") end         -- texts with a colour inside are written again
end

-- Fonts load a little after login, and until then text can stay blank or be
-- measured wrong: set them again, words included.
function T.RefreshFonts()
    for _, fs in ipairs(strings) do
        applyFont(fs)
        if fs.GetText and not fs.HasFocus then
            local t = fs:GetText()
            if t ~= nil and not E.IsSecret(t) and t ~= "" then fs:SetText(""); fs:SetText(t) end
        end
    end
    for _, b in ipairs(fitted) do b:Fit() end
end

function T.Rescale()
    for _, w in ipairs(shells) do w:SetScale(E.P.scale or 1) end
end

-------------------------------------------------------------------------------
--  EllesmereUI integration
-------------------------------------------------------------------------------
-- Unlock Mode movers: registered once, out of combat.
local pendingMovers = {}
function T.RegisterMover(key, label, getFrame, store, apply, isHidden)
    pendingMovers[#pendingMovers + 1] = {
        key = key, label = label, getFrame = getFrame, store = store, apply = apply, isHidden = isHidden,
    }
end

local function FlushMovers()
    if not (T.HasEUI() and EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement) then return end
    if #pendingMovers == 0 then return end
    local elements = {}
    for i, m in ipairs(pendingMovers) do
        elements[#elements + 1] = EllesmereUI.MakeUnlockElement({
            key = m.key, label = m.label, group = "EasyPvP", order = i,
            getFrame = m.getFrame,
            getSize = function() local f = m.getFrame(); if f then return f:GetSize() end return 1, 1 end,
            savePos = function(_, point, relPoint, x, y)
                m.store().pos = { point = point, relPoint = relPoint, x = x, y = y }
                m.apply()
            end,
            loadPos = function() return m.store().pos end,
            clearPos = function() m.store().pos = nil end,
            applyPos = function() m.apply() end,
            isHidden = m.isHidden,
            noSpecLayout = true,
        })
    end
    pendingMovers = {}
    pcall(EllesmereUI.RegisterUnlockElements, EllesmereUI, elements, "EasyPvP")
end

E.On("DB_READY", T.RefreshLooks)

E.On("LOGIN", function()
    if T.HasEUI() then
        if EllesmereUI.RegisterSkin then
            pcall(EllesmereUI.RegisterSkin, "EasyPvP", function(S)
                T.skin = S
                if S.OnLooksChanged then pcall(S.OnLooksChanged, T.RefreshLooks) end
                T.RefreshLooks()
            end)
        end
        -- also runs when skinning is switched off for EasyPvP
        if EllesmereUI.RegAccent then
            pcall(EllesmereUI.RegAccent, { type = "callback", fn = function() T.RefreshLooks() end })
        end
        -- fonts, the bar texture and the background style have no signal of their own
        if EllesmereUI.RegisterOnHide then
            pcall(EllesmereUI.RegisterOnHide, EllesmereUI, function() T.RefreshLooks(); T.RefreshFonts() end)
        end
    end
    -- Movers are registered after every module queued theirs.
    C_Timer.After(1, function() E.RunOutOfCombat(FlushMovers) end)
    for _, s in ipairs({ 1, 4, 12 }) do
        C_Timer.After(s, function() T.RefreshLooks(); T.RefreshFonts() end)
    end
end)
