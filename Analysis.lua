-------------------------------------------------------------------------------
--  EasyPvP / Analysis.lua
--  Post-fight analysis: reads a finished fight (its timeline, damage tables,
--  killing blow and enemy classes) and lists what could be done better, for
--  every class you play and every class you fight.
--  Pure Lua over saved data: no frames, no events, no protected calls.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E

local A = {}
E.Analysis = A

local pairs, ipairs, type, select, pcall, tostring = pairs, ipairs, type, select, pcall, tostring
local format, lower, tsort = string.format, string.lower, table.sort

-- Severity: shown in this order
A.SEV_ORDER = { bad = 1, warn = 2, tip = 3, good = 4 }
A.SEV_LABEL = { bad = "Mistake", warn = "Improve", tip = "Tip", good = "Good" }

-------------------------------------------------------------------------------
--  Spell data (vanilla base ranks; other ranks match by name)
-------------------------------------------------------------------------------
-- What you can stop a cast with, by class: real interrupts first, then stuns
-- and other control for the classes that have no interrupt
local INTERRUPTS = {
    MAGE = { 2139 }, ROGUE = { 1766 }, WARRIOR = { 6552, 72 }, SHAMAN = { 8042 },
    PRIEST = { 15487 }, PALADIN = { 853 }, DRUID = { 16979, 5211 }, HUNTER = { 19503 }, WARLOCK = { 6789 },
}

-- Enemy interrupts: how long they lock the school, in seconds
local LOCKOUTS = {
    [2139] = 10, [1766] = 5, [6552] = 4, [72] = 6, [8042] = 2, [19244] = 8, [16979] = 4,
}

-- Silences, as they show on you (debuffs)
local SILENCES = {
    [15487] = true, [18469] = true, [24259] = true, [18425] = true, [18498] = true,
}

-- Your defensives / escapes, by class (only the ones you know are suggested;
-- offensive cooldowns and mana spells do not belong here)
local DEFENSIVES = {
    MAGE = { 11958, 45438, 1953, 122, 1463, 11426, 543 },
    ROGUE = { 5277, 1856, 2983, 1776, 2094 },
    WARRIOR = { 5246, 871, 20230, 18499, 2565 },
    PRIEST = { 17, 8122, 586, 13908 },
    PALADIN = { 642, 498, 633, 1022, 853, 1044 },
    SHAMAN = { 8177, 2484, 331, 8056 },
    DRUID = { 5487, 22812, 339, 16689, 5185, 8936 },
    HUNTER = { 5384, 781, 19503, 13809, 1499, 5116 },
    WARLOCK = { 6789, 5782, 5484, 6229 },
}

-- Your slows / roots, by class (to stop someone escaping)
local SLOWS = {
    MAGE = { 116, 120, 122 }, WARRIOR = { 1715 }, ROGUE = { 3408 }, HUNTER = { 5116, 2974 },
    SHAMAN = { 8056, 2484 }, PRIEST = { 15407 }, WARLOCK = { 18223 },
    DRUID = { 339 },
}

-- What still works while one school is locked out, by your class
local ALT_SCHOOL = {
    MAGE = { Frost = "Frost is locked: use Fire Blast, Fireball or Arcane Explosion.",
        Fire = "Fire is locked: use Frostbolt, Frost Nova or Cone of Cold.",
        Arcane = "Arcane is locked: Frost Nova and Fire Blast still work." },
    PRIEST = { Holy = "Holy is locked (heals, Smite, Shield): use Shadow Word: Pain or Mind Blast.",
        Shadow = "Shadow is locked: heals and Power Word: Shield still work." },
    SHAMAN = { Nature = "Nature is locked (Lightning Bolt, heals, Earth Shock): Frost Shock and Flame Shock still work." },
    DRUID = { Nature = "Nature is locked: fight in Bear or Cat Form until it ends.",
        Arcane = "Arcane is locked: heals and roots still work." },
    WARLOCK = { Shadow = "Shadow is locked (Shadow Bolt, Fear, Death Coil): Immolate, Searing Pain and Conflagrate are Fire.",
        Fire = "Fire is locked: Shadow Bolt, Fear and Death Coil still work." },
    PALADIN = { Holy = "Holy is locked: keep meleeing and heal when it ends." },
    HUNTER = { Arcane = "Arcane is locked: Auto Shot, melee abilities and traps still work." },
}

local CASTER = { MAGE = true, PRIEST = true, SHAMAN = true, DRUID = true, WARLOCK = true, PALADIN = true }

-- Enemy casts worth interrupting
local HEALS = { 2050, 2054, 2060, 2061, 596, 635, 19750, 331, 8004, 1064, 5185, 8936 }
local CC_CASTS = { 118, 5782, 5484, 605, 2637, 339, 6358 }
local NUKES = { 11366, 19434, 8129, 6353, 686, 116, 133, 403, 421, 2912, 8092, 15407, 689 }

