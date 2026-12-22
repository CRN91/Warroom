extends Node
class_name ModifierManager

## Stores all active buffs/debuffs (from cards and weather) as plain dicts
## and evaluates effective stats on demand:
##   modifiers.get_value("attack", base_damage, unit)

var mods: Array[Dictionary] = []
var current_week: int = 0
var _next_auto: int = 0

func add_modifier(data: Dictionary) -> void:
	if not data.has("stat"):
		push_error("ModifierManager: modifier missing 'stat': %s" % str(data))
		return

	var m: Dictionary = data.duplicate(true)
	m.erase("type")
	if not m.has("op"):    m["op"] = "add"
	if not m.has("value"): m["value"] = 0.0
	if not m.has("scope"): m["scope"] = "all"
	if not m.has("tags"):  m["tags"] = []

	var dur: int = int(m.get("duration_weeks", -1))
	m["expires_on"] = -1 if dur < 0 else current_week + dur
	m.erase("duration_weeks")

	if not m.has("id") or str(m["id"]) == "":
		m["id"] = "%s_%s_%d" % [m["stat"], m["scope"], _next_auto]
		_next_auto += 1

	for i: int in range(mods.size()):
		if mods[i]["id"] == m["id"]:
			mods[i] = m
			return
	mods.append(m)

func remove_modifier(id: String) -> void:
	for i: int in range(mods.size() - 1, -1, -1):
		if str(mods[i]["id"]) == id:
			mods.remove_at(i)

func remove_by_tag(tag: String) -> void:
	for i: int in range(mods.size() - 1, -1, -1):
		if tag in (mods[i].get("tags", []) as Array):
			mods.remove_at(i)

func tick(week: int) -> void:
	current_week = week
	for i: int in range(mods.size() - 1, -1, -1):
		var exp_week: int = int(mods[i]["expires_on"])
		if exp_week != -1 and week >= exp_week:
			mods.remove_at(i)

# ── Queries ───────────────────────────────────────────────────────────────────

func get_value(stat: String, base: float, piece: Node) -> float:
	var add_sum: float = 0.0
	var mul: float = 1.0
	var has_set: bool = false
	var set_val: float = 0.0

	for m: Dictionary in mods:
		if str(m["stat"]) != stat or not _matches(str(m["scope"]), piece):
			continue
		match str(m["op"]):
			"add": add_sum += float(m["value"])
			"mul": mul *= float(m["value"])
			"set":
				has_set = true
				set_val = float(m["value"])

	return set_val if has_set else (base + add_sum) * mul

func is_movement_blocked(piece: Node) -> bool:
	for m: Dictionary in mods:
		if str(m["stat"]) == "move_block" and _matches(str(m["scope"]), piece) and float(m["value"]) > 0.0:
			return true
	return false

func select_pieces(units: Array, cities: Array, scope: String) -> Array:
	var out: Array = []
	for p: Node in units:
		if is_instance_valid(p) and _matches(scope, p):
			out.append(p)
	for c: Node in cities:
		if is_instance_valid(c) and _matches(scope, c) and not (c in out):
			out.append(c)
	return out

# ── Scope matching ────────────────────────────────────────────────────────────

func _matches(scope: String, piece: Node) -> bool:
	if scope == "" or scope == "all":
		return true
	if not is_instance_valid(piece) or not (piece is Unit):
		return false
	var u := piece as Unit

	match scope:
		"player":    return u.team == 1
		"enemy":     return u.team == 2
		"neutral":   return u.team == 0
		"city":      return u is City
		"train":     return u is Train
		"ground":    return not (u is Train) and not (u is City)
		"combatant": return u.is_combatant()
		"supplier":  return not u.is_combatant() and not (u is City)

	if scope.begins_with("team:"): return str(u.team) == scope.substr(5)
	if scope.begins_with("name:"): return str(u.name) == scope.substr(5)
	if scope.begins_with("type:"): return _unit_type(u) == scope.substr(5)
	if scope.begins_with("unit:"): return str(u.get_instance_id()) == scope.substr(5)
	if scope.begins_with("tag:"):  return scope.substr(4) in u.tags
	return false

func _unit_type(u: Unit) -> String:
	if u.unit_type != "": return u.unit_type
	if u is City:      return "city"
	if u is Train:     return "train"
	if u is Infantry:  return "infantry"
	if u is Artillery: return "artillery"
	if u is Logistics: return "logistics"
	return "combatant" if u.is_combatant() else "supplier"

func describe() -> Array[String]:
	var debug_lines: Array[String] = []
	for m: Dictionary in mods:
		var exp_week: int = int(m["expires_on"])
		var dur: String = "perm" if exp_week == -1 else "until w%d" % exp_week
		var sym: String = str({"add": "+", "mul": "x", "set": "="}.get(m["op"], "?"))
		debug_lines.append("%s %s%s [%s] (%s)" % [m["stat"], sym, str(m["value"]), m["scope"], dur])
	return debug_lines
