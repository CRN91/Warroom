# War Room — Game Guide, Codebase Map & Design Ideas

This guide explains what **War Room** is, how every system in the simplified codebase works in plain English, which Godot scenes you can edit visually in the GUI, and concrete ideas for making the game more fun as you iterate.

---

## 1. What the Game Is About

**War Room** is a 1940s tabletop strategy roguelite mixing:
- **Reigns** — a weekly card feed on the right (`Intel → Event → Decision`) where choices have delayed consequences and branching storylines.
- **FTL** — a short, tense run with scarce resources, no open unit shop (reinforcements arrive via occasional paid shop cards), named renameable divisions that earn veterancy, and a looming endgame threat (**the Coalition expedition** arriving at Week 52).
- **Mini Metro** — a hub-and-spoke supply network. Your capital produces most of your supplies (`80/wk`), while captured towns produce a trickle (`5/wk`) and act as forward depots. Engineers lay rail lines and trains automatically haul supplies from your capital to forward towns.
- **Battleship** — tight 1-hex Fog of War combined with long-range blind-fire artillery. You can order artillery to bombard *any* hex within range next turn without seeing whether an enemy is actually standing there.

### Win & Loss Conditions
- **Win** by capturing the enemy capital (`Veslograd`), **or** by surviving and destroying the Coalition expedition (orange Team 3 + the *Land Dreadnought 'Sovereign'*) when it lands at Week 52.
- **Lose** if your capital (`Aldermark`) falls.

### Core Controls
| Input | Action |
|---|---|
| **Left Click** | Select a friendly unit/city, set a move goal, attack a visible enemy, or transfer supplies to an adjacent ally |
| **Shift + Click** | Append exact movement waypoints |
| **Click Selected Unit** | First click cancels orders; second click deselects |
| **Right Click / Esc** | Cancel Fire Mode → cancel rail plan → deselect |
| **`1` or Fire Mode button** | Toggle **Fire Mode** — click any hex in range to order a strike for next turn (works blind through fog!) |
| **`M` / `F`** | Clear movement orders / clear attack target |
| **`R`** | Plan rail on hovered hex (requires Engineers nearby and rail stock) |
| **`T`** | Commit planned rail line (extends an adjacent line, or opens a new line if you have a Train in stock) |
| **`F3`** | Toggle debug overlay (weather, active modifiers, remaining deck size) |

---

## 2. How the Codebase Works (Plain English)

Think of the project in **four clean layers**:

### Layer A — Global Helpers (`autoload/`)
1. **`Events` (`autoload/event_bus.gd`)** — *The announcement board.*
   - Autoloaded globally as `Events` (in `project.godot`).
   - Instead of every script needing direct references to `UIManager` or `CardManager`, any script can call:
     - `Events.notify("Rail line opened.")` → pops up a toast in the HUD.
     - `Events.report("3rd Rifles destroyed Enemy.")` → adds a line to the next Field Report intel card.
     - `Events.city_captured.emit(city, by_team, prev_team)` → tells `CardManager` to trigger capture story cards and tells `Board` to clear stale attack locks.
     - `Events.game_over.emit(player_lost, headline)` → tells `TurnManager` to pause and show the Victory/Defeat screen.
2. **`GameServices` (`autoload/services.gd`)** — *The phonebook.*
   - Built once in `Game._ready()`. Holds typed references to every manager (`s.grid`, `s.board`, `s.turn`, `s.ui`, `s.card_manager`, etc.) and is passed into each system via `setup(s)`.
   - Units do **not** use `GameServices`; `Board` hands each unit only the 3 things it needs (`grid`, `modifiers`, `terrain`).
3. **`Sides` (`autoload/sides.gd`)** — *Who is allied with whom.*
   - Team `1` = Player (side 1). Teams `2` (Enemy) and `3` (Coalition) = side 2. Team `0` = Neutral.
   - All combat, targeting, and siege code checks `Sides.hostile(a, b)` so Coalition troops never fight the Enemy.

