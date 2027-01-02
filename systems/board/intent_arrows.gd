extends Node2D
class_name IntentArrows

# Draws queued move arrows and attack crosshairs for all player units on top of the board
const MOVE_COLOUR := Color(0.27, 0.93, 0.0, 0.9)
const ATTACK_COLOUR := Color(0.9, 0.1, 0.1, 0.9)

var board: Board
var grid

func setup(param_board: Board, param_grid) -> void:
	board = param_board
	grid = param_grid

func refresh() -> void:
	queue_redraw()

func _draw() -> void:
	if board == null or grid == null:
		return

	var idle_hexes: Dictionary = {}
	for unit in board.units:
		if not unit.is_allied or not unit.can_move() or unit.get_hex() == null:
			continue

		var start_pos: Vector2 = grid.get_hex_pos(unit.get_hex())

		# 1. Queued attack (blind-fire hex or locked target)
		if unit.attack_comp:
			if unit.attack_comp.has_blind_order():
				_draw_attack(start_pos, grid.get_hex_pos(unit.attack_comp.target_hex))
				continue
			elif unit.attack_comp.target != null and is_instance_valid(unit.attack_comp.target) and unit.attack_comp.target.get_hex() != null:
				_draw_attack(start_pos, grid.get_hex_pos(unit.attack_comp.target.get_hex()))
				continue

		# 2. Queued movement (next step along manual path or auto destination)
		if unit.movement_comp.destination != null and idle_hexes.is_empty():
			idle_hexes = board.get_idle_unit_hexes()
		var next_hex = unit.movement_comp.get_next_step(grid, idle_hexes)
		if next_hex != null:
			_draw_move(start_pos, grid.get_hex_pos(next_hex))

func _draw_move(from_pos: Vector2, to_pos: Vector2) -> void:
	var offset := to_pos - from_pos
	var tip := from_pos + offset * 0.65
	var dir := offset.normalized()
	var side := Vector2(-dir.y, dir.x)
	draw_line(from_pos, tip, MOVE_COLOUR, 18.0)
	draw_polygon(
		PackedVector2Array([tip + dir * 20.0, tip - dir * 35.0 + side * 28.0, tip - dir * 35.0 - side * 28.0]),
		PackedColorArray([MOVE_COLOUR, MOVE_COLOUR, MOVE_COLOUR])
	)

func _draw_attack(from_pos: Vector2, to_pos: Vector2) -> void:
	draw_line(from_pos, to_pos, ATTACK_COLOUR, 14.0)
	draw_arc(to_pos, 42.0, 0.0, TAU, 24, ATTACK_COLOUR, 12.0)
	draw_line(to_pos + Vector2(-58, 0), to_pos + Vector2(58, 0), ATTACK_COLOUR, 10.0)
	draw_line(to_pos + Vector2(0, -58), to_pos + Vector2(0, 58), ATTACK_COLOUR, 10.0)
