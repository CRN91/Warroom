extends Node
class_name CardManager

## Owns the card deck, deck.json loading, daily intel -> event -> decision cycle,
## board-triggered story cards, paid shop pacing, and scheduled delayed effects.

const DECK_PATH: String = "res://data/deck.json"
const SHOP_SET: String = "supply_offers"
const SHOP_PITY: int = 10      # guarantee a shop if none appeared in N weeks
const SHOP_GAP_MIN: int = 4    # random delay before next paid shop
const SHOP_GAP_MAX: int = 7

var s: GameServices
var resolver: CardResolver
var card_scripts: CardScripts

# Loaded from deck.json
var all_cards: Dictionary = {}   # card_id -> card Dictionary
var sets: Dictionary = {}        # set_name -> set Dictionary

# Live run state
var deck: Array[Dictionary] = []
var scheduled: Array[Dictionary] = []   # [{ on_week: int, effect: Dictionary }]
var watchers: Array[String] = []        # card ids that carry a "trigger"
var fired: Dictionary = {}              # card_id -> true
var tally: Dictionary = {}              # card_id -> int
var battle_log: Array[String] = []      # surfaced in Field Report intel cards

var weeks_since_shop: int = 0
var _shop_ids: Array[String] = []
var _last_shop_id: String = ""

func setup(services: GameServices) -> void:
	s = services
	resolver = CardResolver.new()
	card_scripts = CardScripts.new()
	resolver.setup(s)
	card_scripts.setup(s)

	_load_library()
	for card: Dictionary in _build_starting_deck(["ambient", "story_seeds"]):
		deck.append(card)

	_index_watchers()
	_shop_ids = get_set_card_ids(SHOP_SET)
	_schedule_next_shop()

	Events.city_captured.connect(_on_city_captured)
	Events.railway_established.connect(func(_route_id: int) -> void: notify("rail_established"))
	Events.battle_event.connect(func(msg: String) -> void:
		battle_log.append(msg)
		if battle_log.size() > 8:
			battle_log.pop_front()
	)

# ── Library & deck helpers ────────────────────────────────────────────────────

func _load_library() -> void:
	var file := FileAccess.open(DECK_PATH, FileAccess.READ)
	if file == null:
		push_error("CardManager: could not open %s" % DECK_PATH)
		return
	var json := JSON.new()
	var err: Error = json.parse(file.get_as_text())
	file.close()
	if err != OK:
		push_error("CardManager: JSON parse error: %s" % json.get_error_message())
		return

	sets = json.data["sets"]
	all_cards.clear()
	for set_name: String in sets:
		for card: Dictionary in sets[set_name]["cards"]:
			all_cards[str(card["id"])] = card

func get_card(id: String) -> Dictionary:
	if all_cards.has(id):
		return (all_cards[id] as Dictionary).duplicate(true)
	push_error("CardManager: unknown card id '%s'" % id)
	return {}

func get_set_card_ids(set_name: String) -> Array[String]:
	var ids: Array[String] = []
	if not sets.has(set_name):
		push_error("CardManager: unknown set '%s'" % set_name)
		return ids
	for card: Dictionary in sets[set_name]["cards"]:
		ids.append(str(card["id"]))
	return ids

func _build_starting_deck(chosen_sets: Array[String]) -> Array[Dictionary]:
	var keyed: Array[Dictionary] = []
	for set_name: String in chosen_sets:
		if not sets.has(set_name) or not bool(sets[set_name].get("startable", false)):
			continue
		for card: Dictionary in sets[set_name]["cards"]:
			var w: float = float(card.get("weight", 1.0))
			var k: float = 0.0 if w <= 0.0 else pow(randf(), 1.0 / w)
			keyed.append({ "k": k, "card": card.duplicate(true) })

	keyed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["k"]) > float(b["k"]))
	var result: Array[Dictionary] = []
	for entry: Dictionary in keyed:
		result.append(entry["card"])
	return result

func inject_card(card: Dictionary, position: String = "random") -> void:
	if card.is_empty():
		return
	match position:
		"front": deck.push_front(card)
		"soon":  deck.insert(mini(2, deck.size()), card)
		"back":  deck.push_back(card)
		_:       deck.insert(randi() % (deck.size() + 1), card)

func remove_card_by_id(id: String) -> void:
	for i: int in range(deck.size() - 1, -1, -1):
		if str(deck[i].get("id", "")) == id:
			deck.remove_at(i)

