extends Node2D
class_name FogOfWar

# Disable in scene tree for debugging
@export var enabled: bool = true:
	set(value):
		enabled = value
		update_fog()
@export var fog_colour := Color(0.0, 0.0, 0.0, 0.35)

var board: Board
var grid
var visible_hexes: Dictionary = {} # Vector2i -> true

func _ready() -> void:
	visibility_changed.connect(update_fog)

func setup(param_board: Board, param_grid) -> void:
	board = param_board
	grid = param_grid
	update_fog()

func is_active() -> bool:
	return enabled and visible

func is_hex_visible(hex: Vector2i) -> bool:
	if not is_active():
		return true
	return visible_hexes.has(hex)

func update_fog() -> void:
	if board == null or grid == null:
		return

	# FOW disabled
	if not is_active():
		visible_hexes.clear()
		for unit in board.units:
			if is_instance_valid(unit):
				unit.visible = true
		queue_redraw()
		return

	visible_hexes = _compute_visible_hexes()

	# Hide enemy units except cities
	for unit in board.units:
		var unit_hex = unit.get_hex()
		if unit.is_allied:
			unit.visible = true
		else:
			unit.visible = unit_hex != null and visible_hexes.has(unit_hex)

	# Player attack locks dropped when enemy is in FOW
	for unit in board.units:
		if not unit.is_allied or unit.attack_comp == null:
			continue
		var locked_target = unit.attack_comp.target
		if locked_target != null and not (locked_target is City):
			if not locked_target.visible:
				unit.clear_attack_target()

	queue_redraw()

# Player units and their vision cones
func _compute_visible_hexes() -> Dictionary:
	var seen: Dictionary = {}
	for piece in board.units + board.cities:
		if not piece.is_allied or (piece is City and piece.is_neutral):
			continue

		# Hex piece is sitting on
		var origin = piece.get_hex()
		seen[origin] = true
		# Hexes in vision range
		if piece.vision_range <= 0:
			continue
		for target_hex in HexUtils.utils.axial_radius(origin, piece.vision_range):
			# Can't see past mountains
			if grid.Grid.has(target_hex) and grid.is_line_of_sight(origin, target_hex):
				seen[target_hex] = true
	return seen

func _draw() -> void:
	if not is_active() or grid == null:
		return
	for hex in grid.Grid:
		if not visible_hexes.has(hex):
			draw_colored_polygon(_hex_corners(hex), fog_colour)

func _hex_corners(hex: Vector2i) -> PackedVector2Array:
	var centre: Vector2 = grid.get_hex_pos(hex)
	var corners := PackedVector2Array()
	for corner in range(6):
		corners.append(centre + Vector2.from_angle(deg_to_rad(60 * corner - 30)) * grid.hex_size)
	return corners
