extends Node2D
class_name CardManager

const DECK_PATH := "res://systems/card/deck.json"
const TYPES = ["intel", "event", "decision"]
const MAX_OFFICES := 3

var pool: Dictionary = {}
var mandatory_cards: Dictionary = {}
var deck: Array = []
var discarded_cards: Dictionary = {} # card_id -> week drawn

var world_flags: Dictionary = {}
var board
var current_week: int = 0
var num_offices: int = 0
var active_unit = null

func setup(flags: Dictionary, game_board) -> void:
	world_flags = flags
	board = game_board
	_load_library()

func _load_library() -> void:
	var file = FileAccess.open(DECK_PATH, FileAccess.READ)
	if not file:
		push_error("CardManager: could not open deck.json")
		return
	var json = JSON.new()
	var err = json.parse(file.get_as_text())
	file.close()
	if err != OK:
		push_error("CardManager: JSON parse error: %s" % json.get_error_message())
		return

	var sets = json.data["sets"]

	_load_mandatory_cards(sets)

	for card_set in sets:
		for card in sets[card_set]["cards"]:
			if pool.has(card["id"]):
				push_warning("CardManager: duplicate card id '%s'" % card["id"])
			pool[card["id"]] = card

	deck = pool.keys()

func _load_mandatory_cards(sets: Dictionary) -> void:
	if not sets.has("Mandatory"):
		return

	for card in sets["Mandatory"]["cards"]:
		if card.has("week"):
			mandatory_cards[int(card["week"])] = card
		else:
			push_error("CardManager: mandatory card '%s' needs a week" % card["id"])

	sets.erase("Mandatory")

func get_card(id: String) -> Dictionary:
	if pool.has(id):
		return pool[id].duplicate(true)
	push_error("CardManager: unknown id '%s'" % id)
	return {}

func _format_card_text(text: String, context: Dictionary = {}) -> String:
	var out := text
	for key in context:
		out = out.replace("{%s}" % str(key), str(context[key]))
	return out

func _build_variables() -> Dictionary:
	var variables := { "week": current_week }
	if is_instance_valid(active_unit):
		variables.merge(active_unit.get_card_information(), true)
	return variables

# Gets the next card
func next(week: int) -> Dictionary:
	current_week = week
	active_unit = null

	# Mandatory tutorial and end game cards
	if mandatory_cards.has(week):
		var card = mandatory_cards[week]
		mandatory_cards.erase(week)
		discarded_cards[card["id"]] = week
		return card

	var required_type = TYPES[week % 3]
	var candidates: Array = []
	var candidate_units: Dictionary = {} # card_id -> matched unit
	var total_base_weight: float = 0.0

	for card_id in deck:
		var card = pool[card_id]

		# Filter by type
		if card.get("type", "") != required_type:
			continue

		var base_weight = card.get("base_weight", 0.0)
		if base_weight <= 0.0:
			continue

		# Filter by 'requires' list
		if not _check_requires(card.get("requires", [])):
			continue

		# Skip real intel_marker cards if no matching hidden enemy exists to report
		if not _has_valid_intel_targets(card):
			continue

		# Filter by 'target_unit'
		if card.has("target_unit"):
			var matches: Array = board.find_matching_units(card["target_unit"])
			if matches.is_empty():
				continue
			# Assign a unit if applicable one found
			candidate_units[card_id] = matches.pick_random()

		candidates.append(card_id)
		total_base_weight += base_weight

	if candidates.is_empty():
		return {}

	# Random weighted card pick
	var roll := randf() * total_base_weight
	var running := 0.0
	for card_id in candidates:
		running += pool[card_id].get("base_weight", 0.0)
		if roll <= running:
			if not bool(pool[card_id].get("repeatable", false)):
				deck.erase(card_id)
			discarded_cards[card_id] = current_week
			active_unit = candidate_units.get(card_id, null)
			var card: Dictionary = pool[card_id].duplicate(true)
			var variables := _build_variables()
			card["text"] = _format_card_text(card.get("text", ""), variables)
			for choice in card.get("choices", []):
				choice["label"] = _format_card_text(choice.get("label", ""), variables)
			return card

	return {}

func _check_requires(requires: Array) -> bool:
	for flag in requires:
		if not _check_flag(flag):
			return false
	return true

func _has_valid_intel_targets(card: Dictionary) -> bool:
	for action in card.get("actions", []):
		if action is Dictionary and action.get("type", "") == "intel_marker" and not bool(action.get("fake", false)):
			if not board.has_hidden_enemy(str(action.get("unit_type", ""))):
				return false
	return true

func _check_flag(requirement: String) -> bool:
	var invert := requirement.begins_with("!")
	var parts := requirement.trim_prefix("!").split(":")
	var flag := parts[0]
	var min_age := int(parts[1]) if parts.size() > 1 else 0

	var active = world_flags.has(flag) and (current_week - world_flags[flag] >= min_age)
	return active != invert

