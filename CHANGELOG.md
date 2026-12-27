# EasyPvP changelog

Versions follow [Semantic Versioning](https://semver.org): MAJOR.MINOR.PATCH.

## 0.1.0
First public beta (2026-12-11).
- Nameplate marks drawn with raid-marker art: Skull for a recent kill or death, Cross for a hard matchup (with tier pips, and ?? for skull-level players), Diamond for an easy matchup, and a pulsing Revenge badge.
- Pick which raid marker each mark uses, on the recap's Marks page.
- Marks sit where EllesmereUI shows raid markers on nameplates, and step aside from real raid markers.
- Matchup ratings follow your own class: defaults for all 9 classes, a per-character override, and each rating editable.
- Matchup defaults researched for WoW Forever (1v1 matchup chart, open-world tier list, December class tuning): classes you're favoured against start as Easy and get the Diamond at your level (a Mage: Warriors).
- Last Fights shows the date and time of each fight; Top killers and Top killed are sorted by the number of kills and show the date and time of the last one.
- Kills are no longer lost when you also die in the same fight: the fight is recorded as Traded and counts for both lists. Kill detection takes a last look for corpses when combat ends, ignores Feign Death, and matches honor-kill messages that include a surname.
- Recap > Timeline: every cast (yours and the enemy's), buff, debuff, Immune / Miss / Resist, error message, kill and death, with buffs that explain an immunity and a diminishing-returns note on repeated CC.
- Spell tooltips everywhere a spell is shown: Timeline rows (with time, caster, target and note), Damage Taken / Damage Dealt rows (with total, hits, crits), the killing blow line, and the live meter rows.
- Fix: your own damage was missing from Damage Dealt. It is now read per enemy player (the way EllesmereUI Damage Meters builds its target breakdown).
- Fix: your opening casts (Polymorph, Frostbolt...) before the fight is recognised are added to the Timeline, along with casts at a hostile player who is not yet counted as engaged.
- Recap > Analysis: after each fight, a list of what to improve, for every class you play and fight: casts wasted into immunity (Divine Shield, Ice Block, Blessing of Protection, shapeshift forms, Grounding Totem...), enemy heals and CC casts that went through while you had an interrupt, lockouts with what to cast from another school, CC on you with how to avoid it and the racial that counters it, CC into diminishing returns, repeated errors (range, facing, line of sight, mana), defensives left unused when you died, and a note on each enemy class.
- Every spell tooltip now shows its school of magic (Physical, Holy, Fire, Nature, Frost, Shadow, Arcane) and, for crowd control, the effect (Stun, Fear, Root, Silence, Polymorph...) with what it does. The Timeline names the control type, and tooltips whose text has not loaded yet fill in once the game loads it.
- Revenge (Nemesis) system with chat and sound alerts.
- PvP meter counting player damage only. The Fight Recap is built in, with the pages Fight recap, Last fights, Top killers, Top killed, Marks and Info.
- Nemesis browser.
- Minimap button (collected by EllesmereUI's minimap bar) and an addon compartment entry.
- Follows EllesmereUI's accent, window background (Custom Color included) and Damage Meters bar texture, and its font if you turn that on under Options, Look.
- New code for placing the minimap button (2026-12-25). Nothing works differently.
- New look (2026-12-26), shared with Handyman: brown metal windows with bronze lines, a menu down the side and new menu icons. EasyPvP keeps its own logo. The options are sorted into Nameplates, Matchups, Revenge, Fights and Look, with a new window size setting. The marks on nameplates look the same as before.
- Four themes (2026-12-27): Brown, Gray, Black and Blue, under Options, Look. Brown is the default.
- Big check-up of the whole addon (2026-12-27):
  - Players are now told apart by first name and surname. Two people who share a first name no longer end up in one record, and the shared Revenge list works across your characters. Old records are converted; people who were already mixed together can't be separated again.
  - A fight is only recorded when something happened between you and that player. Targeting somebody, or being killed by a mob near them, no longer counts.
  - A kill counts for you when you landed the killing blow, got honor for it, or damaged the player who died. Kills by others are shown as such. New results: "You died" (no player named as the killer) and "Killed by others".
  - Damage is no longer lost when combat stops and starts again, waits for the game to release its numbers, leaves out what you did to yourself, and says "not available" instead of 0 when the game never shows it.
  - The length of a fight covers the PvP part only. Hits on you are counted, and full absorbs, blocks and resists are in the timeline.
  - "Revenge!" is announced once per debt. One death line instead of two.
  - The analysis says when the game hid what the enemy did, no longer counts slows as crowd control, only calls a cast wasted when that immunity really stops it, tells apart who healed, and knows what each class's PvP trinket removes.
  - Windows: Revenge buttons work on the player you selected, removing asks first, the search finds everyone in a fight, "Use the meter" and "Hide after a fight" work, lists keep their place, and demo fights never push out real ones.
  - Less work during fights, a smaller save file (old fights keep only kills and deaths in their timeline), marks update when somebody turns PvP on or off, and errors are shown in chat instead of being swallowed.
  - At the first start after this update, only the newest 150 fights keep their full timeline.
- More for your fights and revenge (2026-12-27):
  - A revenge target now gives the chat message and sound when their nameplate shows, and also when you target or mouse over them. It works with the nameplate marks switched off, and not for corpses. Pick the sound under Options, Revenge.
  - Damage dealt shows how often you cast each spell. The columns for hits and crits, which the game never fills for your own damage, are gone. Damage taken shows them only when the death recap has them.
  - Escape closes the recap. The small meter stays open.
  - Menus in the options are no longer cut off at the bottom of the page.
- Names from every region (2026-12-27):
  - Names in Korean, Chinese and Cyrillic letters show properly in every window, whatever language your game runs in.
  - The search finds Cyrillic and accented names in small letters too, and a name you type gets its capitals.
- Options in the menu (2026-12-27): the side menu of the recap and of the Nemesis browser has an Options entry, with the themes under Look. It replaces the small gear button in the browser.
