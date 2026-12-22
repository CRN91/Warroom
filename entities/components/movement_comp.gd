extends Node
class_name Movement

## Tracks a piece's hex position, one-step movement, withdrawal fire,
## and manual / auto-goal pathfinding.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")

var HEX = HEXGRID.new()
var piece: Unit
var hex: Variant = null      # Vector2i once placed on the board, null before placement
var goal: Variant = null     # Vector2i auto-goal (re-routes around traffic)
var path: Array[Vector2i] = []   # manual Shift+click waypoints
var _held_turns: int = 0

func _ready() -> void:
	piece = get_parent() as Unit

func get_hex() -> Variant:
	return hex

# ── Grid placement & stepping ─────────────────────────────────────────────────

func set_hex(new_hex: Vector2i, grid: HexGrid) -> void:
	grid.set_piece(new_hex, piece)
	if hex != null:
		grid.set_piece(hex, null)
	hex = new_hex
	piece.position = grid.get_hex_pos(new_hex)

func force_hex(new_hex: Vector2i, grid: HexGrid) -> void:
	if hex != null:
		grid.set_piece(hex, null)
	hex = new_hex
	grid.set_piece(new_hex, piece)
	piece.position = grid.get_hex_pos(new_hex)

func move_to(new_hex: Vector2i, grid: HexGrid) -> bool:
	if not grid.Grid.has(new_hex):
		return false

	# Initial placement does not spend the daily action
	if hex == null:
		if grid.get_piece(new_hex) != null:
			return false
		set_hex(new_hex, grid)
		return true

	if piece.is_frozen():
		return false
	if not (new_hex in HEX.axial_neighbours(hex)):
		return false
	if grid.get_piece(new_hex) != null:
		return false

	var old_hex: Vector2i = hex
	grid.disable_hex(new_hex)
	set_hex(new_hex, grid)
	piece.freeze()
	_withdrawal_fire(old_hex, new_hex, grid)
	return true

func _withdrawal_fire(old_hex: Vector2i, new_hex: Vector2i, grid: HexGrid) -> void:
	for adj: Vector2i in HEX.axial_neighbours(old_hex):
		if not grid.Grid.has(adj):
			continue
		var enemy := grid.get_piece(adj) as Unit
		if enemy == null or not Sides.hostile(piece.team, enemy.team) or not enemy.is_combatant():
			continue
		if int(HEX.axial_distance(enemy.get_hex(), new_hex)) <= 1:
			continue   # still adjacent — not disengaging

		var dmg: int = int(round(enemy.get_damage() * 0.5))
		if dmg > 0:
			piece.deplete(dmg)
			if piece.team == 1:
				Events.report("%s took %d withdrawal fire from %s." % [piece.name, dmg, enemy.name])
			elif enemy.team == 1:
				Events.report("%s caught %s withdrawing — %d damage." % [enemy.name, piece.name, dmg])
		return

# ── Orders & pathing ──────────────────────────────────────────────────────────

func set_goal(target_hex: Vector2i) -> void:
	path.clear()
	goal = target_hex
	_held_turns = 0

func clear_movement() -> void:
	goal = null
	path.clear()
	_held_turns = 0

func get_next_step(grid: HexGrid) -> Variant:
	## Shared helper used by both movement execution and intent-arrow drawing.
	if hex == null:
		return null
	if not path.is_empty():
		return path[0]
	if goal == null or hex == goal:
		return null

	var astar_path: Array[Vector2i] = _route_to_goal(grid)
	return astar_path[1] if astar_path.size() > 1 else null

func process_movement(grid: HexGrid) -> void:
	if not path.is_empty():
		_manual_pathing(grid)
	elif goal != null:
		_auto_pathing(grid)

func _route_to_goal(grid: HexGrid) -> Array[Vector2i]:
	# 1. Prefer routing around other pieces
	grid.sync_pathing([hex, goal])
	var astar_path: Array[Vector2i] = grid.get_map_path(hex, goal)
	grid.sync_pathing()

	# 2. If boxed in, fall back to routing through non-city units
	if astar_path.size() < 2:
		var passable: Array = [hex, goal]
		for h: Vector2i in grid.Grid:
			var p: Node2D = grid.get_piece(h)
			if p != null and not (p is City):
				passable.append(h)
		grid.sync_pathing(passable)
		astar_path = grid.get_map_path(hex, goal)
		grid.sync_pathing()

	return astar_path

func _auto_pathing(grid: HexGrid) -> void:
	if hex == goal:
		clear_movement()
		return

	var astar_path: Array[Vector2i] = _route_to_goal(grid)
	if astar_path.size() <= 1:
		if piece.team == 1:
			Events.notify("%s: no route to its destination. Orders cleared." % piece.name)
		clear_movement()
		return

	var next_hex: Vector2i = astar_path[1]
	var blocker := grid.get_piece(next_hex) as Unit
	if blocker == null:
		if move_to(next_hex, grid):
			_held_turns = 0
	elif blocker is City or Sides.hostile(piece.team, blocker.team):
		clear_movement()
	else:
		_held_turns += 1
		if _held_turns == 3 and piece.team == 1:
			Events.notify("%s is held up — friendly units are blocking its route." % piece.name)

func _manual_pathing(grid: HexGrid) -> void:
	var next_hex: Vector2i = path[0]
	var blocker := grid.get_piece(next_hex) as Unit

	if blocker == null:
		if move_to(next_hex, grid):
			path.pop_front()
			_held_turns = 0
	elif blocker is City or Sides.hostile(piece.team, blocker.team):
		clear_movement()
	else:
		_held_turns += 1
		if _held_turns >= 2:
			var dest: Vector2i = path.back()
			grid.sync_pathing([hex, dest])
			var detour: Array[Vector2i] = grid.get_map_path(hex, dest)
			grid.sync_pathing()
			if detour.size() > 1:
				path = detour.slice(1)
				_held_turns = 0
				if piece.team == 1:
					Events.notify("%s is rerouting around friendly traffic." % piece.name)
			elif _held_turns == 2 and piece.team == 1:
				Events.notify("%s is held up — friendly units are blocking its route." % piece.name)
