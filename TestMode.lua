-------------------------------------------------------------------------------
--  EasyPvP / TestMode.lua
--  /epvp test        inject mock open-world fights (safe anywhere; best in a
--                    city such as Stormwind): a live meter run, four logged
--                    encounters, a Revenge Target, and a badge preview on your
--                    current target's nameplate.
--  /epvp test clear  remove every mock player and encounter again.
--  Mock data lives on the fake realm "EasyPvPTest" and carries test = true.
-------------------------------------------------------------------------------
local _, ns = ...
local E = ns.E

local TM = {}
E.TestMode = TM

local ipairs, pairs, floor, random, time = ipairs, pairs, math.floor, math.random, time
local TEST_REALM = "EasyPvPTest"

local MOCK_PLAYERS = {
    rogue   = { name = "Shadowstep", surname = "Duskbane", class = "ROGUE",   level = 60, guild = "Night Blades", race = "Undead",   faction = "Horde" },
    warrior = { name = "Grimtusk",   surname = "Ironmaw",  class = "WARRIOR", level = -1, guild = "Night Blades", race = "Orc",      faction = "Horde" },
    warlock = { name = "Felbrand",   surname = "Hollow",   class = "WARLOCK", level = 58, guild = nil,            race = "Undead",   faction = "Horde" },
    hunter  = { name = "Arrowyn",    surname = "Swiftmane", class = "HUNTER",  level = 61, guild = "Wildstride",   race = "Tauren",   faction = "Horde" },
}

-- { spellID, hits, crits, perHit }
local SPELLS = {
    mage    = { { 5143, 9, 2, 160 }, { 133, 3, 1, 420 }, { 116, 4, 1, 330 }, { 2136, 2, 1, 280 }, { 1449, 3, 0, 150 } },
    rogue   = { { 1752, 6, 2, 210 }, { 8676, 1, 1, 980 }, { 2098, 2, 1, 760 }, { 0, 14, 3, 95 } },
    warrior = { { 12294, 3, 1, 520 }, { 7384, 2, 1, 340 }, { 1715, 2, 0, 40 }, { 0, 10, 2, 140 } },
    warlock = { { 686, 4, 1, 470 }, { 172, 6, 0, 90 }, { 348, 2, 0, 260 }, { 6789, 1, 0, 380 } },
    hunter  = { { 19434, 2, 1, 690 }, { 3044, 3, 1, 240 }, { 2643, 2, 0, 310 }, { 75, 8, 2, 130 } },
}

-- What the mage of these fights had ready, for the analysis
local MAGE_DEFENSIVES = { 1953, 122, 543, 1463 }