-- Enemy buffs that make your spells or attacks fail.
-- { seconds, what it blocks, advice (%d = seconds) }
--   all       everything                 physical  Physical attacks and abilities
--   dodge     nothing for certain: melee attacks miss more often (a tip only)
--   fear      fear, Sap, Gouge, Repentance   nextfear  the next fear only
--   poly      Polymorph                  move      roots and pure slows
--   nextspell the next spell aimed at them     bleed  bleeds, poisons, diseases
-- Ranks with their own duration are listed; by name alone the shortest is used.
local BUBBLE = "Divine Shield: immune to everything for %d s. Stop casting, back off, drink or bandage, and be ready to stop the heal that follows."
local DIVPROT = "Divine Protection: immune for %d s. Back off and wait it out instead of spending cooldowns."
local BOP = "Blessing of Protection: immune to physical attacks only, for %d s. Spells still work; melee kite or switch target."
local ICEBLOCK = "Ice Block: immune for %d s. Don't spend cooldowns. Get in position and be ready to stop their first cast after it."
local FORM = ": shapeshifted, so immune to Polymorph. "
local IMMUNITIES = {
    [642] = { 10, "all", BUBBLE }, [1020] = { 12, "all", BUBBLE },
    [498] = { 6, "all", DIVPROT }, [5573] = { 8, "all", DIVPROT },
    [1022] = { 6, "physical", BOP }, [5599] = { 8, "physical", BOP }, [10278] = { 10, "physical", BOP },
    [11958] = { 10, "all", ICEBLOCK }, [45438] = { 10, "all", ICEBLOCK },
    [19263] = { 10, "dodge", "Deterrence: dodges and parries more for %d s. Kite or switch target; spells still land." },
    [5277] = { 15, "dodge", "Evasion: dodges many melee attacks for %d s. Spells still land; melee kite or wait it out." },
    [18499] = { 10, "fear", "Berserker Rage: immune to fear and incapacitate for %d s. Slow and kite instead." },
    [6346] = { 180, "nextfear", "Fear Ward: stops the next fear. Bait it with a cheap fear or dispel it before your real one." },
    [8178] = { 10, "nextspell", "Grounding Totem: takes your next spell. Kill the totem (one hit) or bait it with a cheap instant before your key spell." },
    [1044] = { 10, "move", "Blessing of Freedom: immune to slows and roots for %d s. Dispel it or stun instead." },
    [20594] = { 8, "bleed", "Stoneform: immune to poison, disease and bleed effects for %d s. Put them back on after it ends." },
    [5487] = { 30, "poly", "Bear Form" .. FORM .. "Root or stun, or wait for them to shift out to heal." },
    [9634] = { 30, "poly", "Dire Bear Form" .. FORM .. "Root or stun, or wait for them to shift out to heal." },
    [768] = { 30, "poly", "Cat Form" .. FORM .. "Root or stun, or wait for them to shift out to heal." },
    [783] = { 30, "poly", "Travel Form" .. FORM .. "Slow or root them instead." },
    [1066] = { 30, "poly", "Aquatic Form" .. FORM .. "Slow or root them instead." },
    [24858] = { 30, "poly", "Moonkin Form" .. FORM .. "Root, stun or interrupt instead." },
    [2645] = { 30, "poly", "Ghost Wolf" .. FORM .. "Slow or stun them instead." },
}
-- Will of the Forsaken is not here: on Forever it only removes fear, charm and
-- sleep, and gives no immunity.

-- Your spells each kind of block is about (other ranks match by name)
local FEARS = { 5782, 5484, 8122, 5246, 1513 }
local INCAPS = { 6770, 1776, 20066 }
local PURE_SLOWS = { 339, 19975, 122, 1715, 2974, 5116, 12323, 18223, 19306, 19185, 23694 }
local BLEEDS = { 772, 703, 1943, 1822, 1079, 2094, 1978, 3034, 3043, 19386, 2944 }
-- Not aimed at one target, so Grounding Totem does not take them
local AREA = { 120, 122, 1449, 11113, 10, 2120, 8122, 5484, 1949, 5740, 26573, 2812, 5246, 6343, 16914, 1510 }
-- Ranged attacks can't be dodged
local RANGED = { 75, 19434, 2643, 19503, 5116, 3044, 5019 }

-- CC on you: what to do about it next time
local CC_TAKEN = {
    [118] = "Polymorph is a 1.5 s cast: break line of sight, or stun or interrupt the Mage.",
    [5782] = "Fear is a 1.5 s cast: break line of sight or interrupt it. Fear Ward, Tremor Totem and Berserker Rage stop it.",
    [5484] = "Howl of Terror hits everyone within 10 yd: step away from the Warlock while it casts.",
    [8122] = "Psychic Scream fears everyone within 8 yd: keep out of the Priest's melee range.",
    [5246] = "Intimidating Shout fears everyone within 8 yd: keep your distance from Warriors.",
    [6770] = "Sap only works out of combat: when Rogues are around, stay alert and keep moving.",
    [2094] = "Blind is a poison: Stoneform or a friend's poison cure removes it.",
    [1776] = "Gouge breaks on damage: a DoT on yourself or a pet hit frees you.",
    [1833] = "Cheap Shot opener: a Kidney Shot usually follows.",
    [408] = "Kidney Shot is their long stun: have a defensive or heal ready for right after it.",
    [853] = "Hammer of Justice has a 10 yd range: keep out of reach of Paladins when you need to cast.",
    [3355] = "Freezing Trap: Hunters drop it at their feet. Don't run into melee range of a Hunter who just stepped back.",
    [1499] = "Freezing Trap: Hunters drop it at their feet. Don't run into melee range of a Hunter who just stepped back.",
    [19503] = "Scatter Shot usually sets up Aimed Shot or a trap: be ready with a defensive or heal.",
    [2637] = "Hibernate only works on beasts and Druid forms: leave the form before the cast lands.",
    [6789] = "Death Coil is an instant 3 s horror: keep a defensive for right after it.",
    [6358] = "Seduction is cast by the Succubus: stun, kill or break line of sight from the pet.",
    [122] = "Frost Nova roots you, but you can still cast. Blink, Escape Artist, Blessing of Freedom or a shapeshift breaks it.",
    [339] = "Entangling Roots is a cast: interrupt it or break line of sight. You can still cast while rooted.",
    [605] = "Mind Control is a 3 s cast: interrupt it or break line of sight.",
    [20066] = "Repentance breaks on damage: a DoT on yourself frees you.",
    [19386] = "Wyvern Sting puts you to sleep and then deals damage: a friend's poison cure removes it.",
    [20253] = "Intercept stuns at range: keep moving so Warriors can't chain Intercept into Hamstring.",
    [7922] = "Charge stun: keep your distance and keep slows on Warriors.",
    [5211] = "Bash stuns from Bear Form: keep out of melee range of the Druid.",
    [9005] = "Pounce opener: stay in combat and watch for stealthed Druids.",
    [19577] = "Intimidation is the pet's stun: kill or control the pet.",
    [24394] = "Intimidation is the pet's stun: kill or control the pet.",
    [20549] = "War Stomp stuns everyone within 8 yd: keep out of a Tauren's melee range.",
}

-- Which PvP trinket effect frees you from it. Seduction is left to the classes
-- whose trinket removes both charm and fear.
local CC_TYPE = {
    [118] = "POLY", [5782] = "FEAR", [5484] = "FEAR", [8122] = "FEAR", [5246] = "FEAR",
    [1833] = "STUN", [408] = "STUN", [853] = "STUN", [20253] = "STUN", [7922] = "STUN", [5211] = "STUN", [9005] = "STUN",
    [19577] = "STUN", [24394] = "STUN", [20549] = "STUN", [122] = "ROOT", [339] = "ROOT", [605] = "CHARM", [6358] = "CHARM",
}

