class_name Sides
extends RefCounted

## Alliance rules:
##   side 1 — player (team 1)
##   side 2 — enemy (team 2) and coalition allies (team 3, orange)
##   side 0 — neutral (team 0)

static func side_of(team: int) -> int:
	match team:
		1: return 1
		2, 3: return 2
		_: return 0

static func hostile(team_a: int, team_b: int) -> bool:
	var a: int = side_of(team_a)
	var b: int = side_of(team_b)
	return a != b and a != 0 and b != 0

static func allied(team_a: int, team_b: int) -> bool:
	return side_of(team_a) == side_of(team_b)