func has_card_id(id: String) -> bool:
	for c: Dictionary in deck:
		if str(c.get("id", "")) == id:
			return true
	return false

# ── Scheduling & triggers ─────────────────────────────────────────────────────

func _index_watchers() -> void:
	watchers.clear()
	for id: String in all_cards:
		if (all_cards[id] as Dictionary).has("trigger"):
			watchers.append(id)

func schedule_effect(effect: Dictionary, after_weeks: int) -> void:
	scheduled.append({ "on_week": s.turn.week + after_weeks, "effect": effect })

func schedule_card(id: String, after_weeks: int, position: String = "soon") -> void:
	schedule_effect({ "type": "inject_cards", "ids": [id], "position": position }, after_weeks)

func check_pending(week: int) -> void:
	_check_week_triggers(week)
	for i: int in range(scheduled.size() - 1, -1, -1):
		if int(scheduled[i]["on_week"]) <= week:
			resolver.resolve([scheduled[i]["effect"]])
			scheduled.remove_at(i)

func _on_city_captured(_city: Node2D, by_team: int, prev_team: int) -> void:
	if by_team == 1:
		var ev: String = "enemy_city_captured" if prev_team == 2 else "neutral_city_captured"
		notify(ev, { "by": 1 })
	else:
		notify("city_lost", { "by": by_team })

func notify(event: String, ctx: Dictionary = {}) -> void:
	var world: Dictionary = _world()
	for id: String in watchers:
		var card: Dictionary = all_cards[id]
		var trig: Dictionary = card.get("trigger", {})
		if str(trig.get("event", "")) != event or fired.has(id):
			continue
		if not _trigger_ctx_matches(trig, ctx) or not _requires_met(card, world):
			continue
		var need: int = int(trig.get("count", 1))
		tally[id] = int(tally.get(id, 0)) + 1
		if int(tally[id]) < need:
			continue
		inject_card(get_card(id), str(trig.get("position", "soon")))
		if bool(trig.get("once", true)):
			fired[id] = true

func _trigger_ctx_matches(trig: Dictionary, ctx: Dictionary) -> bool:
	var reserved := ["event", "position", "once", "count", "requires"]
	for k: Variant in trig.keys():
		var ks: String = str(k)
		if ks in reserved:
			continue
		if str(ctx.get(ks, "")) != str(trig[ks]):
			return false
	return true

func _check_week_triggers(week: int) -> void:
	var world: Dictionary = _world()
	for id: String in watchers:
		var card: Dictionary = all_cards[id]
		var trig: Dictionary = card.get("trigger", {})
		if str(trig.get("event", "")) != "week" or fired.has(id):
			continue
		if int(trig.get("week", 0)) > week or not _requires_met(card, world):
			continue
		inject_card(get_card(id), str(trig.get("position", "soon")))
		fired[id] = true

# ── Drawing & resolving ───────────────────────────────────────────────────────

func doctrine_offer() -> Dictionary:
	return get_card("doctrine_choice")

func draw_daily_card(week: int) -> Dictionary:
	if weeks_since_shop >= SHOP_PITY:
		_force_shop()

	var order := ["intel", "event", "decision"]
	var required: String = order[(week - 1) % 3] if week > 0 else "intel"
	var world: Dictionary = _world()

	var drawn: Dictionary = {}
	for i: int in range(deck.size()):
		var card: Dictionary = deck[i]
		if str(card.get("type", "")) != required or not _requires_met(card, world):
			continue
		deck.remove_at(i)
		drawn = card
		break

	if drawn.is_empty():
		drawn = _filler_card(required)

	if drawn.has("dynamic_text"):
		drawn = drawn.duplicate(true)
		var report_key: String = str(drawn["dynamic_text"])
		if report_key == "war_report":
			drawn["text"] = IntelGenerator.war_report(battle_log)
			battle_log.clear()
		else:
			drawn["text"] = IntelGenerator.generate(report_key, s.board)

	if _is_shop(drawn):
		weeks_since_shop = 0
	else:
		weeks_since_shop += 1
	return drawn

func _filler_card(required: String) -> Dictionary:
	match required:
		"intel":
			if not battle_log.is_empty():
				var text: String = IntelGenerator.war_report(battle_log)
				battle_log.clear()
				return { "id": "filler_war_report", "type": "intel", "text": text, "effects": [] }
			return { "id": "filler_intel", "type": "intel",
				"text": IntelGenerator.generate("recon_report", s.board), "effects": [] }
		"event":
			return { "id": "filler_event", "type": "event",
				"text": "An uneventful week passes on the line.", "effects": [] }
		_:
			return { "id": "filler_decision", "type": "decision",
				"text": "Routine paperwork crosses your desk. Sign it?",
				"choice_a": { "label": "Sign", "effects": [] },
				"choice_b": { "label": "Set aside", "effects": [] } }

