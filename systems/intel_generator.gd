extends RefCounted
class_name IntelGenerator

## Composes live intel card text from the actual state of the board.

const TYPE_LABELS := {
	"infantry":  ["infantry company", "infantry companies"],
	"artillery": ["gun battery", "gun batteries"],
	"logistics": ["supply column", "supply columns"],
	"train":     ["train", "trains"],
}

static func generate(report: String, board: Board) -> String:
	match report:
		"recon_report":   return recon_report(board)
		"economy_report": return economy_report(board)
		_:
			push_warning("IntelGenerator: unknown report '%s'" % report)
			return "The report is illegible."

static func war_report(log_lines: Array[String]) -> String:
	if log_lines.is_empty():
		return "FIELD REPORT: The front is quiet. No engagements this week."
	var debug_lines: Array[String] = log_lines.slice(maxi(0, log_lines.size() - 4))
	return "FIELD REPORT:\n— " + "\n— ".join(debug_lines)

static func recon_report(board: Board) -> String:
	var enemy_units: Array[Unit] = []
	for u: Unit in board.units:
		if is_instance_valid(u) and u.team == 2:
			enemy_units.append(u)
	if enemy_units.is_empty():
		return "Recon flights report no enemy formations in the field."

	var counts: Dictionary = board.unit_counts_by_type(2)
	var parts: Array[String] = []
	for t: String in counts:
		parts.append(_count_phrase(t, int(counts[t])))

	var text: String = "Recon counts %s in the field." % _join_natural(parts)
	var anchor: String = _force_anchor(board, enemy_units)
	if anchor != "":
		text += " The largest concentration is near %s." % anchor

	var supply: float = _avg_supply(enemy_units)
	if supply < 0.35:
		text += " Their supply situation looks desperate."
	elif supply < 0.6:
		text += " Prisoners complain of thin rations."
	return text

static func economy_report(board: Board) -> String:
	var enemy_cities: Array[City] = []
	for c: City in board.cities:
		if is_instance_valid(c) and c.team == 2:
			enemy_cities.append(c)
	if enemy_cities.is_empty():
		return "Agents report the enemy holds no cities. Their war is already lost."

	var richest: City = enemy_cities[0]
	var total: int = 0
	for c: City in enemy_cities:
		total += c.get_resources()
		if c.get_resources() > richest.get_resources():
			richest = c

	var est: int = int(round(richest.get_resources() / 100.0) * 100.0)
	var text: String = "Agents behind the lines estimate stockpiles of roughly %d in %s." % [est, richest.name]
	if total >= 1500:
		text += " Their economy can sustain fresh formations."
	elif total <= 600:
		text += " Their depots are running dry."
	return text

static func _count_phrase(type: String, n: int) -> String:
	var labels: Array = TYPE_LABELS.get(type, [type, type + "s"])
	return "%d %s" % [n, labels[0] if n == 1 else labels[1]]

static func _join_natural(parts: Array[String]) -> String:
	match parts.size():
		0: return "nothing"
		1: return parts[0]
		2: return "%s and %s" % [parts[0], parts[1]]
		_: return ", ".join(parts.slice(0, parts.size() - 1)) + " and " + parts[-1]

static func _force_anchor(board: Board, enemy_units: Array[Unit]) -> String:
	if board.cities.is_empty():
		return ""
	var cx: float = 0.0
	var cy: float = 0.0
	for u: Unit in enemy_units:
		var h: Vector2i = u.get_hex()
		cx += h.x
		cy += h.y
	cx /= float(enemy_units.size())
	cy /= float(enemy_units.size())

	var best: City = null
	var best_d: float = INF
	for c: City in board.cities:
		if not is_instance_valid(c):
			continue
		var h: Vector2i = c.get_hex()
		var d: float = absf(h.x - cx) + absf(h.y - cy)
		if d < best_d:
			best_d = d
			best = c
	return best.name if best != null else ""

static func _avg_supply(unit_list: Array[Unit]) -> float:
	var total: float = 0.0
	for u: Unit in unit_list:
		total += float(u.get_resources()) / maxf(1.0, float(u.get_max_resources()))
	return total / float(unit_list.size())