local function Key(p) return (E.MakeKey(p.name, TEST_REALM)) end
local function IsTestKey(key) return type(key) == "string" and key:sub(-#TEST_REALM - 1) == "-" .. TEST_REALM end

-- mine: your own spells, which also have a number of casts. Hits on you are only
-- known from the death recap, so only a fight you died in has them (counted).
local function BuildAgg(list, scale, mine, counted)
    local agg = {}
    local total = 0
    for _, s in ipairs(list) do
        local id, hits, crits, per = s[1], s[2], s[3], s[4]
        local name = id == 0 and "Melee" or (E.Tracker.SpellName(id) or ("Spell " .. id))
        local amount = floor((hits - crits) * per * (0.9 + random() * 0.2) * (scale or 1) + crits * per * 1.5 * (scale or 1))
        agg[#agg + 1] = { name = name, id = id ~= 0 and id or nil, icon = id == 0 and 135274 or E.Tracker.SpellIcon(id),
            casts = mine and hits or nil, hits = counted and hits or nil, crits = counted and crits or nil,
            total = amount }
        total = total + amount
    end
    table.sort(agg, function(a, b) return a.total > b.total end)
    for _, a in ipairs(agg) do a.pct = total > 0 and a.total / total or 0 end
    return agg, total
end

local function MakeEncounter(opts, zone, mapID, x, y, ago)
    local dealt, dealtTotal = BuildAgg(SPELLS.mage, opts.dealtScale, true)
    local taken, takenTotal = {}, 0
    for _, role in ipairs(opts.attackers) do
        local list = BuildAgg(SPELLS[role], opts.takenScale, false, opts.killer)
        for _, a in ipairs(list) do taken[#taken + 1] = a; takenTotal = takenTotal + a.total end
    end
    table.sort(taken, function(a, b) return a.total > b.total end)
    for _, a in ipairs(taken) do a.pct = takenTotal > 0 and a.total / takenTotal or 0 end

    local enemies, snapshot = {}, {}
    for _, role in ipairs(opts.enemies) do
        local p = MOCK_PLAYERS[role]
        enemies[#enemies + 1] = Key(p)
        snapshot[Key(p)] = { name = p.name, surname = p.surname, class = p.class, level = p.level, guild = p.guild }
    end
    return {
        t = time() - (ago or 0),
        duration = opts.duration,
        outcome = opts.outcome,
        enemies = enemies,
        primary = Key(MOCK_PLAYERS[opts.primary]),
        killer = opts.killer and Key(MOCK_PLAYERS[opts.killer]) or nil,
        assists = opts.assist and { Key(MOCK_PLAYERS[opts.assist]) } or nil,
        killed = opts.killed and { Key(MOCK_PLAYERS[opts.killed]) } or {},
        killingBlow = opts.kb,
        zone = zone, mapID = mapID, x = x, y = y,
        dealt = dealt, taken = taken, dealtTotal = dealtTotal, takenTotal = takenTotal,
        events = opts.events or {},
        hitsTaken = opts.hitsTaken or 0, critsTaken = opts.critsTaken or 0,
        hiddenCasts = opts.hidden, hiddenAuras = opts.hidden,
        myClass = "MAGE", myLevel = 60, knownDefensives = MAGE_DEFENSIVES,       -- the fights are a mage's
        backend = "test",
        snapshot = snapshot,
        test = true,
    }
end

local running = false
local ticker

-- Ends the live part and gives the meter back
local function Stop()
    if ticker then ticker:Cancel(); ticker = nil end
    running = false
    E.Meter.override = nil
end

function TM.Run()
    if running then E.Print("Test already running.") return end
    if InCombatLockdown() or E.Tracker.cur then E.Print("Leave combat first, then run /epvp test.") return end
    local zone, mapID, x, y = E.GetLocation()
    local zoneInfo = C_PvP and C_PvP.GetZonePVPInfo or GetZonePVPInfo
    local pvpType = zoneInfo and zoneInfo()
    if pvpType ~= "sanctuary" and not IsResting() then
        E.Print("|cffffcc00Tip:|r run the test in a city (e.g. Stormwind). It only writes mock data, nothing is sent.")
    end

    -- mock players
    for _, p in pairs(MOCK_PLAYERS) do
        local rec = E.TouchPlayer({ name = p.name, realm = TEST_REALM, class = p.class, level = p.level,
            guild = p.guild or false, race = p.race, faction = p.faction }, mapID, x, y, zone)
        if rec then rec.test = true; rec.surname = p.surname end
    end
    if not E.P.meter.enabled then          -- no live part without the meter
        TM.Inject(zone, mapID, x, y)
        return
    end
    running = true

    -- 1) live meter simulation (6 s)
    local start = GetTime()
    local liveSpells = {}
    for _, s in ipairs(SPELLS.mage) do
        liveSpells[#liveSpells + 1] = { id = s[1], name = E.Tracker.SpellName(s[1]), icon = E.Tracker.SpellIcon(s[1]), total = 0, per = s[4] }
    end
    local dealt, taken = 0, 0
    E.Meter.override = function()
        local live = { spells = liveSpells, dealt = dealt, taken = taken, secret = false, active = true,
            duration = GetTime() - start }
        live.status = ("%sTest|r |c%sShadowstep|r, |c%sGrimtusk|r"):format(
            E.Theme.H.red, E.ClassHex("ROGUE"), E.ClassHex("WARRIOR"))
        return live
    end
    E.Meter.Show()
    local ticks = 0
    ticker = C_Timer.NewTicker(0.25, function()
        if E.Tracker.cur then          -- a real fight goes first
            Stop()
            E.Meter.Refresh()
            E.Print("Test stopped: a real fight has started.")
            return
        end
        ticks = ticks + 1
        local s = liveSpells[random(1, #liveSpells)]
        local hit = floor(s.per * (0.8 + random() * 0.6))
        s.total = s.total + hit
        dealt = dealt + hit
        taken = taken + floor(150 + random() * 380)
        table.sort(liveSpells, function(a, b) return a.total > b.total end)
        E.Meter.Refresh()
        if ticks >= 24 then
            Stop()
            TM.Inject(zone, mapID, x, y)
        end
    end)
end

function TM.Inject(zone, mapID, x, y)
    local R, W, L, H = MOCK_PLAYERS.rogue, MOCK_PLAYERS.warrior, MOCK_PLAYERS.warlock, MOCK_PLAYERS.hunter

    -- A: killed by the rogue, warrior assisted (oldest)
    local a = MakeEncounter({
        outcome = "LOSS", duration = 14.2, enemies = { "rogue", "warrior" }, attackers = { "rogue", "warrior" },
        primary = "rogue", killer = "rogue", assist = "warrior", dealtScale = 0.7, takenScale = 0.8,
        kb = { spell = E.Tracker.SpellName(2098) or "Eviscerate", spellID = 2098, icon = E.Tracker.SpellIcon(2098),
            amount = 1184, overkill = 212, crit = true, source = R.name },
        events = {
            { t = 0.0, dir = "in", kind = "CC", spell = E.Tracker.SpellName(1833) or "Cheap Shot", id = 1833, by = Key(R) },
            { t = 4.1, dir = "out", kind = "DEFENSIVE", spell = E.Tracker.SpellName(1953) or "Blink", id = 1953, on = "player" },
            { t = 5.0, dir = "in", kind = "CC", spell = E.Tracker.SpellName(100) or "Charge", id = 100, by = Key(W) },
            { t = 5.6, dir = "in", kind = "SLOW", spell = E.Tracker.SpellName(1715) or "Hamstring", id = 1715, by = Key(W), on = "player" },
            { t = 6.1, dir = "out", kind = "CAST", spell = E.Tracker.SpellName(133) or "Fireball", id = 133, on = Key(R) },
            { t = 7.3, dir = "in", kind = "INTERRUPT", spell = E.Tracker.SpellName(1766) or "Kick", id = 1766, by = Key(R), on = "player" },
            { t = 7.3, dir = "in", kind = "INTERRUPTED", spell = E.Tracker.SpellName(116) or "Frostbolt", id = 116, by = Key(R) },
            { t = 9.8, dir = "out", kind = "CC", spell = E.Tracker.SpellName(122) or "Frost Nova", id = 122, on = Key(R) },
            { t = 14.2, dir = "in", kind = "DEATH", spell = E.Tracker.SpellName(2098) or "Eviscerate", id = 2098, by = Key(R), on = "player" },
        },
        hitsTaken = 27, critsTaken = 6,
    }, zone, mapID, x, y, 3600 * 5)

    -- B: you killed the warlock, the hunter beside him got away
    local b = MakeEncounter({
        outcome = "WIN", duration = 21.7, enemies = { "warlock", "hunter" }, attackers = { "warlock", "hunter" }, primary = "warlock",
        killed = "warlock", dealtScale = 1.3, takenScale = 0.6,
        kb = { spell = E.Tracker.SpellName(2136) or "Fire Blast", spellID = 2136, icon = E.Tracker.SpellIcon(2136),
            amount = 455, crit = true, source = UnitName("player") },
        events = {
            { t = 1.2, dir = "in", kind = "CC", spell = E.Tracker.SpellName(5782) or "Fear", id = 5782, by = Key(L) },
            { t = 5.1, dir = "in", kind = "CAST", spell = E.Tracker.SpellName(686) or "Shadow Bolt", id = 686, by = Key(L), on = "player" },
            { t = 6.0, dir = "out", kind = "INTERRUPT", spell = E.Tracker.SpellName(2139) or "Counterspell", id = 2139, on = Key(L) },
            { t = 6.4, dir = "out", kind = "CC", spell = E.Tracker.SpellName(118) or "Polymorph", id = 118, on = Key(H) },
            { t = 9.0, dir = "out", kind = "COOLDOWN", spell = E.Tracker.SpellName(12042) or "Arcane Power", id = 12042, on = "player" },
            { t = 12.6, dir = "out", kind = "MISS", spell = "Resist", on = Key(L) },
            { t = 21.7, dir = "out", kind = "KILL", spell = E.Tracker.SpellName(2136) or "Fire Blast", id = 2136, on = Key(L) },
        },
        hitsTaken = 12, critsTaken = 1,
    }, zone, mapID, x, y, 3600 * 3)

    -- C: hunter fight, both walked away; the game hid what the hunter cast
    local c = MakeEncounter({
        outcome = "ESCAPE", duration = 11.0, enemies = { "hunter" }, attackers = { "hunter" }, primary = "hunter",
        dealtScale = 0.5, takenScale = 0.5, hidden = true,
        events = {
            { t = 1.4, dir = "out", kind = "SLOW", spell = E.Tracker.SpellName(116) or "Frostbolt", id = 116, on = Key(H) },
            { t = 3.5, dir = "out", kind = "DEFENSIVE", spell = E.Tracker.SpellName(1953) or "Blink", id = 1953, on = "player" },
            { t = 5.2, dir = "out", kind = "CAST", spell = E.Tracker.SpellName(133) or "Fireball", id = 133, on = Key(H) },
        },
        hitsTaken = 9, critsTaken = 2,
    }, zone, mapID, x, y, 3600)

    -- D: revenge on the rogue (newest)
    local d = MakeEncounter({
        outcome = "WIN", duration = 17.5, enemies = { "rogue" }, attackers = { "rogue" }, primary = "rogue",
        killed = "rogue", dealtScale = 1.4, takenScale = 0.5,
        kb = { spell = E.Tracker.SpellName(5143) or "Arcane Missiles", spellID = 5143, icon = E.Tracker.SpellIcon(5143),
            amount = 312, source = UnitName("player") },
        events = {
            { t = 0.4, dir = "out", kind = "CC", spell = E.Tracker.SpellName(122) or "Frost Nova", id = 122, on = Key(R) },
            { t = 2.2, dir = "in", kind = "BUFF", spell = E.Tracker.SpellName(5277) or "Evasion", id = 5277, by = Key(R), ends = 17.2 },
            { t = 8.0, dir = "out", kind = "CC", spell = E.Tracker.SpellName(118) or "Polymorph", id = 118, on = Key(R) },
            { t = 17.5, dir = "out", kind = "KILL", spell = E.Tracker.SpellName(5143) or "Arcane Missiles", id = 5143, on = Key(R) },
        },
        hitsTaken = 10, critsTaken = 1,
    }, zone, mapID, x, y, 60)

    -- W/L and revenge, through the same paths live fights use
    local pr, pw, pl, ph = E.GetPlayer(Key(R)), E.GetPlayer(Key(W)), E.GetPlayer(Key(L)), E.GetPlayer(Key(H))
    pr.losses = (pr.losses or 0) + 1; pw.losses = (pw.losses or 0) + 1
    pr.lastKilledMe = a.t; pw.lastKilledMe = a.t
    E.SetRevenge(Key(R)); E.SetRevenge(Key(W))
    E.AddEncounter(a)
    pl.wins = (pl.wins or 0) + 1
    pl.lastKilledByMe = b.t
    ph.escapes = (ph.escapes or 0) + 1
    E.AddEncounter(b)
    ph.escapes = (ph.escapes or 0) + 1
    E.AddEncounter(c)
    pr.wins = (pr.wins or 0) + 1
    pr.lastKilledByMe = d.t
    if E.AvengeTarget(Key(R)) then d.revenge = { Key(R) } end
    E.AddEncounter(d)
    E.Tracker.lastEncounter = d

    E.Fire("ENCOUNTER_FINISHED", d)
    E.Fire("DATA_CHANGED")
    -- Nothing pops open: the recap is consulted later from the meter's
    -- Recap button, the browser, or /epvp recap.

    local badge = E.Nameplates.ShowTestBadge("revenge")
    E.Print("Test data injected: 4 fights vs %s, %s, %s, %s.", R.name, W.name, L.name, H.name)
    E.Print(badge and "Revenge badge previewed on your target's nameplate for 12 s."
        or "Target any unit with a nameplate and use Options > Preview to see the badge.")
    E.Print("Open the fights with the meter's |cffe0484cRecap|r button, |cffe0484c/epvp|r or |cffe0484c/epvp recap|r.")
    E.Print("Remove it all with |cffe0484c/epvp test clear|r.")
end

function TM.Clear()
    Stop()
    local list = E.char.encounters
    local removed = 0
    for i = #list, 1, -1 do
        if list[i].test then table.remove(list, i); removed = removed + 1 end
    end
    for key, p in pairs(E.char.players) do
        if p.test or IsTestKey(key) then E.char.players[key] = nil end
    end
    for _, t in ipairs({ E.db.nemesis, E.char.revenge }) do
        for key in pairs(t) do
            if IsTestKey(key) then t[key] = nil end
        end
    end
    if E.Tracker.lastEncounter and E.Tracker.lastEncounter.test then E.Tracker.lastEncounter = list[#list] end
    E.Fire("REVENGE_CHANGED")
    E.Fire("DATA_CHANGED")
    if E.Meter.Refresh then E.Meter.Refresh() end
    E.Print("Removed %d test fights and the mock players.", removed)
end

E.On("TEST_RUN", TM.Run)
E.On("TEST_CLEAR", TM.Clear)