func _check_conditions(conditions: Array) -> bool:
	for cond in conditions:
		if not _check_condition(cond):
			return false
	return true

func _check_condition(cond) -> bool:
	# Unit filter dictionary (same keys as "target_unit": resources, tags, near_piece, near_terrain, etc.)
	if cond is Dictionary:
		return is_instance_valid(active_unit) and board.unit_matches_filter(active_unit, cond, 0)

	var text := str(cond).strip_edges()

	# Unit tag shorthand ("tag:veteran" or "!tag:veteran")
	if text.begins_with("tag:") or text.begins_with("!tag:"):
		if not is_instance_valid(active_unit):
			return false
		var invert := text.begins_with("!")
		var tag_name := text.trim_prefix("!").substr(4)
		return active_unit.has_tag(tag_name) != invert

	# Unit stat comparison shorthand (e.g. "resources >= 40", "weeks >= 5", "attacks_made > 0")
	for op in [">=", "<=", "!=", "==", ">", "<"]:
		var idx := text.find(op)
		if idx != -1:
			if not is_instance_valid(active_unit):
				return false
			var stat_name := text.substr(0, idx).strip_edges()
			var target_val := int(text.substr(idx + op.length()).strip_edges())
			var actual_val = _get_unit_stat(active_unit, stat_name)
			if actual_val == null:
				return false
			match op:
				">=": return actual_val >= target_val
				"<=": return actual_val <= target_val
				"!=": return actual_val != target_val
				"==": return actual_val == target_val
				">": return actual_val > target_val
				"<": return actual_val < target_val

	# Default: world_flags check (supports "!" and ":age")
	return _check_flag(text)

func _get_unit_stat(unit, stat_name: String):
	match stat_name:
		"resources": return unit.get_resources()
		"weeks": return unit.weeks
		"attacks_made": return unit.attacks_made
		"times_attacked": return unit.times_attacked
		"hexes_moved": return unit.hexes_moved
	push_error("CardManager: unknown unit stat '%s'" % stat_name)
	return null

# Resolves cost, actions, flags, and optional branching outcomes for a card or choice
# Returns formatted follow-up text if a matching outcome includes "text"
func resolve(options: Dictionary) -> String:
	if options.has("cost"):
		board.pay_cost(int(options["cost"]))
	if options.has("actions"):
		_resolve_actions(options["actions"])
	if options.has("flags"):
		_resolve_flags(options["flags"])

	if options.has("outcomes"):
		for outcome in options["outcomes"]:
			if not (outcome is Dictionary):
				continue
			var matched := false
			if outcome.has("if"):
				matched = _check_conditions(outcome["if"])
			elif bool(outcome.get("else", false)):
				matched = true

			if matched:
				if outcome.has("actions"):
					_resolve_actions(outcome["actions"])
				if outcome.has("flags"):
					_resolve_flags(outcome["flags"])
				if outcome.has("text"):
					return _format_card_text(str(outcome["text"]), _build_variables())
				return ""

	return ""

func _resolve_actions(actions: Array) -> void:
	for action in actions:
		if action is Dictionary:
			match action.get("type", ""):
				"spawn":
					board.spawn_unit(action)
				"tag":
					if is_instance_valid(active_unit) and action.has("tag"):
						active_unit.add_tag(str(action["tag"]))
				"untag":
					if is_instance_valid(active_unit) and action.has("tag"):
						active_unit.remove_tag(str(action["tag"]))
				"modify_unit":
					var target = _resolve_action_unit(action)
					if target != null:
						board.modify_unit(target, action)
				"modify_hex":
					board.modify_hex(action, active_unit)
				"intel_marker":
					board.place_intel_marker(action)
				_:
					push_error("CardManager: unknown action '%s'" % action.get("type", ""))

func _resolve_action_unit(action: Dictionary):
	if not action.has("target"):
		return active_unit if is_instance_valid(active_unit) else null

	var target = action["target"]
	if target is Dictionary:
		var matches: Array = board.find_matching_units(target)
		return matches.pick_random() if not matches.is_empty() else null

	var target_name := str(target)
	if target_name == "active_unit":
		return active_unit if is_instance_valid(active_unit) else null
	if target_name == "player_capital":
		return board.player_capital
	if target_name == "enemy_capital":
		return board.enemy_capital

	for unit in board.units:
		if unit.unit_name == target_name or unit.name == target_name:
			return unit
	return null
					
func _resolve_flags(flags: Array) -> void:
	for flag in flags:
		var flag_name := str(flag)
		if flag_name == "office":
			if num_offices < MAX_OFFICES:
				num_offices += 1
				if num_offices >= MAX_OFFICES:
					world_flags["max_offices"] = current_week
			continue
		if flag_name == "!office":
			num_offices = maxi(0, num_offices - 1)
			if num_offices < MAX_OFFICES:
				world_flags.erase("max_offices")
			continue
		if flag_name.begins_with("!"):
			world_flags.erase(flag_name.substr(1))
		else:
			world_flags[flag_name] = current_week
