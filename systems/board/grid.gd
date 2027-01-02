extends Node2D

const MOUNTAIN_TEX := preload("res://assets/mountain.png")
const BRIDGE_TEX := preload("res://assets/bridge.png")

const RIVER_COLOUR := Color(0.21, 0.54, 0.86)
const BROKEN_BRIDGE_COLOUR := Color(0.80, 0.21, 0.21)
const RIVER_WIDTH := 0.20 # Fraction of hex_size

const TERRAIN_TYPES := ["plain", "mountain"]

@onready var base_layer: TileMapLayer = $base
@onready var select_layer: TileMapLayer = $select

@export var radius: int = 4
var Grid = {}
var rivers: Dictionary = {} # edge_key -> { "a": Vector2i, "b": Vector2i, "crossing": "river", "bridge" or "broken_bridge" }
var hex_size: float = 32.0

var highlights = []
var selected
var last_hover_hex = null
var cursor_hex: Vector2i = Vector2i.ZERO
var using_controller: bool = false
var hex_positions: Dictionary = {}   # Vector2i -> Vector2
var hex_neighbours: Dictionary = {}  # Vector2i -> Array[Vector2i] (in-bounds only)
var hex_corner_offsets: PackedVector2Array = PackedVector2Array()
# A*
var astar = AStar2D.new()
var hex_to_id = {}
var id_to_hex = {}
var next_id = 0

func _ready():
	base_layer.show_behind_parent = true
	hex_size = base_layer.tile_set.tile_size.y * 0.5
	_build_hex_corner_offsets()
	_make_grid_axial()

func _build_hex_corner_offsets() -> void:
	hex_corner_offsets.clear()
	for corner in range(6):
		hex_corner_offsets.append(Vector2.from_angle(deg_to_rad(60 * corner - 30)) * hex_size)

func _make_grid_axial():
	var grid_list = HexUtils.utils.cube_spiral(Vector3i(0,0,0), radius)

	for cube_hex in grid_list:
		var oddr = HexUtils.utils.axial_to_oddr(cube_hex)
		var hex = Vector2i(cube_hex.x, cube_hex.y)
		var hex_pos: Vector2 = base_layer.map_to_local(oddr)

		Grid[hex] = {
			"Piece": null,
			"tags": [],
			"terrain": "plain"
		}
		hex_positions[hex] = hex_pos
		base_layer.set_cell(oddr, 0, Vector2i(0,0), 0)

		# A*
		hex_to_id[hex] = next_id
		id_to_hex[next_id] = hex
		astar.add_point(next_id, hex_pos)
		next_id += 1

	# Connect neighbours and cache in-bounds adjacency
	for hex_coord in Grid:
		var id = hex_to_id[hex_coord]
		var valid_neighbours: Array[Vector2i] = []
		for adj in HexUtils.utils.axial_neighbours(hex_coord):
			if Grid.has(adj):
				valid_neighbours.append(adj)
				astar.connect_points(id, hex_to_id[adj], false)
		hex_neighbours[hex_coord] = valid_neighbours

func _update_grid(hex, disable=true):
	var id = hex_to_id[hex]
	astar.set_point_disabled(id, disable)
	
func enable_hex(hex):
	_update_grid(hex, false)

func disable_hex(hex):
	_update_grid(hex)

func connect_hexes(hex_a: Vector2i, hex_b: Vector2i) -> void:
	if hex_to_id.has(hex_a) and hex_to_id.has(hex_b):
		astar.connect_points(hex_to_id[hex_a], hex_to_id[hex_b], true)

func disconnect_hexes(hex_a: Vector2i, hex_b: Vector2i) -> void:
	if hex_to_id.has(hex_a) and hex_to_id.has(hex_b):
		astar.disconnect_points(hex_to_id[hex_a], hex_to_id[hex_b], true)

func local_to_map(pos: Vector2) -> Vector2i: return base_layer.local_to_map(pos)

func get_piece(hex: Vector2i):
	return Grid[hex]["Piece"] if Grid.has(hex) else null

