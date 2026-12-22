extends Node

## Global signal bus (autoloaded as `Events`).
##
## Any script can announce a fact here without holding a reference to who listens:
##   Events.notify("Rail line opened.")             -> shows a toast in the HUD
##   Events.report("3rd Rifles destroyed Enemy.")   -> adds to next Field Report card
##   Events.city_captured.emit(city, by, prev)      -> triggers story cards + cleanup

const VERSION: String = "v0.1 — preproduction"

# ── Time & weather ────────────────────────────────────────────────────────────
signal day_advanced(day: int)
signal weather_changed(weather_name: String)

# ── World events ──────────────────────────────────────────────────────────────
signal city_captured(city: Node2D, by_team: int, prev_team: int)
signal rail_established(route_id: int)
signal rail_broken(hex: Vector2i)
signal rail_repaired(hex: Vector2i)

# ── Flow & HUD ────────────────────────────────────────────────────────────────
signal decision_pending(pending: bool)   # true while a decision card blocks End Turn
signal game_over(player_lost: bool, headline: String)
signal toast(message: String)
signal battle_event(message: String)

func notify(message: String) -> void:
	toast.emit(message)

func report(message: String) -> void:
	battle_event.emit(message)