-- Racials that answer a CC on you
local RACIAL_FOR = {
    FEAR = 7744, ROOT = 20589, POISON = 20594,
}
local CC_GROUP = {
    [5782] = "FEAR", [5484] = "FEAR", [8122] = "FEAR", [5246] = "FEAR", [6358] = "FEAR",
    [122] = "ROOT", [339] = "ROOT", [2094] = "POISON",
}

-- One line on each enemy class
local MATCHUP = {
    WARRIOR = "Warriors need melee range: keep them slowed or rooted, kite, and save your escape for Charge and Intercept. Intimidating Shout fears within 8 yd.",
    ROGUE = "Rogues open from stealth with Cheap Shot, then Kidney Shot. Blind is a poison. AoE spells reveal them, and Vanish drops your target.",
    MAGE = "Mages Counterspell your casts and lock the school: fake a cast to bait it. Break line of sight from Polymorph, and back off when they Ice Block.",
    PRIEST = "Priests: stay out of the 8 yd Psychic Scream, interrupt Flash Heal and Greater Heal, and burst after Power Word: Shield breaks. Beware Mind Control near guards and ledges.",
    WARLOCK = "Warlocks: interrupt Fear and Shadow Bolt, dispel or outpace DoTs, and handle the pet (the Felhunter eats buffs, the Succubus seduces).",
    HUNTER = "Hunters want range: get inside their 8 yd dead zone or into melee, watch for Freezing Trap at their feet, and expect Aimed Shot after Scatter Shot. Feign Death drops your target.",
    SHAMAN = "Shamans: kill Grounding Totem before your key spell and Tremor Totem before a fear, interrupt Healing Wave, and expect Earth Shock to interrupt you.",
    PALADIN = "Paladins: Hammer of Justice stuns within 10 yd, Divine Shield means back off and regen, interrupt Holy Light and Flash of Light, and kite (little ranged damage).",
    DRUID = "Druids shift out of roots and slows and are immune to Polymorph in forms: force them into caster form, then interrupt the heal.",
}

-- One line on your own class, shown after you died
local MY_PLAN = {
    MAGE = "Mage plan: open from max range, Frost Nova, then Blink away and Frostbolt. Save Counterspell for heals and fears, and Polymorph the second enemy.",
    WARRIOR = "Warrior plan: open with Charge, keep Hamstring up, and Pummel or Shield Bash heals. Use Intimidating Shout to get out of trouble.",
    ROGUE = "Rogue plan: open from stealth (Cheap Shot, then Kidney Shot at 5 combo points). Save Blind, Gouge and Vanish for when the fight turns, and Kick heals.",
    PRIEST = "Priest plan: shield first, then Psychic Scream when melee closes in. DoT up, Mind Blast, and keep your mana for heals.",
    WARLOCK = "Warlock plan: DoTs and Fear, Death Coil for when they close in, use the Felhunter against casters, and Drain Life to outlast.",
    HUNTER = "Hunter plan: keep range with Concussive Shot and Wing Clip, trap melee, and use Scatter Shot then Aimed Shot. Feign Death resets fights.",
    SHAMAN = "Shaman plan: Earth Shock heals and casts, use Frost Shock to slow, and drop Grounding Totem against casters. Heal when they are CC'd.",
    PALADIN = "Paladin plan: stun with Hammer of Justice, then heal or burst. Use Blessing of Freedom against slows and Divine Shield to reset.",
    DRUID = "Druid plan: root and DoT, shift to cat or bear to break slows, and heal out of sight. Bash interrupts heals.",
}

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
-- Core's name helpers and SpellInfo, with fallbacks for when they are missing
local function KeyName(key)
    if type(key) ~= "string" then return nil end
    if E.KeyName then return E.KeyName(key) or key end
    return (key:gsub("%-[^%-]*$", ""))
end

local function Player(enc, key)
    local s = enc.snapshot and enc.snapshot[key]
    if not s and key and E.char and E.char.players and E.GetPlayer then s = E.GetPlayer(key) end
    return s
end

local function SpellKind(ev)
    if not (E.SpellInfo and E.SpellInfo.Get) then return nil end
    return E.SpellInfo.Get(ev.id, ev.spell)   -- school, control
end

local function Harmful(ev)
    if E.SpellInfo and E.SpellInfo.IsHarmful then return E.SpellInfo.IsHarmful(ev.id, ev.spell) end
end

local function TrinketRemoves(class, ctrl)
    return (E.SpellInfo and E.SpellInfo.TrinketRemoves and E.SpellInfo.TrinketRemoves(class, ctrl)) or false
end

local nameCache = {}
local function SpellName(id)
    if id == nil then return nil end
    if not nameCache[id] then
        nameCache[id] = E.Tracker and E.Tracker.SpellName and E.Tracker.SpellName(id) or nil
    end
    return nameCache[id]
end

-- set of names + ids for a list of base spell ids
local function SpellSet(list)
    local s = {}
    for _, id in ipairs(list) do
        s[id] = id
        local n = SpellName(id)
        if n then s[n] = id end
    end
    return s
end

local function Match(set, ev)
    return (ev.id and set[ev.id]) or (ev.spell and set[ev.spell]) or nil
end

-- Several ranks can share a name: pick(new, old) says which one wins then,
-- otherwise the lowest id
local function MapMatch(map, ev, pick)
    if ev.id and map[ev.id] then return map[ev.id], ev.id end
    if not ev.spell then return nil end
    local best, bestID
    for id, v in pairs(map) do
        if SpellName(id) == ev.spell then
            local wins = not best
            if best then
                if pick and pick(v, best) then wins = true
                elseif not (pick and pick(best, v)) then wins = id < bestID end
            end
            if wins then best, bestID = v, id end
        end
    end
    return best, bestID
end
local function Shortest(a, b) return a[1] < b[1] end

-- Names of everything in the spellbook. A higher rank replaces the base rank
-- there, but keeps its name.
local function SpellbookNames()
    local names = {}
    local B = C_SpellBook
    if not (B and B.GetNumSpellBookSkillLines and B.GetSpellBookSkillLineInfo and B.GetSpellBookItemInfo) then return names end
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local future = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell or 2
    pcall(function()
        for i = 1, B.GetNumSpellBookSkillLines() do
            local line = B.GetSpellBookSkillLineInfo(i)
            if line and not line.offSpecID then
                for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local ok, item = pcall(B.GetSpellBookItemInfo, slot, bank)
                    if ok and item and item.name and item.itemType ~= future and not item.isOffSpec then names[item.name] = true end
                end
            end
        end
    end)
    return names