### Layer B — The Board & World (`game/`, `systems/board/`, `systems/terrain_manager.gd`)
- **`Game` (`game/game.tscn` + `game.gd`)** — The starting point for a run. Builds `GameServices`, generates 1–3 towns and mountains, spawns capitals + enemy starting forces, and asks `TurnManager` to show the opening Doctrine card (which spawns your starting army).
- **`HexGrid` (`systems/board/grid.gd`)** — Builds the pointy-top hex map (radius 4), stores what piece is on each axial `Vector2i` hex, runs `AStar2D` pathfinding, and draws hover/selection highlights. Rebuilds its `TileSet` from the PNGs in `assets/` at startup so you can swap tile art at any resolution without Godot dropping tiles.
- **`ControlMap` (`systems/board/control_map.gd`)** — Draws the soft green/red/grey territory overlay and front line using multiply blending. Every week, combat units and cities project control onto their hex + 6 neighbours; empty pockets flip; units/cities cut off from their capital get flagged `cut_off` (cut-off empty towns surrender after 3 weeks).
- **`TerrainManager` (`systems/terrain_manager.gd`)** — Generates impassable mountains (which also block ranged line of fire) with soft-lock protection so cities can never be walled in, and lets Engineers build rail tunnels through mountains.
- **`FOWManager` (`systems/board/fow_manager.gd`)** — Hides enemy pieces and rail unless within 1 hex of a player unit, on a player city, or inside a temporary recon-flight reveal.
- **`Board` (`systems/board/board.gd`)** — Single owner of `units`, `cities`, and `trains`. Handles all spawning, unit naming, card transformations, sieges, and deaths.
- **`RailNetwork` (`entities/infrastructure/rail/rail_network.gd`)** — Your rewritten rail planner/builder: `R` plans tracks near Engineers, `T` commits or extends a route and spawns a `Train`.

### Layer C — The Turn Loop, Input & AI (`systems/`)
- **`TurnManager` (`systems/turn_manager.gd`)** — Runs the weekly pipeline when you click **End Turn**:
  1. Advance `day` (+1 week) and clear temporary recon reveals.
  2. Tick `ModifierManager` (expire timed buffs/debuffs) and `WeatherManager`.
  3. Fire any scheduled delayed card effects.
  4. Run `EnemyAI.run_turn()` (buys a unit every 4th week if surplus allows; orders enemy combat/artillery/logistics).
  5. **Movement** (up to 3 passes so columns can step into vacated hexes; weekly supply drain ticks).
  6. **Combat** (simultaneous: resolves both locked unit targets and Battleship blind-fire `target_hex` strikes; wrecks rail under fire).
  7. **Resupply** (automatic flow: Cities `rank 3` → Engineers/Trains `rank 2` → Combat units `rank 1`).
  8. **Territory & Sieges** (`ControlMap.weekly_update()`, `update_isolation()`, `Board.check_sieges()`).
  9. **Draw Daily Card** (`intel → event → decision` cycle; decision cards lock End Turn until answered).
  10. **City Income, Starvation & Cleanup**, then refresh FOW, attack locks, intent arrows, and HUD.
- **`InputController` (`systems/input_controller.gd`)** — Translates clicks and hotkeys into selection, movement orders, Fire Mode blind-fire orders, Engineer tunnel/rail repairs, and the green/yellow/red preview line.
- **`CardManager` (`systems/cards/card_manager.gd`)** — Loads `res://data/deck.json`, manages the draw pile, watches board triggers (`city_captured`, `railway_established`, `day`), paces paid shop offers (every 4–7 weeks, pity at 10), and delegates effects to `CardResolver` and bespoke scripts in `CardScripts`.
- **`ModifierManager` (`systems/modifier_manager.gd`)** — Stores all buffs/debuffs (`attack`, `city_income`, `move_block`) as plain dictionaries scoped to `"player"`, `"enemy"`, `"ground"`, `"type:infantry"`, `"unit:<id>"`, etc.
- **`WeatherManager` (`systems/weather_manager.gd`)** — Tracks the calendar (starting in spring, +7 days per turn) and applies/expires weather modifier bundles.
- **`IntelGenerator` (`systems/intel_generator.gd`)** — Generates live recon, economy, and combat Field Report text from the actual board state.

### Layer D — Units & Components (`entities/`)
Every piece inherits `Unit` (`entities/unit.gd`) and composes small child nodes editable right in each `.tscn` scene's Inspector:
- `Movement` (`movement_comp.gd`) — Hex coordinate, one-step movement, withdrawal fire, A* auto/manual pathing.
- `Resources` (`resources_comp.gd`) — `MAX_RESC`, `replenish_rate`, `deplete_rate`. Supplies **are** health.
- `Resupply` (`resupply_comp.gd`) — `supplier_rank` (3 = City, 2 = Engineers/Train, 1 = Combatant), `supplier_reserve`.
- `Attack` (`attack_comp.gd`) — `damage`, `attack_range`, `attack_cost` (shells spent per shot, even on a miss!).

---

## 3. Godot GUI Scene Map (What You Can Edit Visually)

All UI layout, panels, bars, dialogs, and styling now live in proper `.tscn` scenes and a shared theme — **not** buried in GDScript:

| Scene / Resource | What It Controls |
|---|---|
| `ui/warroom_theme.tres` | **Global HUD Theme** — edit panel backgrounds, corner radii, button colors, and default progress bar styling in one place. |
| `ui/main_menu/main_menu.tscn` | Title screen + built-in Controls popup (`main_menu.gd` is 24 lines). |
| `ui/ui.tscn` | Complete in-game HUD: `TopBar`, `MenuButton`, `StatsPanel`, `CardUI`, `StockBar`, `FireModeBanner`, `EndTurnButton`, `ToastBox`, `VersionLabel`, `DebugLabel`, and the 3 modal dialogs. |
| `ui/hud/stats_panel.tscn` | Selected unit/city inspector: clickable name button, supply bar, 3 veterancy progress bars, status labels, and `Fire Mode (1)` toggle button. |
| `systems/cards/card.tscn` | Daily Reigns-style card panel (border style, margins, type/body labels, choice buttons, dismiss hint). |
| `ui/dialogs/rename_dialog.tscn` | Rename unit/city popup. |
| `ui/dialogs/city_picker.tscn` | Pick which city pays for a decision card. |
| `ui/dialogs/game_over.tscn` | Victory / Defeat overlay. |
| `entities/units/infantry/infantry.tscn` | Infantry (`MAX_RESC=100`, `deplete_rate=3`, `damage=20`, `attack_range=1`) + visual `ResourceBar`. |
| `entities/units/artillery/artillery.tscn` | Artillery (`MAX_RESC=90`, `deplete_rate=3`, `damage=30`, `attack_cost=5`, `attack_range=3`) + visual `ResourceBar`. |
| `entities/units/logistics/logistics.tscn` | Engineers (`MAX_RESC=120`, `deplete_rate=1`, `supplier_rank=2`, `supplier_reserve=20`) + visual `ResourceBar`. |
| `entities/units/train/train.tscn` | Train (`MAX_RESC=100`, `deplete_rate=1`, `supplier_rank=2`) + visual `ResourceBar`. |
| `entities/infrastructure/city/city.tscn` | City (`supplier_rank=3`) + visual `ResourceBar`. |
| `entities/infrastructure/rail/rail.tscn` | Rail track sprite (unused Movement/Resources junk removed). |
| `game/game.tscn` | Main gameplay scene wiring all managers, grid, camera, and `UI`. |

---

## 4. What Was Simplified & Fixed

1. **Moved all procedural UI into Godot `.tscn` scenes**:
   - `ui_manager.gd` shrank from **568 lines → ~175 lines** (zero `StyleBoxFlat.new()`, zero `_build_*()` code UI).
   - Split out visual scenes: `warroom_theme.tres`, `stats_panel.tscn`, `rename_dialog.tscn`, `city_picker.tscn`, `game_over.tscn`, and moved `card.gd` styling into `card.tscn`.
   - Moved unit `ResourceBar` sizing/styling and `resource_local_to_scene` shader materials into the unit `.tscn` scenes (and fixed the duplicate root `ShaderMaterial` in `infantry.tscn`).
2. **Removed dead code & empty wrapper files**:
   - Stripped ~280 lines of dead river/bridge code from `terrain_manager.gd` (439 → ~165 lines).
   - Deleted 13 redundant/orphan files: `controls_overlay.gd`, `card_manager.tscn`, `card_library.tscn/gd`, `card_resolver.tscn`, `deck.tscn/gd`, `enemy_ai.tscn`, `movement_comp.tscn`, `resources_comp.tscn`, `grid.tres`.
   - Merged tiny `Deck` and `CardLibrary` wrappers directly into `CardManager`; made `CardResolver` and `CardScripts` clean `RefCounted` classes.
   - Kept your rewritten `rail_network.gd` and `main_menu` layout intact!
3. **Finished the Battleship Blind-Fire Artillery Mechanic**:
   - Pressing `1` (or clicking **Fire Mode** in `StatsPanel`) enters Fire Mode with a red banner and a direct red targeting line (bright red = valid shot, dim = out of range or blocked by mountain).
   - Clicking a hex queues `target_hex` to fire **next turn** (on End Turn), instead of firing immediately mid-turn.
   - On End Turn, if an enemy is standing on that hex, they take damage (and if destroyed in fog, your next Field Report confirms a kill!). If empty, the shell misses silently and still spends `attack_cost` (set to `5` on `artillery.tscn` — tweak freely in the Inspector!).
   - Clicking a fogged enemy outside Fire Mode now treats the hex as empty ground so you can't accidentally probe Fog of War.
