extends Node2D
class_name Movement

var piece: Node2D
var frozen: bool = false
var destination = null   # Auto pathing destination hex
var path = []            # Manual pathing waypoints

func _ready():
	piece = get_parent()

func _valid_cell(check_cell, grid) -> bool:
	# Checks the cell exists, is passable, is adjacent/crossable, and is not occupied
	if not grid.Grid.has(check_cell) or not grid.is_passable(check_cell):
		return false
	if piece.hex != null:
		if not (check_cell in HexUtils.utils.axial_neighbours(piece.hex)):
			return false
		if not grid.is_crossable(piece.hex, check_cell):
			return false
	return grid.get_piece(check_cell) == null

func move_to(new_hex, previous_hex, grid) -> void:
	if frozen:
		return
	if not new_hex is Vector2i:
		new_hex = Vector2i(new_hex.x, new_hex.y)

	# Initial placement
	if previous_hex == null:
		if grid.Grid.has(new_hex) and grid.is_passable(new_hex) and grid.get_piece(new_hex) == null:
			piece.set_hex(new_hex, grid)
			frozen = true
		return

	# Move one adjacent step if empty
	if _valid_cell(new_hex, grid):
		piece.set_hex(new_hex, grid)
		frozen = true

# Directly places this unit onto new_hex (used when two friendly units swap)
func force_hex(new_hex: Vector2i, grid) -> void:
	piece.hex = new_hex
	grid.set_piece(new_hex, piece)
	piece.position = grid.get_hex_pos(new_hex)
	frozen = true

# Sets an auto pathing destination hex
func set_destination(target_hex: Vector2i) -> void:
	path.clear()
	destination = target_hex

# Clears both auto and manual pathing
func clear_movement() -> void:
	destination = null
	path.clear()

# Returns the next adjacent hex this unit wants to move into (or null if idle)
func get_next_step(grid, board_units: Array = []):
	if piece.hex == null:
		return null
	# Manual mode: follow exact waypoints without routing around other units
	if path.size() > 0:
		return path[0]
	if destination == null or piece.hex == destination:
		return null

	# Auto mode: route toward destination (avoiding idle units)
	var astar_path = _route_to_destination(grid, board_units)
	return astar_path[1] if astar_path.size() > 1 else null

# Auto mode helper: routes around idle allies while letting convoys follow moving allies
func _route_to_destination(grid, board_units: Array = []) -> Array[Vector2i]:
	var idle_units: Array = []
	for unit in board_units:
		if not is_instance_valid(unit) or unit == piece or not unit.can_move():
			continue
		if unit.is_allied != piece.is_allied:
			continue
		var unit_hex = unit.get_hex()
		if unit_hex == null or unit_hex == destination:
			continue
		var m_comp = unit.movement_comp
		if m_comp.destination == null and m_comp.path.size() == 0:
			idle_units.append(unit_hex)

	# Pass 1: route around parked units (moving units stay passable for convoys)
	var astar_path = grid.get_map_path(piece.hex, destination, idle_units)
	if astar_path.size() > 1:
		return astar_path

	# Pass 2: if boxed in, fall back to routing through them (cities stay blocked)
	return grid.get_map_path(piece.hex, destination)

# Updates manual path / auto destination progress after stepping onto reached_hex
func advance_order(reached_hex: Vector2i) -> void:
	if path.size() > 0 and path[0] == reached_hex:
		path.remove_at(0)
	if destination != null and reached_hex == destination:
		destination = null