func set_piece(hex: Vector2i, piece = null) -> void:
	if Grid.has(hex):
		Grid[hex]["Piece"] = piece

func add_hex_tag(hex: Vector2i, tag: String) -> void:
	if Grid.has(hex) and not (tag in Grid[hex]["tags"]):
		Grid[hex]["tags"].append(tag)

func remove_hex_tag(hex: Vector2i, tag: String) -> void:
	if Grid.has(hex):
		Grid[hex]["tags"].erase(tag)

func has_hex_tag(hex: Vector2i, tag: String) -> bool:
	return Grid.has(hex) and tag in Grid[hex]["tags"]

func find_hex_by_tag(tag: String):
	for hex in Grid:
		if tag in Grid[hex]["tags"]:
			return hex
	return null

# --- Terrain & Rivers ---

func edge_key(hex_a: Vector2i, hex_b: Vector2i) -> String:
	if hex_a.x < hex_b.x or (hex_a.x == hex_b.x and hex_a.y <= hex_b.y):
		return "%d,%d|%d,%d" % [hex_a.x, hex_a.y, hex_b.x, hex_b.y]
	return "%d,%d|%d,%d" % [hex_b.x, hex_b.y, hex_a.x, hex_a.y]

func get_terrain(hex: Vector2i) -> String:
	return Grid[hex]["terrain"] if Grid.has(hex) else ""

func set_terrain(hex: Vector2i, terrain_type: String) -> void:
	if not Grid.has(hex) or not TERRAIN_TYPES.has(terrain_type):
		return

	Grid[hex]["terrain"] = terrain_type
	if terrain_type == "mountain":
		disable_hex(hex)
	else:
		enable_hex(hex)
	queue_redraw()

func is_passable(hex: Vector2i) -> bool:
	if not Grid.has(hex):
		return false

	return Grid[hex]["terrain"] != "mountain"

# True if no mountain lies directly between two hexes on the same hex axis
func is_line_of_sight(axial_a: Vector2i, axial_b: Vector2i) -> bool:
	for hex in HexUtils.utils.axial_line(axial_a, axial_b):
		if get_terrain(hex) == "mountain":
			return false
	return true

func is_river_edge(hex_a: Vector2i, hex_b: Vector2i) -> bool:
	return rivers.has(edge_key(hex_a, hex_b))

func is_crossable(hex_a: Vector2i, hex_b: Vector2i) -> bool:
	return get_crossing(hex_a, hex_b) in ["", "bridge"]

func get_crossing(hex_a: Vector2i, hex_b: Vector2i) -> String:
	var key := edge_key(hex_a, hex_b)
	return rivers[key]["crossing"] if rivers.has(key) else ""

func set_crossing(hex_a: Vector2i, hex_b: Vector2i, crossing: String) -> void:
	var key := edge_key(hex_a, hex_b)
	if not rivers.has(key):
		return
	rivers[key]["crossing"] = crossing
	if crossing == "bridge":
		connect_hexes(hex_a, hex_b)
	else:
		disconnect_hexes(hex_a, hex_b)
	queue_redraw()

func build_bridge(hex_a: Vector2i, hex_b: Vector2i) -> bool:
	if get_crossing(hex_a, hex_b) != "river":
		return false
	set_crossing(hex_a, hex_b, "bridge")
	return true

func break_bridge(hex_a: Vector2i, hex_b: Vector2i) -> bool:
	if get_crossing(hex_a, hex_b) != "bridge":
		return false
	set_crossing(hex_a, hex_b, "broken_bridge")
	return true

func repair_bridge(hex_a: Vector2i, hex_b: Vector2i) -> bool:
	if get_crossing(hex_a, hex_b) != "broken_bridge":
		return false
	set_crossing(hex_a, hex_b, "bridge")
	return true

