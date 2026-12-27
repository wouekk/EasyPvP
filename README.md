<img src="art/logo.png" width="128" alt="EasyPvP logo">

# EasyPvP

> **Beta (0.x).** Features may still change between versions; bug reports and feedback are welcome.

**Open-world PvP tracker for World of Warcraft: Forever.** Know who to fear, who to fight and who you owe one.

## Features
- **Nameplate markers.** Enemy players get raid-marker icons where your raid marker normally sits:
  - **Cross** for hard matchups, with threat pips, and **??** for skull-level players.
  - **Diamond** for easy matchups, even random passers-by.
  - **Skull** for anyone who killed you, or whom you killed, recently.
  - A pulsing **Revenge** badge for your nemeses.
- **Revenge (Nemesis) system.** Anyone who kills you goes on your revenge list. Kill them back to mark them avenged, and get alerted in chat and with a sound of your choice when they show up again: on a nameplate, as your target or under your mouse.
- **PvP meter.** A compact post-fight meter showing damage dealt and taken and the top spells. It counts player damage only; mobs are ignored. When the game keeps the numbers hidden, it says so.
- **Fight Recap, inside the meter.** Use the Fight recap, Last fights, Top killers and Top killed pages to see the killing blow, assists, damage taken and dealt, and CC / kicks / defensives. Nothing pops up mid-fight; you open it when you want.
- **Works for every class.** Matchup ratings start from defaults for your own class, and each of your characters keeps its own. All ratings can be edited.
- **Info page** that explains every mark and colour, and **Marks page** to pick which raid marker each mark uses or override your class.
- **Nemesis browser** with search, sorting and a manual add / remove.
- **Minimap button and addon compartment entry.** EllesmereUI's minimap button bar picks the button up automatically.
- **Looks native.** Warm metal windows made for Warcraft that follow your EllesmereUI accent, window background and Damage Meters bar texture, and its font if you want. EasyPvP's windows can be moved in EllesmereUI Unlock Mode.

## Compatibility
- Built for the WoW Forever client (12.1 engine, interface 16001).
- Works alongside **EllesmereUI** and **Polestar** without touching their frames. It never re-parents, hooks or overwrites EllesmereUI nameplates, and never touches Polestar's pins or arrow.
- Combat-safe: it respects combat lockdown and guards every secret combat value.

## Commands
| Command | What it does |
|---|---|
| `/epvp` or `/easypvp` | Nemesis browser |
| `/epvp meter` | Toggle the PvP meter |
| `/epvp recap` | Open your last fight |
| `/epvp options` | Settings |
| `/epvp test` / `/epvp test clear` | Demo data, and remove it |
| `/epvp revenge <name>` | Add a revenge target |

## License

All rights reserved, see [LICENSE.txt](LICENSE.txt). The Inter font and the Lucide icons keep their own licenses.
