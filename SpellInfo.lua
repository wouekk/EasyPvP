-------------------------------------------------------------------------------
--  EasyPvP / SpellInfo.lua
--  What a spell is, for tooltips and the Timeline: its school (Physical,
--  Holy, Fire, Nature, Frost, Shadow, Arcane) and, for loss-of-control
--  effects, what it does to you (Stun, Fear, Root, Silence, ...).
--  Vanilla base-rank ids; other ranks match by name. Pure data + lookups.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E

local S = {}
E.SpellInfo = S

local pairs, ipairs, type, pcall, lower = pairs, ipairs, type, pcall, string.lower

S.SCHOOL_COLOR = {
    Physical = "ffff80", Holy = "ffe680", Fire = "ff8000", Nature = "4dff4d",
    Frost = "80ffff", Shadow = "b380ff", Arcane = "ff80ff",
}
local MASK = { [1] = "Physical", [2] = "Holy", [4] = "Fire", [8] = "Nature", [16] = "Frost", [32] = "Shadow", [64] = "Arcane" }

function S.SchoolFromMask(mask)
    if type(mask) ~= "number" then return nil end
    if MASK[mask] then return MASK[mask] end
    local parts = {}
    for bit, n in pairs(MASK) do
        if mask % (bit * 2) >= bit then parts[#parts + 1] = n end
    end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, "/") or nil
end

-- What each class's PvP trinket (Insignia) removes. Rogue checked on Forever;
-- the rest are the vanilla effects. It gives no immunity afterwards.
S.TRINKET = {
    WARRIOR = { STUN = true, ROOT = true, SLOW = true },
    HUNTER = { STUN = true, ROOT = true, SLOW = true },
    SHAMAN = { STUN = true, ROOT = true, SLOW = true },
    PRIEST = { FEAR = true, STUN = true, POLY = true },
    PALADIN = { FEAR = true, STUN = true, POLY = true },
    DRUID = { CHARM = true, FEAR = true, STUN = true },
    MAGE = { FEAR = true, POLY = true, SLOW = true },
    ROGUE = { CHARM = true, FEAR = true, POLY = true },
    WARLOCK = { CHARM = true, FEAR = true, POLY = true },
}

function S.TrinketRemoves(class, ctrl)
    local t = class and S.TRINKET[class]
    return (t and ctrl and t[ctrl]) or false
end

-- Loss of control: label, what it means, colour
S.CONTROL = {
    STUN = { "Stun", "Can't move or act.", "ff4d4d" },
    INCAP = { "Incapacitate", "Can't move or act; any damage breaks it.", "ff9933" },
    POLY = { "Polymorph", "Can't act, heals quickly; damage breaks it. Shapeshifted players are immune.", "ff80ff" },
    DISORIENT = { "Disorient", "Can't act; damage breaks it.", "ff9933" },
    FEAR = { "Fear", "Run in fear; damage can break it. Berserker Rage, Fear Ward and Tremor Totem stop it; Will of the Forsaken removes it.", "b380ff" },
    HORROR = { "Horror", "Run in horror for 3 s; can't be prevented by fear immunity.", "b380ff" },
    CHARM = { "Charm", "Controlled by the enemy.", "b380ff" },
    SLEEP = { "Sleep", "Can't act; damage breaks it.", "ff9933" },
    ROOT = { "Root", "Can't move, but can still cast and attack. Blink, Escape Artist and shapeshifts break it.", "80ffff" },
    SILENCE = { "Silence", "Can't cast spells.", "99ccff" },
    INTERRUPT = { "Interrupt", "Stops the cast and locks that school of magic for a few seconds.", "99ccff" },
    SLOW = { "Slow", "Moves slower.", "80ffff" },
    DISARM = { "Disarm", "Weapon removed: no melee damage.", "ffcc4d" },
    FORM = { "Shapeshift", "Immune to Polymorph.", "ffd700" },
    IMMUNE = { "Immunity", "Immune: your spells or attacks fail.", "ffd700" },
}