# Cuts a meandering river west-to-east across the middle of the map
func generate_river() -> void:
	_clear_terrain()
	# Pick a cut row per column so the river meanders near the centre without reaching the capitals
	var max_offset: int = maxi(0, radius - 3)
	var cut_row: Dictionary = {}
	var row := randi_range(-max_offset, max_offset)
	for col in range(-radius, radius + 1):
		row = clampi(row + randi_range(-1, 1), -max_offset, max_offset)
		cut_row[col] = row

	# Any edge crossing from north bank (y <= cut) to south bank (y > cut) becomes a river
	for hex in Grid:
		var oddr: Vector2i = HexUtils.utils.axial_to_oddr(hex)
		if oddr.y > cut_row[oddr.x]:
			continue
		for nb in get_neighbours(hex):
			var nb_oddr: Vector2i = HexUtils.utils.axial_to_oddr(nb)
			if nb_oddr.y > cut_row[nb_oddr.x]:
				rivers[edge_key(hex, nb)] = { "a": hex, "b": nb, "crossing": "river" }
				disconnect_hexes(hex, nb)
	queue_redraw()

# Places bridges on river edges, preferring crossings where both banks belong to the same territory
func place_bridges(city_hexes: Array = [], owners: Dictionary = {}, bridge_count: int = 2) -> void:
	if bridge_count <= 0 or rivers.is_empty():
		return

	var valid: Array = []
	for edge in rivers.values():
		if not (edge["a"] in city_hexes) and not (edge["b"] in city_hexes) and is_passable(edge["a"]) and is_passable(edge["b"]):
			valid.append(edge)

	# Group crossings where both banks are held by the same non-neutral territory
	var by_owner: Dictionary = {} # owner_id -> Array of edges
	var fallback: Array = []
	for edge in valid:
		var owner_a = owners.get(edge["a"], 0)
		if owner_a != 0 and owner_a == owners.get(edge["b"], 0):
			if not by_owner.has(owner_a):
				by_owner[owner_a] = []
			by_owner[owner_a].append(edge)
		else:
			fallback.append(edge)

	for list in by_owner.values():
		list.shuffle()

	# Pick round-robin across sides so each nation gets a bridgehead if it has one
	var chosen: Array = []
	var owner_keys: Array = by_owner.keys()
	owner_keys.shuffle()
	while chosen.size() < bridge_count and not owner_keys.is_empty():
		for owner_id in owner_keys.duplicate():
			if chosen.size() >= bridge_count:
				break
			var list: Array = by_owner[owner_id]
			if list.is_empty():
				owner_keys.erase(owner_id)
			else:
				chosen.append(list.pop_back())

	# Fill any remaining bridges from other valid river edges (nearest a city)
	if chosen.size() < bridge_count and not fallback.is_empty():
		if not city_hexes.is_empty():
			fallback.sort_custom(func(edge_a, edge_b): return _edge_city_dist(edge_a, city_hexes) < _edge_city_dist(edge_b, city_hexes))
		else:
			fallback.shuffle()
		for edge in fallback:
			if chosen.size() >= bridge_count:
				break
			chosen.append(edge)

	for edge in chosen:
		build_bridge(edge["a"], edge["b"])

# Scatters impassable mountains across open hexes without blocking cities, bridges, or capital routes
func generate_mountains(capital_hexes: Array, city_hexes: Array, occupied: Array = [], mountain_fraction: float = 0.10) -> void:
	var protected: Dictionary = {}
	for protected_hex in city_hexes + capital_hexes:
		protected[protected_hex] = true
		for nb in get_neighbours(protected_hex):
			protected[nb] = true
	for protected_hex in occupied + _bridge_endpoint_hexes():
		protected[protected_hex] = true

	var candidates: Array = []
	for hex in Grid:
		if not protected.has(hex) and get_piece(hex) == null:
			candidates.append(hex)
	candidates.shuffle()

	var target: int = clampi(int(Grid.size() * mountain_fraction), 2, int(Grid.size() / 4.0))
	for idx in range(mini(target, candidates.size())):
		set_terrain(candidates[idx], "mountain")

	_ensure_capitals_connected(capital_hexes)
	queue_redraw()

