extends Node

## Autoloaded global signal bus 'Event'

const VERSION: String = "v0.1 — preproduction"

# ── Time & weather ────────────────────────────────────────────────────────────
signal week_advanced(week: int)
signal weather_changed(weather_name: String)

# ── World events ──────────────────────────────────────────────────────────────
signal city_captured(city: Node2D, by_team: int, prev_team: int)
signal railway_established(route_id: int)
signal railtrack_broken(hex: Vector2i)
signal railtrack_repaired(hex: Vector2i)

# ── Flow & HUD ────────────────────────────────────────────────────────────────
signal decision_pending(pending: bool)   # true while a decision card blocks End Turn
signal game_over(player_lost: bool, headline: String)
signal toast(message: String)
signal battle_event(message: String)

func notify(message: String) -> void:
	toast.emit(message)

func report(message: String) -> void:
	battle_event.emit(message)