local DATA = {
    -- id = { school, control }
    -- Mage
    [118] = { "Arcane", "POLY" }, [28272] = { "Arcane", "POLY" }, [28271] = { "Arcane", "POLY" },
    [122] = { "Frost", "ROOT" }, [12494] = { "Frost", "ROOT" }, [116] = { "Frost", "SLOW" }, [120] = { "Frost", "SLOW" },
    [6136] = { "Frost", "SLOW" }, [2139] = { "Arcane", "INTERRUPT" }, [18469] = { "Arcane", "SILENCE" },
    [12355] = { "Fire", "STUN" }, [11113] = { "Fire", "SLOW" }, [133] = { "Fire" }, [2136] = { "Fire" }, [11366] = { "Fire" },
    [2948] = { "Fire" }, [2120] = { "Fire" }, [5143] = { "Arcane" }, [1449] = { "Arcane" }, [1953] = { "Arcane" },
    [11958] = { "Frost", "IMMUNE" }, [1463] = { "Arcane" }, [11426] = { "Frost" }, [543] = { "Fire" }, [6143] = { "Frost" },
    [10] = { "Frost" }, [12051] = { "Arcane" }, [11129] = { "Fire" },
    -- Warrior
    [100] = { "Physical", "STUN" }, [7922] = { "Physical", "STUN" }, [20252] = { "Physical", "STUN" }, [20253] = { "Physical", "STUN" },
    [12809] = { "Physical", "STUN" }, [5530] = { "Physical", "STUN" }, [5246] = { "Physical", "FEAR" }, [1715] = { "Physical", "SLOW" },
    [23694] = { "Physical", "ROOT" }, [12323] = { "Physical", "SLOW" }, [6343] = { "Physical" }, [676] = { "Physical", "DISARM" },
    [6552] = { "Physical", "INTERRUPT" }, [72] = { "Physical", "INTERRUPT" }, [18498] = { "Physical", "SILENCE" },
    [12294] = { "Physical" }, [7384] = { "Physical" }, [772] = { "Physical" }, [78] = { "Physical" }, [1464] = { "Physical" },
    [871] = { "Physical" }, [18499] = { "Physical" }, [20230] = { "Physical" },
    -- Rogue
    [408] = { "Physical", "STUN" }, [1833] = { "Physical", "STUN" }, [1776] = { "Physical", "INCAP" }, [6770] = { "Physical", "INCAP" },
    [2094] = { "Nature", "DISORIENT" }, [1766] = { "Physical", "INTERRUPT" }, [18425] = { "Physical", "SILENCE" },
    [3408] = { "Nature", "SLOW" }, [3409] = { "Nature", "SLOW" }, [2818] = { "Nature" }, [8679] = { "Nature" }, [703] = { "Physical" },
    [1943] = { "Physical" }, [53] = { "Physical" }, [1752] = { "Physical" }, [2098] = { "Physical" }, [8647] = { "Physical" },
    [5277] = { "Physical" }, [1856] = { "Physical" }, [14183] = { "Physical" }, [14177] = { "Physical" },
    -- Priest
    [8122] = { "Shadow", "FEAR" }, [15487] = { "Shadow", "SILENCE" }, [605] = { "Shadow", "CHARM" }, [15269] = { "Shadow", "STUN" },
    [15407] = { "Shadow", "SLOW" }, [589] = { "Shadow" }, [8092] = { "Shadow" }, [2944] = { "Shadow" }, [8129] = { "Shadow" },
    [585] = { "Holy" }, [14914] = { "Holy" }, [17] = { "Holy" }, [139] = { "Holy" }, [2050] = { "Holy" }, [2054] = { "Holy" },
    [2060] = { "Holy" }, [2061] = { "Holy" }, [596] = { "Holy" }, [527] = { "Holy" }, [6346] = { "Holy" }, [586] = { "Shadow" },
    [13908] = { "Holy" }, [10060] = { "Holy" }, [15286] = { "Shadow" }, [9484] = { "Holy", "INCAP" },
    -- Warlock
    [5782] = { "Shadow", "FEAR" }, [5484] = { "Shadow", "FEAR" }, [6789] = { "Shadow", "HORROR" }, [6358] = { "Shadow", "INCAP" },
    [19244] = { "Shadow", "INTERRUPT" }, [24259] = { "Shadow", "SILENCE" }, [18223] = { "Shadow", "SLOW" }, [18093] = { "Fire", "STUN" },
    [686] = { "Shadow" }, [172] = { "Shadow" }, [980] = { "Shadow" }, [689] = { "Shadow" }, [1120] = { "Shadow" },
    [348] = { "Fire" }, [5676] = { "Fire" }, [6353] = { "Fire" }, [17962] = { "Fire" }, [1949] = { "Fire" }, [6229] = { "Shadow" },
    [702] = { "Shadow" }, [1714] = { "Shadow" }, [17877] = { "Shadow" }, [18265] = { "Shadow" }, [710] = { "Shadow" },
    -- Paladin
    [853] = { "Holy", "STUN" }, [20066] = { "Holy", "INCAP" }, [20170] = { "Holy", "STUN" }, [642] = { "Holy", "IMMUNE" },
    [1020] = { "Holy", "IMMUNE" }, [498] = { "Holy", "IMMUNE" }, [5573] = { "Holy", "IMMUNE" }, [1022] = { "Holy", "IMMUNE" }, [5599] = { "Holy", "IMMUNE" }, [10278] = { "Holy", "IMMUNE" }, [1044] = { "Holy" },
    [635] = { "Holy" }, [19750] = { "Holy" }, [633] = { "Holy" }, [879] = { "Holy" }, [24275] = { "Holy" }, [26573] = { "Holy" },
    [20271] = { "Holy" }, [20424] = { "Holy" }, [20966] = { "Holy" }, [20467] = { "Holy" }, [20187] = { "Holy" },
    [21084] = { "Holy" }, [25742] = { "Holy" }, [20164] = { "Holy" }, [20184] = { "Holy" }, [2812] = { "Holy" },
    -- Shaman
    [8042] = { "Nature", "INTERRUPT" }, [8056] = { "Frost", "SLOW" }, [2484] = { "Nature", "SLOW" }, [3600] = { "Nature", "SLOW" },
    [8050] = { "Fire" }, [403] = { "Nature" }, [421] = { "Nature" }, [331] = { "Nature" }, [8004] = { "Nature" }, [1064] = { "Nature" },
    [8177] = { "Nature" }, [8178] = { "Nature", "IMMUNE" }, [8143] = { "Nature" }, [17364] = { "Nature" }, [8034] = { "Frost" },
    [8024] = { "Fire" }, [26545] = { "Nature" }, [324] = { "Nature" }, [2645] = { "Nature", "FORM" }, [16188] = { "Nature" },
    -- Druid
    [339] = { "Nature", "ROOT" }, [19975] = { "Nature", "ROOT" }, [16689] = { "Nature" }, [2637] = { "Nature", "SLEEP" },
    [5211] = { "Physical", "STUN" }, [9005] = { "Physical", "STUN" }, [16979] = { "Physical", "INTERRUPT" }, [19675] = { "Physical", "ROOT" },
    [8921] = { "Arcane" }, [2912] = { "Arcane" }, [5176] = { "Nature" }, [5570] = { "Nature" }, [5185] = { "Nature" },
    [8936] = { "Nature" }, [774] = { "Nature" }, [22812] = { "Nature" }, [29166] = { "Nature" }, [17116] = { "Nature" },
    [1079] = { "Physical" }, [1822] = { "Physical" }, [5221] = { "Physical" }, [6807] = { "Physical" }, [779] = { "Physical" },
    [5487] = { "Physical", "FORM" }, [9634] = { "Physical", "FORM" }, [768] = { "Physical", "FORM" }, [783] = { "Physical", "FORM" },
    [24858] = { "Physical", "FORM" }, [770] = { "Nature" }, [1066] = { "Physical", "FORM" },
    -- Hunter
    [19503] = { "Physical", "DISORIENT" }, [1499] = { "Frost", "INCAP" }, [3355] = { "Frost", "INCAP" }, [19386] = { "Nature", "SLEEP" },
    [24131] = { "Nature" }, [5116] = { "Physical", "SLOW" }, [2974] = { "Physical", "SLOW" }, [19306] = { "Physical", "ROOT" },
    [19185] = { "Nature", "ROOT" }, [13809] = { "Frost", "SLOW" }, [19577] = { "Physical", "STUN" }, [24394] = { "Physical", "STUN" },
    [1513] = { "Nature", "FEAR" }, [3044] = { "Arcane" }, [1978] = { "Nature" }, [3034] = { "Nature" }, [3043] = { "Nature" },
    [19434] = { "Physical" }, [2643] = { "Physical" }, [5384] = { "Physical" }, [781] = { "Physical" }, [19263] = { "Physical" },
    [13795] = { "Fire" }, [13813] = { "Fire" }, [1130] = { "Arcane" }, [75] = { "Physical" },
    -- Racials
    [20549] = { "Physical", "STUN" }, [7744] = { "Shadow" }, [20589] = { "Physical" }, [20594] = { "Nature" }, [20600] = { "Physical" },
    [56] = { "Physical", "STUN" }, [20580] = { "Physical" },
}