# Progressively removes mountains (and adds a bridge if needed) until both capitals can reach each other
func _ensure_capitals_connected(capital_hexes: Array) -> void:
	if _capitals_connected(capital_hexes):
		return
	for hex in Grid:
		if get_terrain(hex) == "mountain":
			set_terrain(hex, "plain")
			if _capitals_connected(capital_hexes):
				return
	for edge in rivers.values():
		if edge["crossing"] != "bridge" and build_bridge(edge["a"], edge["b"]):
			if _capitals_connected(capital_hexes):
				return

# Removes every river and mountain so the map can be generated again
func _clear_terrain() -> void:
	for edge in rivers.values():
		connect_hexes(edge["a"], edge["b"])
	rivers.clear()
	for hex in Grid:
		if get_terrain(hex) == "mountain":
			set_terrain(hex, "plain")
	queue_redraw()

func _bridge_endpoint_hexes() -> Array:
	var out: Array = []
	for edge in rivers.values():
		if edge["crossing"] == "bridge":
			out.append(edge["a"])
			out.append(edge["b"])
	return out

func _edge_city_dist(edge: Dictionary, city_hexes: Array) -> int:
	var best := 9999
	for city_hex in city_hexes:
		best = mini(best, HexUtils.utils.axial_distance(edge["a"], city_hex))
		best = mini(best, HexUtils.utils.axial_distance(edge["b"], city_hex))
	return best

# True if a unit could walk from one capital to the other using the A* graph
func _capitals_connected(capital_hexes: Array) -> bool:
	if capital_hexes.size() < 2:
		return true
	var cap_a: Vector2i = capital_hexes[0]
	var cap_b: Vector2i = capital_hexes[1]
	if not hex_to_id.has(cap_a) or not hex_to_id.has(cap_b):
		return false

	var id_a: int = hex_to_id[cap_a]
	var id_b: int = hex_to_id[cap_b]
	var was_disabled_a: bool = astar.is_point_disabled(id_a)
	var was_disabled_b: bool = astar.is_point_disabled(id_b)
	astar.set_point_disabled(id_a, false)
	astar.set_point_disabled(id_b, false)

	var connected: bool = not astar.get_id_path(id_a, id_b).is_empty()

	astar.set_point_disabled(id_a, was_disabled_a)
	astar.set_point_disabled(id_b, was_disabled_b)
	return connected

# --- Coordinates & Pathfinding ---

# Returns the world pixel position for an axial hex
func get_hex_pos(hex: Vector2i) -> Vector2:
	if hex_positions.has(hex):
		return hex_positions[hex]
	return base_layer.map_to_local(HexUtils.utils.axial_to_oddr(hex))

# Returns the cached in-bounds neighbours for an axial hex
func get_neighbours(hex: Vector2i) -> Array[Vector2i]:
	if hex_neighbours.has(hex):
		return hex_neighbours[hex]
	return []

# Returns the 6 world-space corner vertices for an axial hex
func get_hex_corners(hex: Vector2i) -> PackedVector2Array:
	var centre: Vector2 = get_hex_pos(hex)
	var corners := PackedVector2Array()
	corners.resize(6)
	for corner in range(6):
		corners[corner] = centre + hex_corner_offsets[corner]
	return corners

func get_hex_path(start_hex: Vector2i, end_hex: Vector2i) -> PackedVector2Array:
	if not hex_to_id.has(start_hex) or not hex_to_id.has(end_hex):
		return PackedVector2Array()

	var start_id = hex_to_id[start_hex]
	var end_id = hex_to_id[end_hex]

	return astar.get_point_path(start_id, end_id)

func get_map_path(start_hex: Vector2i, end_hex: Vector2i, temp_blocked: Array = []) -> Array[Vector2i]:
	if not hex_to_id.has(start_hex) or not hex_to_id.has(end_hex):
		return []

	# Temporarily disable any extra hexes (e.g. idle units we want to route around)
	var disabled_here: Array[int] = []
	for hex in temp_blocked:
		if hex == start_hex or hex == end_hex:
			continue
		if hex_to_id.has(hex):
			var id = hex_to_id[hex]
			if not astar.is_point_disabled(id):
				astar.set_point_disabled(id, true)
				disabled_here.append(id)

	var start_id = hex_to_id[start_hex]
	var end_id = hex_to_id[end_hex]
	var id_path = astar.get_id_path(start_id, end_id)

	# Re-enable only the hexes we temporarily disabled
	for id in disabled_here:
		astar.set_point_disabled(id, false)

	var hex_path: Array[Vector2i] = []
	for id in id_path:
		hex_path.append(id_to_hex[id])

	return hex_path