func resolve_drawn(card: Dictionary) -> void:
	if str(card.get("type", "")) == "decision":
		return
	if card.has("effects"):
		resolver.resolve(card["effects"])

func resolve_effects(effects: Array) -> void:
	resolver.resolve(effects)

func resolve_choice(card_data: Dictionary, choice: String) -> void:
	if not (choice.begins_with("choice_") and card_data.has(choice)):
		return

	var ch: Dictionary = card_data[choice]
	var cost: int = int(ch.get("cost", 0))
	var effects: Array = ch.get("effects", [])

	if cost > 0 and str(ch.get("pay_from", "pick_city")) == "pick_city":
		var eligible: Array[City] = []
		for c: City in s.board.cities:
			if is_instance_valid(c) and c.team == 1 and c.get_resources() >= cost:
				eligible.append(c)
		if eligible.size() == 1:
			s.board.execute_purchase(eligible[0], cost, effects)
		elif eligible.size() > 1:
			s.ui.show_city_picker(eligible, cost,
				func(city: City) -> void: s.board.execute_purchase(city, cost, effects))
		else:
			Events.notify("No city can afford that.")
	else:
		resolver.resolve(effects)

	if _is_shop(card_data):
		_schedule_next_shop()

# ── Conditions & shops ────────────────────────────────────────────────────────

func _world() -> Dictionary:
	return {
		"week": s.turn.week,
		"season": s.weather.current_season(),
		"unit_count": s.board.units.size(),
		"city_count": s.board.cities.size(),
		"train_count": s.board.trains.size(),
		"train_exists": not s.board.trains.is_empty(),
		"rail_count": s.rail_network.rail_hexes.size(),
		"weather": s.weather.weather_name,
		"by_type": s.board.unit_counts_by_type(),
	}

func _requires_met(card: Dictionary, world: Dictionary) -> bool:
	var req: Dictionary = card.get("requires", {})
	for key: Variant in req.keys():
		if not _one_requirement(str(key), req[key], world):
			return false
	return true

func _one_requirement(key: String, want: Variant, world: Dictionary) -> bool:
	match key:
		"train_exists":  return bool(world["train_exists"]) == bool(want)
		"has_unit_type": return int((world["by_type"] as Dictionary).get(str(want), 0)) > 0
		"chain_active":  return _chain_active(str(want))
		"min_week":       return int(world["week"]) >= int(want)
		"max_week":       return int(world["week"]) <= int(want)
		"weather":       return str(world["weather"]) == str(want)
		"season":        return str(world["season"]) == str(want)
		_:
			if not world.has(key):
				return true
			var have: float = float(world[key])
			if want is Dictionary:
				for op: Variant in (want as Dictionary).keys():
					if not _cmp(have, str(op), float(want[op])):
						return false
				return true
			return have >= float(want)

func _cmp(a: float, op: String, b: float) -> bool:
	match op:
		">=": return a >= b
		"<=": return a <= b
		">":  return a > b
		"<":  return a < b
		"==": return a == b
		"!=": return a != b
	return false

func _chain_active(set_name: String) -> bool:
	for id: String in get_set_card_ids(set_name):
		if has_card_id(id):
			return true
	return false

func _is_shop(card: Dictionary) -> bool:
	return not card.is_empty() and str(card.get("id", "")) in _shop_ids

func _pick_shop_id() -> String:
	var pool: Array[String] = []
	for id: String in _shop_ids:
		if id != _last_shop_id:
			pool.append(id)
	if pool.is_empty():
		pool = _shop_ids
	var pick: String = pool[randi() % pool.size()]
	_last_shop_id = pick
	return pick

func _schedule_next_shop() -> void:
	if _shop_ids.is_empty():
		return
	schedule_card(_pick_shop_id(), randi_range(SHOP_GAP_MIN, SHOP_GAP_MAX), "soon")

func _force_shop() -> void:
	if _shop_ids.is_empty():
		return
	var id: String = _pick_shop_id()
	if not has_card_id(id):
		inject_card(get_card(id), "front")
	weeks_since_shop = 0