-- Buffs, heals, stances, traps and totems: never an attack on the target, so
-- casting one while an enemy is immune wastes nothing.
local HELPFUL = {
    -- Mage
    1953, 11958, 45438, 1463, 11426, 543, 6143, 12051, 11129, 12042, 12043, 168, 7302, 6117, 1459, 1008, 604, 130, 475,
    5504, 587, 759,
    -- Warrior
    871, 18499, 20230, 2565, 2687, 6673, 2457, 71, 2458, 1719, 12328, 12292,
    -- Rogue
    5277, 1856, 2983, 14185, 14177, 13750, 5171, 13877, 1784, 3408, 8679, 2823, 1725,
    -- Priest
    17, 139, 2050, 2054, 2060, 2061, 596, 527, 6346, 586, 13908, 10060, 588, 1243, 14752, 976, 552, 528, 15473, 14751, 1706,
    -- Warlock
    6229, 706, 687, 18708, 688, 697, 691, 712, 5697, 1454, 5784, 6201, 693, 19028, 755, 18788,
    -- Paladin
    642, 1020, 498, 5573, 1022, 5599, 10278, 1044, 635, 19750, 633, 21084, 20164, 19740, 19742, 20217, 1038, 6940, 25780,
    465, 7294, 19746, 19876, 19888, 19891, 4987, 1152, 20216, 20375, 20165, 20166,
    -- Shaman
    331, 8004, 1064, 8177, 8143, 324, 2645, 16188, 2484, 8024, 8017, 8033, 8232, 5394, 5675, 3599, 1535, 8190, 8181, 8184,
    8075, 8512, 526, 2870, 16166,
    -- Druid
    5185, 8936, 774, 22812, 29166, 17116, 16689, 5487, 9634, 768, 783, 24858, 1066, 1126, 467, 740, 5217, 1850, 5229, 5215,
    2782, 2893, 8946, 22842, 16864, 18562,
    -- Hunter
    5384, 781, 19263, 1499, 13809, 13795, 13813, 13165, 5118, 13159, 13163, 20043, 19506, 3045, 19574, 136, 883, 982, 6197,
    -- Racials, bandages, food and drink, trinkets
    7744, 20589, 20594, 20600, 20572, 26297, 20580, 42292, 5024, 746, 430, 433,
}