# --- Rendering & Selection ---

func _draw() -> void:
	_draw_mountains()
	_draw_rivers()

func _draw_mountains() -> void:
	var sprite_size := Vector2.ONE * (hex_size * 2.0)
	for hex in Grid:
		if Grid[hex]["terrain"] == "mountain":
			var top_left := get_hex_pos(hex) - sprite_size * 0.5
			draw_texture_rect(MOUNTAIN_TEX, Rect2(top_left, sprite_size), false)

func _draw_rivers() -> void:
	var river_width := RIVER_WIDTH * hex_size
	var bridge_size := Vector2(hex_size * 1.5, hex_size * 0.8)

	for edge in rivers.values():
		var pos_a := get_hex_pos(edge["a"])
		var pos_b := get_hex_pos(edge["b"])
		var midpoint := (pos_a + pos_b) * 0.5
		var half_edge := (pos_b - pos_a).normalized().orthogonal() * (hex_size * 0.5)
		var edge_start := midpoint - half_edge
		var edge_end := midpoint + half_edge

		if edge["crossing"] == "broken_bridge":
			draw_line(edge_start, edge_end, BROKEN_BRIDGE_COLOUR, 0.14 * hex_size)
			continue

		draw_line(edge_start, edge_end, RIVER_COLOUR, river_width)
		if edge["crossing"] == "bridge":
			draw_set_transform(midpoint, (pos_b - pos_a).angle(), Vector2.ONE)
			draw_texture_rect(BRIDGE_TEX, Rect2(-bridge_size * 0.5, bridge_size), false)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# Removes the previous highlighted hexes the mouse went over
func _erase_highlight(highlight_cells):
	for cell in highlight_cells:
		if cell != selected:
			select_layer.erase_cell(cell)
	return []

func select_cell(oddr_hex):
	deselect()
	selected = oddr_hex
	if selected != null:
		select_layer.set_cell(selected, 2, Vector2i(0,0), 0)

func deselect():
	if selected != null:
		select_layer.erase_cell(selected)
		selected = null
		last_hover_hex = null

# Moves the cursor to an adjacent hex best matching thumbstick direction
func step_cursor(direction: Vector2) -> bool:
	if direction.length() < 0.5:
		return false
	var target_dir := direction.normalized()
	var origin_pos := get_hex_pos(cursor_hex)
	var best_hex := cursor_hex
	var best_dot := -1.0

	for neighbour in HexUtils.utils.axial_neighbours(cursor_hex):
		var step_dot := (get_hex_pos(neighbour) - origin_pos).normalized().dot(target_dir)
		if step_dot > best_dot:
			best_dot = step_dot
			best_hex = neighbour

	if not Grid.has(best_hex) or best_hex == cursor_hex:
		return false
	cursor_hex = best_hex
	return true

func _process(_delta):
	if not using_controller:
		var mouse_hex = HexUtils.utils.oddr_to_axial(local_to_map(get_global_mouse_position()))
		if Grid.has(mouse_hex):
			cursor_hex = mouse_hex

	if cursor_hex != last_hover_hex:
		last_hover_hex = cursor_hex
		# Deletes the previous highlights
		highlights = _erase_highlight(highlights)
		# Sets a hex to be highlighted
		if Grid.has(cursor_hex):
			var oddr_hex = HexUtils.utils.axial_to_oddr(cursor_hex)
			if oddr_hex != selected:
				select_layer.set_cell(oddr_hex, 1, Vector2i(0,0), 0)
				highlights.append(oddr_hex)
