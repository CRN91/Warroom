extends Node2D
class_name FogOfWar

const GHOST_TEXTURES := {
	"infantry": preload("res://assets/troopsr.png"),
	"artillery": preload("res://assets/artilleryr.png"),
	"logistics": preload("res://assets/logir.png"),
}
const GHOST_START_TURNS := 5 # Starts at 50% opacity, decreases 10% per turn

# Disable in scene tree for debugging
@export var enabled: bool = true:
	set(value):
		enabled = value
		update_fog()
@export var fog_colour := Color(0.0, 0.0, 0.0, 0.35)

var board: Board
var grid
var visible_hexes: Dictionary = {} # Vector2i -> true
var last_seen_enemies: Dictionary = {} # unit_id -> { "hex": Vector2i, "texture": Texture2D }
var ghosts: Dictionary = {} # Vector2i -> { "texture": Texture2D, "turns_left": int, "unit_id": int }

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

# Reduces ghost opacity by 10% each turn and cleans up fully faded ghosts
func decay_ghosts() -> void:
	for ghost_hex in ghosts.keys():
		ghosts[ghost_hex]["turns_left"] -= 1
		if ghosts[ghost_hex]["turns_left"] <= 0:
			ghosts.erase(ghost_hex)
	queue_redraw()

# Places a translucent intel ghost at hex (e.g. from an Intel card)
func add_intel_ghost(hex: Vector2i, unit_type: String = "infantry", turns: int = GHOST_START_TURNS) -> bool:
	if grid == null or not grid.Grid.has(hex) or visible_hexes.has(hex):
		return false
	var texture: Texture2D = GHOST_TEXTURES.get(unit_type, GHOST_TEXTURES["infantry"])
	ghosts[hex] = { "texture": texture, "turns_left": turns, "unit_id": -1 }
	queue_redraw()
	return true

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

	# Hide enemy units outside allied vision and spawn last-known ghosts when spotted enemies vanish
	for unit in board.units:
		if not is_instance_valid(unit):
			continue
		var unit_hex = unit.get_hex()
		if unit.is_allied:
			unit.visible = true
			continue

		var unit_id: int = unit.get_instance_id()
		var is_spotted: bool = unit_hex != null and visible_hexes.has(unit_hex)
		unit.visible = is_spotted

		if is_spotted:
			var ghost_tex: Texture2D = unit.enemy_texture if unit.enemy_texture else GHOST_TEXTURES.get(unit.get_unit_type(), GHOST_TEXTURES["infantry"])
			last_seen_enemies[unit_id] = { "hex": unit_hex, "texture": ghost_tex }
			_remove_ghost_for_unit(unit_id)
		elif last_seen_enemies.has(unit_id):
			var last_info: Dictionary = last_seen_enemies[unit_id]
			last_seen_enemies.erase(unit_id)
			var last_hex: Vector2i = last_info["hex"]
			if not visible_hexes.has(last_hex):
				ghosts[last_hex] = { "texture": last_info["texture"], "turns_left": GHOST_START_TURNS, "unit_id": unit_id }

	# Clean up dead unit memory and clear any ghost whose hex is now visible
	for tracked_id in last_seen_enemies.keys():
		if not is_instance_valid(instance_from_id(tracked_id)):
			last_seen_enemies.erase(tracked_id)
	for ghost_hex in ghosts.keys():
		if visible_hexes.has(ghost_hex):
			ghosts.erase(ghost_hex)

	# Player attack locks dropped when enemy is in FOW
	for unit in board.units:
		if not is_instance_valid(unit) or not unit.is_allied or unit.attack_comp == null:
			continue
		var locked_target = unit.attack_comp.target
		if locked_target != null and is_instance_valid(locked_target) and not (locked_target is City):
			if not locked_target.visible:
				unit.clear_attack_target()

	queue_redraw()

func _remove_ghost_for_unit(unit_id: int) -> void:
	for ghost_hex in ghosts.keys():
		if ghosts[ghost_hex]["unit_id"] == unit_id:
			ghosts.erase(ghost_hex)

# Player units and their vision cones
func _compute_visible_hexes() -> Dictionary:
	var seen: Dictionary = {}
	for piece in board.units + board.cities:
		if not is_instance_valid(piece) or not piece.is_allied or (piece is City and piece.is_neutral):
			continue

		# Hex piece is sitting on
		var origin = piece.get_hex()
		if origin == null:
			continue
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

	for ghost_hex in ghosts:
		var ghost: Dictionary = ghosts[ghost_hex]
		var texture: Texture2D = ghost["texture"]
		if texture == null:
			continue
		var alpha: float = clampf(ghost["turns_left"] * 0.1, 0.0, 1.0)
		var pos: Vector2 = grid.get_hex_pos(ghost_hex) - texture.get_size() * 0.5
		draw_texture(texture, pos, Color(1.0, 1.0, 1.0, alpha))

func _hex_corners(hex: Vector2i) -> PackedVector2Array:
	var centre: Vector2 = grid.get_hex_pos(hex)
	var corners := PackedVector2Array()
	for corner in range(6):
		corners.append(centre + Vector2.from_angle(deg_to_rad(60 * corner - 30)) * grid.hex_size)
	return corners
