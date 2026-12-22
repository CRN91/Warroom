extends RefCounted
class_name CardScripts

## Bespoke one-off card effects called via `{ "type": "script", "fn": "<name>" }`.

var s: GameServices

func setup(services: GameServices) -> void:
	s = services

func run(fn: String, ctx: Dictionary) -> void:
	if fn == "" or not has_method(fn):
		push_error("CardScripts: invalid script fn '%s'" % fn)
		return
	call(fn, ctx)

func coalition_landfall(_ctx: Dictionary) -> void:
	s.board.state["coalition_landed"] = true

	s.board.spawn_unit({
		"unit": "infantry", "team": 3, "near": "enemy_capital",
		"unit_type": "dreadnought", "name": "Land Dreadnought 'Sovereign'",
		"max_resources": 400, "fill": true, "tags": ["coalition", "boss"],
		"modifiers": [{ "stat": "attack", "op": "set", "value": 50 }],
	})
	for _i: int in range(2):
		s.board.spawn_unit({ "unit": "infantry", "team": 3, "near": "enemy_capital",
			"fill": true, "tags": ["coalition"] })

	s.card_manager.schedule_effect({ "type": "spawn_unit", "unit": "artillery",
		"team": 3, "near": "enemy_capital", "fill": true, "tags": ["coalition"] }, 1)
	s.card_manager.schedule_effect({ "type": "spawn_unit", "unit": "infantry",
		"team": 3, "near": "enemy_capital", "fill": true, "tags": ["coalition"] }, 1)
	s.card_manager.schedule_effect({ "type": "spawn_unit", "unit": "infantry",
		"team": 3, "near": "enemy_capital", "fill": true, "tags": ["coalition"] }, 2)
	s.card_manager.schedule_effect({ "type": "spawn_unit", "unit": "artillery",
		"team": 3, "near": "enemy_capital", "fill": true, "tags": ["coalition"] }, 2)

	Events.notify("THE COALITION HAS LANDED. Destroy the expedition, or take the capital.")

func harsh_winter(ctx: Dictionary) -> void:
	var weeks: int = int(ctx.get("weeks", 3))
	s.weather.set_weather("winter", [
		{ "id": "winter_freeze", "stat": "move_block", "op": "set", "value": 1,
		  "scope": "ground", "duration_weeks": weeks },
		{ "id": "winter_income", "stat": "city_income", "op": "mul", "value": 0.5,
		  "scope": "all", "duration_weeks": weeks },
	], "harsh_winter")
	Events.notify("Harsh winter: ground frozen, city income halved for %d weeks." % weeks)

func clear_skies(_ctx: Dictionary) -> void:
	s.weather.clear_weather()

func summon_reinforcements(ctx: Dictionary) -> void:
	var count: int = int(ctx.get("count", 1))
	for _i: int in range(count):
		s.board.spawn_unit({ "unit": "infantry", "team": 1, "near": "player_capital" })
	var capital: City = s.board.player_capital()
	if capital != null:
		capital.replenish(int(ctx.get("supplies", 300)))

func elite_commando(_ctx: Dictionary) -> void:
	s.board.spawn_unit({
		"unit": "infantry", "team": 1, "near": "player_capital",
		"unit_type": "commando", "name": "Commando", "max_resources": 160, "fill": true,
		"tags": ["elite"],
		"modifiers": [{ "stat": "attack", "op": "mul", "value": 1.5 }],
	})

func relic_awakens(_ctx: Dictionary) -> void:
	var candidates: Array = s.modifiers.select_pieces(s.board.units, s.board.cities, "player")
	candidates = candidates.filter(func(p: Unit) -> bool: return p.is_combatant())
	if candidates.is_empty():
		return
	var target: Unit = candidates[randi() % candidates.size()]
	target.unit_type = "anomaly"
	target.name = "The Anomaly"
	target.tags = ["anomaly"]
	target.resource_comp.set_max_resources(250)
	target.replenish(250)
	s.modifiers.add_modifier({
		"id": "anomaly_power", "stat": "attack", "op": "mul", "value": 2.0,
		"scope": "unit:%d" % target.get_instance_id(), "source": "relic_awakens",
	})
	s.card_manager.schedule_card("intel_anomaly_grows", 7)

func enemy_offensive(ctx: Dictionary) -> void:
	var weeks: int = int(ctx.get("weeks", 4))
	s.modifiers.add_modifier({
		"id": "enemy_push", "stat": "attack", "op": "mul", "value": 1.5,
		"scope": "enemy", "duration_weeks": weeks, "source": "enemy_offensive",
	})
	s.board.spawn_unit({ "unit": "artillery", "team": 2, "near": "enemy_capital" })

func sabotage_rail(_ctx: Dictionary) -> void:
	var candidates: Array[Vector2i] = []
	for hex: Vector2i in s.rail_network.rail_hexes:
		if not bool(s.rail_network.rail_hexes[hex]["broken"]):
			candidates.append(hex)
	if candidates.is_empty():
		for c: City in s.board.cities:
			if is_instance_valid(c) and c.team == 1:
				c.deplete(60)
		Events.notify("Saboteurs raided your depots in the night.")
		return
	s.rail_network.break_rail_at(candidates[randi() % candidates.size()])

func morale_collapse(ctx: Dictionary) -> void:
	var amount: int = int(ctx.get("amount", 40))
	for p: Unit in s.modifiers.select_pieces(s.board.units, s.board.cities, "player"):
		if p.is_combatant():
			p.deplete(amount)
	Events.notify("Morale collapse: front-line units lose %d supplies." % amount)