4. **Bugs Fixed**:
   - **Infinite-loop freeze in `UIManager.show_toast()`**: previously called `queue_free()` in a `while get_child_count() > 4:` loop without `remove_child()`, freezing the game if >4 toasts fired in one turn!
   - **Keypress crash in `InputController`**: removed leftover call to deleted `s.ui.help_visible()`.
   - **Enemy unit spawning for player in `deck.json`**: fixed `doctrine_choice` `choice_c` which had `"team": 2` on one of the player's starting Engineers.
   - **All towns starting green**: after rivers were removed, `terrain.territory` was empty so every town defaulted to player team `1`. Towns now split fairly by proximity to each capital (equidistant starts neutral).
   - **Zero startup warnings/errors**: eliminated ~35 invalid-UID warnings and 3 `grid.tres` TileSet errors on load.

---

## 5. Ideas to Make War Room Way More Fun

Since you're still shaping the core fun loop, here are focused, high-impact ideas that play directly to War Room's strengths (and stay easy to prototype in this clean codebase):

### A. Lean Hard Into "Battleship + War Room Intel" (Your Standout Hook!)
Most hex wargames have either full visibility or boring fog. Combining **Reigns intel cards** with **blind-fire artillery** is a *genuinely unique* core hook:
1. **Map Grid Coordinates (A1–G7)** — Draw subtle map-table coordinates along the board edge (or show `"Hex C4"` in a tiny corner hover label). Then your Intel cards can give **real Battleship clues**:
   - *"Radio intercept: enemy supply column moving near **D3**."*
   - *"Acoustic listening posts heard enemy guns firing from **C2** or **D2**."*
   - *"Informant reports Veslograd is stockpiling for an offensive."*
   Suddenly you're *actually playing a war room commander* — reading dispatches, deducing where the enemy is hiding, and dropping artillery barrages onto coordinates!
2. **Unreliable / Conflicting Intel** — Matches your README ("be careful who you trust!"). Give certain informants a reliability rating or shady faction: a double agent feeds you coordinates that are 1 hex off, or lures your guns into wasting shells on empty mud while the real push hits your flank!
3. **Shoot-and-Scoot Counter-Battery** — Let enemy artillery fire blind at hexes where *your* units were last seen or recently fired from. That creates an awesome cat-and-mouse duel where moving your battery after shelling actually saves its life.
4. **Recon Flight / Spotter Synergy** — A cheap "Flare / Recon Pass" card (or a fragile Scout unit with vision 2) temporarily reveals a cluster of hexes for 1 turn — letting you line up devastating artillery strikes before the fog closes back in.

### B. Make Each Unit Type Feel Distinct & Essential
Right now Infantry and Artillery are mostly "short-range 20 dmg" vs "long-range 30 dmg". One simple rule per unit creates a real rock-paper-scissors puzzle:
- **Infantry — Dig In (Entrench)**: If an Infantry unit doesn't move for a turn, it digs in and takes **half damage from other Infantry**, *but* takes **full damage from Artillery**. Now you can't just throw infantry at infantry — you *need* artillery to crack a fortified line!
- **Artillery — Shell Hungry**: Keep `attack_cost` meaningful (e.g., `5–10` supplies per volley). Artillery can dominate the map *only* if your supply chain feeds it.
- **Engineers & Trains — The Real Backbone**: Give Engineers a visible **"Build Depot / Fortify"** or make towns a bit hungrier so building a 4-hex rail line from `Aldermark` to your front-line town feels like a huge strategic milestone (and losing a rail hex to artillery or saboteurs is an instant crisis!).

### C. Tighter Card ↔ Board Connection
- **Map Pings on Cards**: When an intel/event card references a city or hex, pulse a subtle ring on that hex so the player's eyes immediately connect the story card to the map table.
- **Tactile "End Turn" Resolution**: Even a 0.2s `create_tween()` sliding units to their new hex + a quick red/orange flash sprite on shelled hexes (even empty ones, showing a dirt plume vs a bigger boom if you're close enough to hear/see it!) will make pressing End Turn feel 10× more dramatic and readable.
- **Shorten the Coalition Clock or Add Mid-Run Milestones**: 52 weeks is long for a 20-minute session! Testing a **30–36 week** Coalition arrival (with an early vanguard skirmish around Week 18) will make every single turn feel urgent, just like the Rebel Fleet in FTL.

### D. Easy Next Experiments in Godot
Because everything is now modular and Inspector-driven, you can test these tweaks in seconds:
- Tune artillery `damage`, `attack_range`, and `attack_cost` directly on `Artillery/Attack` in `artillery.tscn`.
- Restyle the whole HUD in `ui/warroom_theme.tres` (try a warm parchment/olive-drab 1940s map-table palette!).
- Add new story cards or Battleship-clue intel cards in `data/deck.json` without touching a line of GDScript.