-- name -> entry (built on first use, so every rank matches)
local byName, helpfulID, helpfulName
local function BuildNames()
    local SpellName = E.Tracker and E.Tracker.SpellName
    if not SpellName then return end
    byName, helpfulID, helpfulName = {}, {}, {}
    for id, d in pairs(DATA) do
        local n = SpellName(id)
        if n and not byName[n] then byName[n] = d end
    end
    for _, id in ipairs(HELPFUL) do
        helpfulID[id] = true
        local n = SpellName(id)
        if n then helpfulName[n] = true end
    end
end

-- Fallback for spells not in the table: whole English words, in this order.
-- A trailing * lets the word go on ("frost*" also finds Frostbolt).
local KEYWORDS = {}
for _, k in ipairs({
    { "Frost", "frost* ice blizzard" },
    { "Fire", "fire* flame* immolat* scorch* pyro* hellfire" },
    { "Shadow", "shadow* curse drain corruption" },
    { "Arcane", "arcane moonfire starfire" },
    { "Holy", "holy judgement seal consecration exorcism smite heal" },
    { "Nature", "lightning nature poison* sting wrath thorns earth" },
    { "Physical", "melee attack strike shot slam rend rake rip claw bite" },
}) do
    for w in k[2]:gmatch("%S+") do
        local stem, open = w:match("^(%a+)(%*?)$")
        KEYWORDS[#KEYWORDS + 1] = { "%f[%a]" .. stem .. (open == "" and "%f[%A]" or ""), k[1] }
    end
end

-- Returns school, controlKey (both may be nil). schoolMask, when known
-- (death recap), wins over the tables.
function S.Get(id, name, schoolMask)
    local d = (type(id) == "number") and DATA[id] or nil
    if not d and name then
        if not byName then BuildNames() end
        d = byName and byName[name]
    end
    local school = S.SchoolFromMask(schoolMask) or (d and d[1])
    if not school and name then
        local l = lower(name)
        for _, k in ipairs(KEYWORDS) do
            if l:find(k[1]) then school = k[2]; break end
        end
    end
    return school, d and d[2]
end

-- true: an attack or control spell; false: a heal, buff, stance, trap or
-- totem; nil: unknown.
function S.IsHarmful(id, name)
    if not byName then BuildNames() end
    if (id and helpfulID and helpfulID[id]) or (name and helpfulName and helpfulName[name]) then return false end
    if (type(id) == "number" and DATA[id]) or (name and byName and byName[name]) then return true end
    local spell = (type(id) == "number" and id) or name
    if spell and C_Spell and C_Spell.IsSpellHarmful and C_Spell.IsSpellHelpful then
        local ok, bad = pcall(C_Spell.IsSpellHarmful, spell)
        local ok2, good = pcall(C_Spell.IsSpellHelpful, spell)
        if E.IsSecret and (E.IsSecret(bad) or E.IsSecret(good)) then return nil end
        if ok and bad == true then return true end
        if ok2 and good == true then return false end
    end
    return nil
end

-- Tooltip / label lines
function S.SchoolText(school)
    if not school then return nil end
    local c = S.SCHOOL_COLOR[school] or "ffffff"
    return "|cff" .. c .. school .. "|r" .. (school == "Physical" and "" or " magic")
end

-- class: whose PvP trinket the text is about (yours when left out)
function S.ControlLabel(ctrl, class)
    local c = ctrl and S.CONTROL[ctrl]
    if not c then return nil end
    local text = c[2]
    class = class or (E.DetectedClass and E.DetectedClass())
    if S.TrinketRemoves(class, ctrl) then text = text .. " Your PvP trinket removes it from you." end
    return "|cff" .. c[3] .. c[1] .. "|r", text
end