end

local function IsTrue(fn, id)
    if type(fn) ~= "function" then return false end
    local ok, r = pcall(fn, id)
    if not ok or (E.IsSecret and E.IsSecret(r)) then return false end
    return r == true
end

local bookNames   -- read again for every fight that is looked at
local function Known(id)
    if not id then return false end
    local B = C_SpellBook
    if B and (IsTrue(B.IsSpellKnownOrInSpellBook, id) or IsTrue(B.IsSpellKnown, id)) then return true end
    if IsTrue(IsPlayerSpell, id) or IsTrue(IsSpellKnown, id) then return true end
    local n = SpellName(id)
    if not n then return false end
    bookNames = bookNames or SpellbookNames()
    return bookNames[n] or false
end

local function KnownNames(list)
    local out, seen = {}, {}
    for _, id in ipairs(list or {}) do
        local n = SpellName(id) or tostring(id)
        if not seen[n] and Known(id) then seen[n] = true; out[#out + 1] = n end
    end
    return out
end

-- Spell ids of the defensives / interrupts you know now. The tracker saves them
-- with each fight, so later advice is about the spells you had then.
local function KnownIDs(byClass)
    bookNames = nil
    local out, seen = {}, {}
    local class = E.DetectedClass and E.DetectedClass()
    for _, id in ipairs(class and byClass[class] or {}) do
        local n = SpellName(id) or id
        if not seen[n] and Known(id) then seen[n] = true; out[#out + 1] = id end
    end
    return out
end
function A.KnownDefensives() return KnownIDs(DEFENSIVES) end
function A.KnownInterrupts() return KnownIDs(INTERRUPTS) end

local function At(t) return t and format("%.1fs", t) or "an unknown time" end

local function Who(enc, key)
    if not key then return "the enemy" end
    local s = Player(enc, key)
    if s and s.name then return (E.FullName and E.FullName(s)) or s.name end
    return KeyName(key) or "the enemy"
end

local function ClassOf(enc, key)
    local s = Player(enc, key)
    return s and s.class
end

local function Times(list)
    local t = {}
    for _, ev in ipairs(list) do t[#t + 1] = ev.t end
    return t
end

local function S(n) return n == 1 and "" or "s" end

local function JoinTimes(list, max)
    if #list == 0 then return "an unknown time" end
    local parts = {}
    for i = 1, math.min(#list, max or 4) do parts[i] = At(list[i]) end
    local s = table.concat(parts, ", ")
    if #list > (max or 4) then s = s .. ", ..." end
    return s
end

-- UI error text -> advice. Matched against the client's own strings first,
-- then by English keywords.
local ERROR_RULES = {
    { keys = { "ERR_OUT_OF_RANGE", "SPELL_FAILED_OUT_OF_RANGE", "ERR_BADATTACKPOS" }, words = { "range" },
      title = "Out of range", text = "Close the gap or stay inside your spells' range before you press them." },
    { keys = { "ERR_BADATTACKFACING", "SPELL_FAILED_UNIT_NOT_INFRONT", "ERR_USE_BAD_ANGLE" }, words = { "front", "facing" },
      title = "Wrong facing", text = "Turn to face your target. Melee classes run through you to cause this, so turn with your mouse, not the keyboard." },
    { keys = { "SPELL_FAILED_LINE_OF_SIGHT" }, words = { "line of sight" },
      title = "No line of sight", text = "They used trees, walls or hills. Move to see them before you start a cast." },
    { keys = { "ERR_OUT_OF_MANA", "ERR_OUT_OF_RAGE", "ERR_OUT_OF_ENERGY", "ERR_OUT_OF_FOCUS" }, words = { "not enough", "mana" },
      title = "Out of resources", text = "Start fights with full mana or energy, use lower ranks while kiting, and spend on what wins the fight." },
    { keys = { "SPELL_FAILED_MOVING" }, words = { "moving" },
      title = "Cast while moving", text = "Stop to cast, or use instant spells while you kite." },
    { keys = { "ERR_SPELL_COOLDOWN", "ERR_ABILITY_COOLDOWN", "SPELL_FAILED_NOT_READY", "ERR_ITEM_COOLDOWN" }, words = { "not ready", "cooldown" },
      title = "Pressed on cooldown", text = "Track your cooldowns (EllesmereUI's Cooldown Manager) instead of pressing them again." },
    { keys = { "SPELL_FAILED_STUNNED", "SPELL_FAILED_SILENCED", "SPELL_FAILED_PACIFIED", "SPELL_FAILED_CONFUSED", "SPELL_FAILED_FLEEING" }, words = { "stunned", "silenced", "fleeing" },
      title = "Pressed while controlled", text = "You were stunned, silenced or feared. Use the time to plan the next step." },
    { keys = { "SPELL_FAILED_INTERRUPTED", "SPELL_FAILED_INTERRUPTED_COMBAT" }, words = { "interrupted" },
      title = "Casts cut short", text = "Your casts were stopped: by an enemy, or because you moved. Stand still, and cast when nobody can reach you." },
    { keys = { "ERR_GENERIC_NO_TARGET", "SPELL_FAILED_BAD_TARGETS", "ERR_INVALID_ATTACK_TARGET", "SPELL_FAILED_TARGETS_DEAD", "ERR_NO_ATTACK_TARGET" }, words = { "target" },
      title = "Lost your target", text = "Stealth, Vanish or Feign Death dropped your target. Re-target fast, and use area spells to reveal them." },
}

-- Which control a "you are controlled" error is about, for the PvP trinket
local ERROR_CC = {
    { key = "SPELL_FAILED_STUNNED", word = "stunned", ctrl = "STUN", text = "stuns" },
    { key = "SPELL_FAILED_FLEEING", word = "fleeing", ctrl = "FEAR", text = "fears" },
}
local function ErrorTrinket(msg, class)
    local m = lower(msg)
    for _, c in ipairs(ERROR_CC) do
        if (_G[c.key] == msg or m:find(c.word, 1, true)) and TrinketRemoves(class, c.ctrl) then
            return format(" Your PvP trinket breaks %s.", c.text)
        end
    end
    return ""
end

local function ErrorRule(msg)
    for _, r in ipairs(ERROR_RULES) do
        for _, k in ipairs(r.keys) do
            local g = _G[k]
            if type(g) == "string" and g == msg then return r end
        end
    end
    local m = lower(msg)
    for _, r in ipairs(ERROR_RULES) do
        for _, w in ipairs(r.words) do
            if m:find(w, 1, true) then return r end
        end
    end
end

-- The spells each kind of block is about, as sets (made on first use)
local blockSets
local function BlockSets()
    if not blockSets then
        blockSets = { fears = SpellSet(FEARS), incaps = SpellSet(INCAPS), slows = SpellSet(PURE_SLOWS), bleeds = SpellSet(BLEEDS),
            area = SpellSet(AREA), ranged = SpellSet(RANGED) }
        -- names not readable yet: try again next time
        if not SpellName(FEARS[1]) then local b = blockSets; blockSets = nil; return b end
    end
    return blockSets
end

-- Is this cast of yours really stopped by that kind of immunity?
local function Blocked(block, c, key, alone)
    if c.other or c.on == "player" or (c.on and c.on ~= key) then return false end
    if c.kind == "DEFENSIVE" or c.kind == "COOLDOWN" then return false end
    local harmful = Harmful(c)
    -- a cast without a target says nothing about whom it reached, unless there was one enemy
    if harmful == false or (c.on == nil and not (harmful and alone)) then return false end
    local sets = BlockSets()
    local school, ctrl = SpellKind(c)
    if block == "all" then return harmful == true or school ~= nil
    elseif block == "physical" then return school == "Physical"
    elseif block == "dodge" then return school == "Physical" and not Match(sets.ranged, c)
    elseif block == "fear" then return (Match(sets.fears, c) or Match(sets.incaps, c)) ~= nil
    elseif block == "nextfear" then return Match(sets.fears, c) ~= nil
    elseif block == "poly" then return ctrl == "POLY"
    elseif block == "move" then return Match(sets.slows, c) ~= nil
    elseif block == "bleed" then return Match(sets.bleeds, c) ~= nil
    elseif block == "nextspell" then return school ~= nil and school ~= "Physical" and not Match(sets.area, c) end
    return false
end

local MY_CASTS = { CAST = true, CC = true, SLOW = true, INTERRUPT = true, DEFENSIVE = true, COOLDOWN = true }
local MELEE_CLASS = { WARRIOR = true, ROGUE = true, HUNTER = true }

local MELEE_IDS = { [0] = true, [6603] = true, [88163] = true }
local function IsMelee(row)
    if row.id and MELEE_IDS[row.id] then return true end
    local n = row.name
    return n ~= nil and (n == "Melee" or n == "Attack" or n == "Auto Attack" or n == _G.ACTION_SWING or n == SpellName(88163) or n == SpellName(6603))
end

-------------------------------------------------------------------------------
--  Analysis
-------------------------------------------------------------------------------
-- Returns a sorted list of findings: { sev, title, text, id, spell, t }.
-- Notes about the data itself (note = true) come first.
function A.Analyze(enc)
    local out = {}
    local function Add(sev, title, text, id, spell, t)
        local f = { sev = sev, title = title, text = text, id = id, spell = spell or (id and SpellName(id)), t = t, n = #out }
        out[#out + 1] = f
        return f
    end
    if not enc then return out end
    bookNames = nil
    local events = enc.events or {}
    local myClass = enc.myClass or (E.MyClass and E.MyClass())
    local died = enc.outcome == "LOSS" or enc.outcome == "TRADE" or enc.outcome == "DIED"
    -- nothing may be said about what you did NOT do when the casts are gone
    local haveCasts = #events > 0 and not enc.trimmed

    local healSet, ccCastSet, nukeSet = SpellSet(HEALS), SpellSet(CC_CASTS), SpellSet(NUKES)
    local myInterrupts = SpellSet(INTERRUPTS[myClass] or {})
    local knownInterrupts = {}
    if enc.knownInterrupts then
        for _, id in ipairs(enc.knownInterrupts) do knownInterrupts[#knownInterrupts + 1] = SpellName(id) end
    else knownInterrupts = KnownNames(INTERRUPTS[myClass]) end          -- an old fight: what you know today

    -- Pass 1: collect
    local myCasts, myInterruptCasts = {}, {}
    local enemyHeals, enemyCC, enemyNukes, enemyInterrupts = {}, {}, {}, {}
    local interrupted, silenced, ccOnMe, immuneHits, drWaste = {}, {}, {}, {}, {}
    local immuneWindows = {}
    local errors = {}
    local usedNames = {}
    for name in pairs(enc.usedBefore or {}) do usedNames[name] = true end
    local enemySeen = false
    local deathT
    for _, ev in ipairs(events) do
        if ev.dir == "out" and MY_CASTS[ev.kind] then
            myCasts[#myCasts + 1] = ev
            if ev.spell then usedNames[ev.spell] = true end
            if ev.id and SpellName(ev.id) then usedNames[SpellName(ev.id)] = true end
            if not ev.other and Match(myInterrupts, ev) then myInterruptCasts[#myInterruptCasts + 1] = ev end
            -- old fights noted diminishing returns on slows too; there are none
            if ev.kind ~= "SLOW" and ev.note and ev.note:find("^DR:") and (ev.note:find("immune") or ev.note:find("quarter"))
                    and select(2, SpellKind(ev)) ~= "SLOW" then
                drWaste[#drWaste + 1] = ev
            end
        elseif ev.dir == "in" and ev.kind == "INTERRUPTED" then
            interrupted[#interrupted + 1] = ev
        elseif ev.dir == "in" and ev.by and MY_CASTS[ev.kind] then
            enemySeen = true
            if Match(healSet, ev) then enemyHeals[#enemyHeals + 1] = ev
            elseif Match(ccCastSet, ev) then enemyCC[#enemyCC + 1] = ev
            elseif Match(nukeSet, ev) then enemyNukes[#enemyNukes + 1] = ev end
            local secs = MapMatch(LOCKOUTS, ev)
            if secs then enemyInterrupts[#enemyInterrupts + 1] = { ev = ev, secs = secs } end
        elseif ev.kind == "DEBUFF" and ev.on == "player" then
            local tip, id = MapMatch(CC_TAKEN, ev)
            if tip then ccOnMe[#ccOnMe + 1] = { ev = ev, tip = tip, id = id } end
            if MapMatch(SILENCES, ev) then silenced[#silenced + 1] = ev end
        elseif ev.kind == "BUFF" and ev.by then
            enemySeen = true
            local imm, id = MapMatch(IMMUNITIES, ev, Shortest)
            if imm and ev.t then
                local to = ev.t + imm[1]
                -- a shapeshift has no set length; the others can't outlast it
                if ev.ends and ev.ends >= ev.t then to = (imm[2] == "poly") and ev.ends or math.min(to, ev.ends) end
                local again = false
                for _, w in ipairs(immuneWindows) do
                    if w.key == ev.by and w.id == id and ev.t < w.to then
                        again = true   -- the same buff, seen a second time
                    end
                end
                if not again then
                    immuneWindows[#immuneWindows + 1] = { from = ev.t, to = to, key = ev.by, info = imm, id = id, ev = ev }
                end
            end
        elseif ev.dir == "out" and ev.kind == "IMMUNE" then
            immuneHits[#immuneHits + 1] = ev
        elseif ev.kind == "DEATH" and (ev.on == "player" or ev.dir == "in") then
            deathT = ev.t or deathT
        elseif ev.kind == "ERROR" and ev.spell then
            local r = ErrorRule(ev.spell)
            local k = r and r.title or ev.spell
            errors[k] = errors[k] or { rule = r, msg = ev.spell, times = {} }
            local list = errors[k].times
            list[#list + 1] = ev.t or 0
            if errors[k].trinket == nil or errors[k].trinket == "" then errors[k].trinket = ErrorTrinket(ev.spell, myClass) end
        end
    end

    -- What this advice is built from
    local hidden = enc.hiddenCasts or enc.hiddenAuras
    if enc.trimmed then
        Add("tip", "Old timeline trimmed",
            "To save space, only the kills and deaths of this fight were kept, so the advice is short.").note = true
    elseif hidden or (#events > 0 and not enemySeen) then
        local what = "enemy casts and buffs"
        if hidden and enemySeen then
            what = (enc.hiddenCasts and enc.hiddenAuras and "some enemy casts and buffs") or (enc.hiddenCasts and "enemy casts") or "enemy buffs"
        end
        Add("tip", hidden and "Enemy actions are hidden" or "No enemy actions seen",
            not hidden and "No enemy cast or buff could be read in this fight. This advice is built from your casts, errors, damage and the death recap." or
            format("The game hides %s from addons. This advice is built from your casts, errors, damage and the death recap.", what)).note = true
    elseif #events == 0 then
        Add("tip", "No timeline for this fight",
            "It was recorded before the Timeline existed, or nothing could be read. New fights get more advice.").note = true
    end

    -- Casting into immunity
    local fightEnd = enc.duration
    if deathT and (not fightEnd or deathT < fightEnd) then fightEnd = deathT end
    local explained = {}   -- casts already covered by an immunity finding
    for _, w in ipairs(immuneWindows) do
        local block = w.info[2]
        local wasted = {}
        for _, c in ipairs(myCasts) do
            if c.t and c.t >= w.from and c.t <= w.to and not explained[c] and Blocked(block, c, w.key, #(enc.enemies or {}) <= 1) then
                wasted[#wasted + 1] = c
                if block ~= "dodge" then explained[c] = true end
                if block == "nextspell" or block == "nextfear" then break end   -- used up
            end
        end
        local n = #wasted
        local who, buff = Who(enc, w.key), w.ev.spell or "immunity"
        local text = format(w.info[3], w.info[1])
        if block == "dodge" then
            if n >= 3 then
                Add("tip", format("%d melee attacks into %s's %s", n, who, buff),
                    format("At %s. Some still hit, but many are dodged. %s", JoinTimes(Times(wasted)), text), w.ev.id or w.id, w.ev.spell, w.from)
            end
        elseif n > 0 then
            Add(n >= 2 and "bad" or "warn", format("%d cast%s into %s's %s", n, S(n), who, buff),
                format("At %s. %s", JoinTimes(Times(wasted)), text), w.ev.id or w.id, w.ev.spell, w.from)
        elseif haveCasts and (block == "all" or (block == "physical" and MELEE_CLASS[myClass])) and fightEnd and w.to <= fightEnd then
            Add("good", format("Waited out %s's %s", who, buff),
                "You didn't waste casts while it was up.", w.ev.id or w.id, w.ev.spell, w.from)
        end
    end

    -- Your CC that failed right after the cast: only "Immune" or "Resist" on
    -- the same target counts. A dodge or miss there is your next white hit, or
    -- somebody else's.
    local usedHit = {}
    for _, c in ipairs(myCasts) do
        if (c.kind == "CC" or c.kind == "SLOW") and c.on and c.on ~= "player" and not c.other and c.t then
            for _, ev in ipairs(events) do
                local word = lower(ev.spell or "")
                local immune, resist = ev.kind == "IMMUNE" and word ~= "reflect", ev.kind == "MISS" and word == "resist"
                if ev.dir == "out" and ev.on == c.on and (immune or resist) and not usedHit[ev] and ev.t
                        and ev.t >= c.t and ev.t - c.t <= 0.6 then
                    usedHit[ev] = true
                    if immune and not explained[c] then
                        Add("warn", format("Your %s failed (immune)", c.spell or "CC"),
                            format("At %s %s was immune. %s", At(c.t), Who(enc, c.on), enc.hiddenAuras
                                and "The game hides their buffs; a bubble or a shapeshift is the usual reason."
                                or "Check their buffs in the Timeline just before it."), c.id, c.spell, c.t)
                    elseif resist then
                        Add("tip", format("Your %s was resisted", c.spell or "CC"),
                            format("At %s. That's bad luck, not a mistake: have a second option ready.", At(c.t)), c.id, c.spell, c.t)
                    end
                    break
                end
            end
        end
    end

    -- Immune hits nothing above explains
    local open = {}
    for _, ev in ipairs(immuneHits) do
        local known = usedHit[ev]
        for _, w in ipairs(immuneWindows) do
            local block = w.info[2]
            if (block == "all" or block == "physical" or block == "nextspell") and ev.on == w.key and ev.t and ev.t >= w.from and ev.t <= w.to + 0.5 then known = true end
        end
        if not known then open[#open + 1] = ev end
    end
    if #open > 0 then
        Add("warn", format("%d attack%s hit immunity", #open, S(#open)),
            format("At %s. %s An ally's hit can show here too.", JoinTimes(Times(open)), (enc.hiddenAuras or not enemySeen)
                and "The game doesn't show why. Usual reasons: a bubble, Ice Block or Grounding Totem."
                or "Look at the enemy's buffs in the Timeline just before it."),
            nil, nil, open[1].t)
    end

    -- CC into diminishing returns
    for _, c in ipairs(drWaste) do
        Add("warn", format("%s into diminishing returns", c.spell or "CC"),
            format("At %s (%s). The same CC within 18 s lasts half, then a quarter, then fails. Wait 18 s or use a CC from another category.", At(c.t), c.note),
            c.id, c.spell, c.t)
    end

    -- Enemy heals and casts that went through, one finding per enemy
    local hasInterrupt = #knownInterrupts > 0
    local interruptName = knownInterrupts[1]
    local function ByEnemy(list)
        local order, groups = {}, {}
        for _, ev in ipairs(list) do
            if not groups[ev.by] then groups[ev.by] = {}; order[#order + 1] = ev.by end
            groups[ev.by][#groups[ev.by] + 1] = ev
        end
        return order, groups
    end
    local LOCK_TEXT = {
        MAGE = " Counterspell locks the whole school for 10 s.", ROGUE = " Kick locks the school for 5 s.",
        WARRIOR = " Pummel locks the school for 4 s and Shield Bash for 6 s.",
        SHAMAN = " Earth Shock locks the school for 2 s: time it for the end of their cast.",
    }
    local healers, heals = ByEnemy(enemyHeals)
    for _, key in ipairs(healers) do
        local list = heals[key]
        local h = list[1]
        Add(hasInterrupt and enc.knownInterrupts and "bad" or "warn", "Enemy heals went through",
            format("%s finished %d heal%s (at %s). %s", Who(enc, key), #list, S(#list), JoinTimes(Times(list)),
                hasInterrupt and format("Save %s for heals.%s", interruptName, LOCK_TEXT[myClass] or "")
                or "Without an interrupt, stun or CC them as the cast starts, or burst while they're out of mana."), h.id, h.spell, h.t)
    end
    if hasInterrupt and #myInterruptCasts == 0 and haveCasts then
        local casters, nukes = ByEnemy(enemyNukes)
        for _, key in ipairs(casters) do
            local list = nukes[key]
            if #list >= 3 then
                local n = list[1]
                Add("tip", format("%d casts by %s, no interrupt used", #list, Who(enc, key)),
                    format("They cast %s and similar spells %d times. When nothing needs saving for heals, use %s on their main spell.",
                        n.spell or "spells", #list, interruptName), n.id, n.spell, n.t)
            end
        end
    end
    if #myInterruptCasts > 0 then
        local n, c = #myInterruptCasts, myInterruptCasts[1]
        Add("tip", format("%d interrupt-capable spell%s used", n, S(n)),
            format("At %s. The game doesn't say if a cast was stopped. They only stop one if the enemy is casting at that moment.",
                JoinTimes(Times(myInterruptCasts))), c.id, c.spell, c.t)
    end

    -- Your casts that were interrupted
    for _, ev in ipairs(interrupted) do
        local lock   -- the enemy interrupt that did it, when it could be read
        for _, i in ipairs(enemyInterrupts) do
            if ev.t and i.ev.t and math.abs(ev.t - i.ev.t) <= 1 and (not ev.by or ev.by == i.ev.by)
                    and (i.ev.on == nil or i.ev.on == "player") then lock = i; break end
        end
        local by = ev.by or (lock and lock.ev.by)
        local text
        if lock then
            text = format("At %s %s used %s and locked you out for %d s.", At(ev.t), Who(enc, by), lock.ev.spell or "an interrupt", lock.secs)
            local school = SpellKind(ev)
            local alt = school and ALT_SCHOOL[myClass] and ALT_SCHOOL[myClass][school]
            if alt then text = text .. " " .. alt end
        else
            text = format("At %s%s.", At(ev.t), by and (", by " .. Who(enc, by)) or "")
        end
        if CASTER[myClass] then
            text = text .. " Fake a cast (start it, then move to cancel) to bait the interrupt before your important spell."
        end
        Add("warn", format("Your %s was interrupted", ev.spell or "cast"), text, ev.id, ev.spell, ev.t)
    end
    for _, ev in ipairs(silenced) do
        Add("warn", format("Silenced by %s", ev.spell or "an enemy"),
            format("At %s you couldn't cast any spell. %s", At(ev.t), CASTER[myClass]
                and "Break line of sight, or use an item, until it ends." or "Abilities that aren't spells still work."), ev.id, ev.spell, ev.t)
    end

    -- CC on you, with racial / trinket advice. The debuff on you is the proof
    -- that it landed; an enemy cast just before it says whose it was.
    local racialSaid, trinketSaid = {}, {}
    for _, c in ipairs(ccOnMe) do
        local ev = c.ev
        local cast
        for _, e2 in ipairs(enemyCC) do
            local same = (e2.id and e2.id == ev.id) or (e2.spell and e2.spell == ev.spell)
            if same and e2.t and ev.t and ev.t - e2.t >= -0.5 and ev.t - e2.t <= 2 then cast = e2 end
        end
        local text = format("At %s. %s", At(ev.t), c.tip)
        if cast and hasInterrupt then text = text .. format(" You can stop the cast with %s.", interruptName) end
        local grp = CC_GROUP[c.id]
        local rid = grp and RACIAL_FOR[grp]
        if rid and haveCasts and not racialSaid[rid] and Known(rid) then
            local rn = SpellName(rid)
            if rn and not usedNames[rn] then
                text = text .. format(" You have %s for this, and it wasn't used.", rn)
                racialSaid[rid] = true
            end
        end
        local ctrl = CC_TYPE[c.id]
        if ctrl and not (c.id == 6358 and not TrinketRemoves(myClass, "FEAR")) and TrinketRemoves(myClass, ctrl) then
            if c.id == 1833 then text = text .. " Save your PvP trinket for that one."
            elseif c.id == 408 then text = text .. " It's the usual moment for your PvP trinket."
            elseif not trinketSaid[ctrl] then
                text = text .. " Your PvP trinket removes it."
                trinketSaid[ctrl] = true
            end
        end
        Add("warn", cast and format("%s's %s landed on you", Who(enc, cast.by), ev.spell or "CC") or format("CC on you: %s", ev.spell or "?"),
            text, ev.id, ev.spell, ev.t)
    end

    -- Errors
    for _, e in pairs(errors) do
        local n = #e.times
        if n >= 2 or (e.rule and e.rule.title == "Wrong facing") then
            Add(n >= 4 and "bad" or "warn", format("%s (%d time%s)", e.rule and e.rule.title or ("\"" .. e.msg .. "\""), n, S(n)),
                format("At %s. %s%s", JoinTimes(e.times), e.rule and e.rule.text or "Check the Timeline to see what you pressed.", e.trinket or ""),
                nil, nil, e.times[1])
        end
    end

    -- You died
    if died then
        if enc.outcome == "DIED" then
            Add("tip", "No killer named", "The game named no player as your killer. A mob, a guard or a fall may have finished you.")
        end
        local kb = enc.killingBlow
        if kb and kb.spell and enc.killer and enc.outcome ~= "DIED" then
            Add("tip", "The killing blow", format("%s's %s%s ended it.", Who(enc, enc.killer), kb.spell,
                (kb.amount and E.FormatNumber) and format(" for %s", E.FormatNumber(kb.amount)) or ""), kb.spellID, kb.spell)
        end
        if haveCasts then
            local function Unused(list, check)
                local names, seen = {}, {}
                for _, id in ipairs(list) do
                    local n = SpellName(id)
                    if n and not seen[n] and not usedNames[n] and (not check or Known(id)) then seen[n] = true; names[#names + 1] = n end
                end
                return names
            end
            if enc.knownDefensives then
                local unused = Unused(enc.knownDefensives)
                if #unused > 0 then
                    Add("bad", "Died with defensives unused",
                        format("Not used this fight: %s. If they were off cooldown, use one before your health gets low, not at the end.", table.concat(unused, ", ")),
                        nil, unused[1])
                end
            elseif not E.DetectedClass or E.DetectedClass() == myClass then
                -- an old fight: what you knew then wasn't saved
                local unused = Unused(DEFENSIVES[myClass] or {}, true)
                if #unused > 0 then
                    Add("tip", "Defensives to keep in mind",
                        format("Based on the spells you know today, not used in this fight: %s.", table.concat(unused, ", ")), nil, unused[1])
                end
            end
            local healed = false
            for n in pairs(usedNames) do
                local l = lower(n)
                if l:find("healthstone", 1, true) or l:find("healing potion", 1, true) or l:find("first aid", 1, true) or l:find("bandage", 1, true) then healed = true end
            end
            if not healed then
                Add("tip", "No potion, Healthstone or bandage",
                    "Keep a Healing Potion or a Healthstone on your bars for fights you can't escape. Bandage when you've CC'd the enemy.")
            end
        end
        if (enc.duration or 99) < 8 then
            Add("warn", format("Died in %.1f s", enc.duration or 0),
                "That was burst or an opener. Keep a defensive ready when you're low or near stealth classes, and don't fight at low health.")
        end
        if haveCasts and #myCasts < 3 then
            Add("warn", format("Only %d cast%s", #myCasts, S(#myCasts)),
                "You barely got to act: controlled, out of range or caught by surprise. Fight from where you can act, and break the first CC early.")
        end
        -- one spell did most of the damage
        local top = enc.damageStatus ~= "hidden" and enc.taken and enc.taken[1]
        if top and (top.pct or 0) >= 0.45 and (enc.takenTotal or 0) > 0 then
            local row = { id = top.id, spell = top.name }
            local text
            if IsMelee(top) then
                text = "Those are weapon swings, which can't be interrupted: slow or root them, keep your distance, or use a defensive."
            elseif Match(nukeSet, row) then
                text = "That's the spell to stop: interrupt it, break line of sight, or keep out of its range."
            elseif SpellKind(row) == "Physical" then
                text = "It's a physical attack, which can't be interrupted: slow or root them, keep your distance, or use a defensive."
            else
                text = "That's the spell to plan for: break line of sight, keep out of its range, or save a defensive for it."
            end
            Add("warn", format("%s did %d%% of the damage", top.name or "?", math.floor((top.pct or 0) * 100 + 0.5)),
                (enc.damageStatus == "partial" and "Counting only the damage the game let us read. " or "") .. text, top.id, top.name)
        end
        if MY_PLAN[myClass] then Add("tip", "Your class plan", MY_PLAN[myClass]) end
    end

    -- They escaped
    if enc.outcome == "ESCAPE" then
        local slows = KnownNames(SLOWS[myClass])
        Add("tip", "The enemy got away",
            #slows > 0 and format("Keep a slow on them as they leave: %s.", table.concat(slows, ", ")) or "Keep a slow or root on them as they leave.")
    end

    if enc.outcome == "OTHER" then
        Add("tip", "Someone else got the kill", "The enemy died, but not to you, so it doesn't count as your win.")
    end

    -- Wins
    if enc.outcome == "WIN" or enc.outcome == "TRADE" then
        Add("good", enc.outcome == "WIN" and "Won the fight" or "Took them down with you",
            format("%s in %s.", enc.outcome == "WIN" and "Kill" or "Trade", E.FormatDuration and E.FormatDuration(enc.duration or 0) or At(enc.duration)))
    end

    -- Matchup notes, one per enemy class
    local seenClass = {}
    for _, key in ipairs(enc.enemies or {}) do
        local cls = ClassOf(enc, key)
        if cls and MATCHUP[cls] and not seenClass[cls] then
            seenClass[cls] = true
            Add("tip", format("Against %s", E.LocalizedClass and E.LocalizedClass(cls) or cls), MATCHUP[cls])
        end
    end

    tsort(out, function(a, b)
        if (a.note or false) ~= (b.note or false) then return a.note == true end
        local sa, sb = A.SEV_ORDER[a.sev] or 9, A.SEV_ORDER[b.sev] or 9
        if sa ~= sb then return sa < sb end
        if (a.t or 9999) ~= (b.t or 9999) then return (a.t or 9999) < (b.t or 9999) end
        return a.n < b.n
    end)
    return out
end
