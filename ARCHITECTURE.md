# War Room — Architecture Quick Reference

See [GAME_GUIDE.md](GAME_GUIDE.md) for the full plain-English walkthrough, GUI scene map, and design notes.

## Scene & System Tree

```
MainMenu (ui/main_menu/main_menu.tscn)
  └── loads -> Game (game/game.tscn)
        ├── Grid            (HexGrid)         hex tilemap, piece table, A*, highlights
        ├── ControlMap      (ControlMap)      territory paint, pockets, cut_off flags
        ├── TerrainManager  (TerrainManager)  mountains, tunnels, line-of-fire
        ├── Board           (Board)           units/cities/trains, spawning, sieges, death
        ├── RailNetwork     (RailNetwork)     rail planning, routes, train deployment
        ├── PathLine        (Line2D)          move/fire hover preview
        ├── Camera2D
        ├── InputController (InputController) clicks, keys, Fire Mode (1), orders
        ├── TurnManager     (TurnManager)     week counter & end-of-turn pipeline
        ├── CardManager     (CardManager)     deck.json, draw loop, triggers, shops
        │     ├── CardResolver (RefCounted)   JSON effect execution
        │     └── CardScripts  (RefCounted)   custom story effect functions
        ├── EnemyAI         (EnemyAI)         opposing purchases & unit orders
        ├── FowManager      (FOWManager)      1-hex unit vision + recon reveals
        ├── ModifierManager (ModifierManager) active stat buffs/debuffs by scope
        ├── WeatherManager  (WeatherManager)  calendar, seasons, weather lifecycle
        └── UI              (ui/ui.tscn)      TopBar, StatsPanel, CardUI, StockBar, dialogs

Autoload: Events (autoload/event_bus.gd) — global signal bus
Helpers:  GameServices (autoload/services.gd), Sides (autoload/sides.gd), IntelGenerator (systems/intel_generator.gd)
```

## Turn Pipeline (`TurnManager.advance_day`)

`day++` → clear recon reveals → scrub grid → unfreeze → `modifiers.tick` → `weather.on_day_tick`
→ scheduled card effects → `enemy_ai.run_turn` → movement (up to 3 passes) + weekly drain
→ combat (simultaneous unit targets + Battleship blind-fire `target_hex`) → resupply
→ `control.weekly_update` + `update_isolation` + `board.check_sieges` → draw & display daily card
→ city income → starvation deaths + cull → coalition victory check → unfreeze → FOW
→ attack locks → intent arrows → HUD refresh.
