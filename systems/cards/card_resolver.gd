extends RefCounted
class_name CardResolver

## Applies a card's JSON `effects` array to the game through GameServices.
## For bespoke one-off story logic, use `{ "type": "script", "fn": "..." }`
## and implement the function in card_scripts.gd.

var s: GameServices

func setup(services: GameServices) -> void:
	s = services

func resolve(effects: Array) -> void:
	for effect: Dictionary in effects:
		_resolve_one(effect)

func _resolve_one(effect: Dictionary) -> void:
	var cm: CardManager = s.card_manager
	match str(effect.get("type", "")):
		# Story flags
		"set_state", "game_state":
			s.board.state[effect["key"]] = effect["value"]

		# Modifiers
		"add_modifier":
			s.modifiers.add_modifier(effect)
		"remove_modifier":
			s.modifiers.remove_modifier(str(effect["id"]))
		"remove_modifiers_by_tag":
			s.modifiers.remove_by_tag(str(effect["tag"]))

		# Weather
		"set_weather":
			s.weather.set_weather(str(effect.get("name", "clear")), effect.get("modifiers", []))

		# Deck editing
		"inject_cards":
			var pos: String = str(effect.get("position", "random"))
			var delay: int = int(effect.get("after_weeks", 0))
			for id: String in effect.get("ids", []):
				if delay > 0:
					cm.schedule_card(id, delay, pos)
				else:
					cm.inject_card(cm.get_card(id), pos)
		"remove_cards":
			for id: String in effect.get("ids", []):
				cm.remove_card_by_id(id)
		"add_set":
			var pos: String = str(effect.get("position", "random"))
			for id: String in cm.get_set_card_ids(str(effect["set"])):
				cm.inject_card(cm.get_card(id), pos)
		"remove_set":
			for id: String in cm.get_set_card_ids(str(effect["set"])):
				cm.remove_card_by_id(id)

		# Scheduling
		"delayed_card":
			cm.schedule_card(str(effect["id"]), int(effect["after_weeks"]), str(effect.get("position", "soon")))
		"delayed_effect":
			cm.schedule_effect(effect["effect"], int(effect["after_weeks"]))
		"restore_state":
			cm.schedule_effect(
				{ "type": "set_state", "key": effect["key"], "value": effect["value"] },
				int(effect["after_weeks"])
			)

		# Recon
		"reveal_area":
			var center: Variant = s.board.resolve_center(effect.get("near", "enemy_capital"))
			if center != null:
				var hexes: Array = s.board.HEX.axial_radius(center, int(effect.get("radius", 2)))
				hexes.append(center)
				s.fow.reveal_hexes(hexes)

		# Board changes
		"spawn_unit":
			s.board.spawn_unit(effect)
		"transform_unit":
			s.board.transform_units(effect)
		"grant_resources":
			for p: Unit in _select(effect):
				p.replenish(int(effect.get("amount", 0)))
		"drain_resources":
			for p: Unit in _select(effect):
				p.deplete(int(effect.get("amount", 0)))

		# Stock grants
		"grant_rails":   s.rail_network.player_rail_stock += int(effect.get("amount", 0))
		"grant_train":   s.rail_network.player_train_stock += int(effect.get("amount", 0))
		"grant_tunnels": s.terrain.tunnel_stock += int(effect.get("amount", 0))
		"grant_bridges": pass   # bridges were removed; keep as no-op for JSON compatibility

		# Weighted random outcome
		"random":
			_resolve_random(effect.get("outcomes", []))

		# Custom GDScript hook
		"script":
			cm.card_scripts.run(str(effect.get("fn", "")), effect)

		_:
			push_warning("CardResolver: unknown effect type '%s'" % str(effect.get("type", "")))

func _resolve_random(outcomes: Array) -> void:
	var total: float = 0.0
	for o: Dictionary in outcomes:
		total += maxf(0.0, float(o.get("weight", 1)))
	if total <= 0.0:
		return
	var roll: float = randf() * total
	for o: Dictionary in outcomes:
		roll -= maxf(0.0, float(o.get("weight", 1)))
		if roll <= 0.0:
			var msg: String = str(o.get("text", ""))
			if msg != "":
				Events.notify(msg)
			resolve(o.get("effects", []))
			return

func _select(effect: Dictionary) -> Array:
	var scope: String = str(effect.get("scope", effect.get("selector", "all")))
	return s.modifiers.select_pieces(s.board.units, s.board.cities, scope)
