extends Node2D

const MOUNTAIN_TEX := preload("res://assets/mountain.png")
const BRIDGE_TEX := preload("res://assets/bridge.png")

const RIVER_COLOR := Color(0.21, 0.54, 0.86)
const BROKEN_BRIDGE_COLOR := Color(0.80, 0.21, 0.21)
const RIVER_WIDTH := 0.20 # Fraction of hex_size
const MAX_MAP_ATTEMPTS := 20

const TERRAIN_TYPES := {
	"plain":    { "passable": true,  "weight": 1.0 },
	"mountain": { "passable": false, "weight": 0.0 },
}

@onready var base_layer: TileMapLayer = $base
@onready var select_layer: TileMapLayer = $select

@export var radius: int = 4
var Grid = {}
var rivers: Dictionary = {} # edge_key -> { "a": Vector2i, "b": Vector2i, "crossing": "river", "bridge" or "broken_bridge" }
var river_sides: Dictionary = {} # hex -> 0 for the player's bank, 1 for the enemy's
var hex_size: float = 32.0

var highlights = []
var selected
var last_hover_hex = null
# A*
var astar = AStar2D.new()
var hex_to_id = {}
var id_to_hex = {}
var next_id = 0

func _ready():
	base_layer.show_behind_parent = true
	_make_grid_axial()
	_compute_hex_size()

func _make_grid_axial():
	var grid_list = HexUtils.utils.cube_spiral(Vector3i(0,0,0), radius)

	for i in grid_list:
		var oddr = HexUtils.utils.axial_to_oddr(i)
		var hex = Vector2i(i.x, i.y)

		Grid[hex] = {
			"Piece": null,
			"tags": [],
			"terrain": "plain"
		}
		base_layer.set_cell(oddr, 0, Vector2i(0,0), 0)

		# A*
		hex_to_id[hex] = next_id
		id_to_hex[next_id] = hex
		astar.add_point(next_id, base_layer.map_to_local(oddr))
		next_id += 1

	# Connect neighbours
	for hex_i in Grid:
		var id = hex_to_id[hex_i]
		for adj in HexUtils.utils.axial_neighbours(hex_i):
			if Grid.has(adj):
				astar.connect_points(id, hex_to_id[adj], false)

func _compute_hex_size() -> void:
	for hex in Grid:
		for nb in HexUtils.utils.axial_neighbours(hex):
			if Grid.has(nb):
				hex_size = get_hex_pos(hex).distance_to(get_hex_pos(nb)) / sqrt(3.0)
				return

func _update_grid(hex, disable=true):
	var id = hex_to_id[hex]
	astar.set_point_disabled(id, disable)
	
func enable_hex(hex):
	_update_grid(hex, false)

func disable_hex(hex):
	_update_grid(hex)

func connect_hexes(a: Vector2i, b: Vector2i) -> void:
	if hex_to_id.has(a) and hex_to_id.has(b):
		astar.connect_points(hex_to_id[a], hex_to_id[b], true)

func disconnect_hexes(a: Vector2i, b: Vector2i) -> void:
	if hex_to_id.has(a) and hex_to_id.has(b):
		astar.disconnect_points(hex_to_id[a], hex_to_id[b], true)

func local_to_map(pos: Vector2) -> Vector2i: return base_layer.local_to_map(pos)

# Returns the piece sitting on a hex (or null if empty)
func get_piece(hex: Vector2i):
	return Grid[hex]["Piece"] if Grid.has(hex) else null

# Stores a piece (or null) on a hex
func set_piece(hex: Vector2i, piece = null) -> void:
	if Grid.has(hex):
		Grid[hex]["Piece"] = piece

# Adds a string tag to a hex
func add_hex_tag(hex: Vector2i, tag: String) -> void:
	if Grid.has(hex) and not (tag in Grid[hex]["tags"]):
		Grid[hex]["tags"].append(tag)

# Removes a string tag from a hex
func remove_hex_tag(hex: Vector2i, tag: String) -> void:
	if Grid.has(hex):
		Grid[hex]["tags"].erase(tag)

# Returns true if a hex carries the given tag
func has_hex_tag(hex: Vector2i, tag: String) -> bool:
	return Grid.has(hex) and tag in Grid[hex]["tags"]

# Returns the first hex carrying the given tag (or null if none)
func find_hex_by_tag(tag: String):
	for hex in Grid:
		if tag in Grid[hex]["tags"]:
			return hex
	return null

# --- Terrain & Rivers ---

func edge_key(a: Vector2i, b: Vector2i) -> String:
	if a.x < b.x or (a.x == b.x and a.y <= b.y):
		return "%d,%d|%d,%d" % [a.x, a.y, b.x, b.y]
	return "%d,%d|%d,%d" % [b.x, b.y, a.x, a.y]

func get_terrain(hex: Vector2i) -> String:
	return Grid[hex]["terrain"] if Grid.has(hex) else ""

func set_terrain(hex: Vector2i, terrain_type: String) -> void:
	if not Grid.has(hex) or not TERRAIN_TYPES.has(terrain_type):
		return
	Grid[hex]["terrain"] = terrain_type
	var info: Dictionary = TERRAIN_TYPES[terrain_type]
	if bool(info["passable"]):
		enable_hex(hex)
		astar.set_point_weight_scale(hex_to_id[hex], float(info["weight"]))
	else:
		disable_hex(hex)
	queue_redraw()

func is_passable(hex: Vector2i) -> bool:
	if not Grid.has(hex):
		return false
	var terrain_type: String = Grid[hex]["terrain"]
	return bool(TERRAIN_TYPES.get(terrain_type, TERRAIN_TYPES["plain"])["passable"])

# True if a mountain stands between two hexes, so nothing can fire from one to the other
func is_fire_blocked(from: Vector2i, to: Vector2i) -> bool:
	# A line can run exactly between two hexes. Checking just to each side of it means
	# both hexes have to be mountains, and the answer is the same in both directions.
	var nudge := Vector2(0.001, 0.002)
	return _line_hits_mountain(from, to, nudge) and _line_hits_mountain(from, to, -nudge)

func _line_hits_mountain(from: Vector2i, to: Vector2i, nudge: Vector2) -> bool:
	var steps: int = HexUtils.utils.axial_distance(from, to)
	for i in range(1, steps):
		var point := Vector2(from).lerp(Vector2(to), float(i) / steps) + nudge
		if get_terrain(_nearest_hex(point)) == "mountain":
			return true
	return false

# Rounds a point between hexes to the hex it falls in
func _nearest_hex(point: Vector2) -> Vector2i:
	var cube := Vector3(point.x, point.y, -point.x - point.y)
	var hex := cube.round()
	var error := (hex - cube).abs()
	# Rounding can break the x + y + z = 0 rule, so work out the least accurate one from the other two
	if error.x > error.y and error.x > error.z:
		hex.x = -hex.y - hex.z
	elif error.y > error.z:
		hex.y = -hex.x - hex.z
	return Vector2i(int(hex.x), int(hex.y))

func is_river_edge(a: Vector2i, b: Vector2i) -> bool:
	return rivers.has(edge_key(a, b))

func is_crossable(a: Vector2i, b: Vector2i) -> bool:
	return get_crossing(a, b) in ["", "bridge"]

# What lies between two hexes: "river", "bridge", "broken_bridge", or "" if there is no river
func get_crossing(a: Vector2i, b: Vector2i) -> String:
	var k := edge_key(a, b)
	return rivers[k]["crossing"] if rivers.has(k) else ""

func set_crossing(a: Vector2i, b: Vector2i, crossing: String) -> void:
	rivers[edge_key(a, b)]["crossing"] = crossing
	if crossing == "bridge":
		connect_hexes(a, b)
	else:
		disconnect_hexes(a, b)
	queue_redraw()

func build_bridge(a: Vector2i, b: Vector2i) -> bool:
	if get_crossing(a, b) != "river":
		return false
	set_crossing(a, b, "bridge")
	return true

func break_bridge(a: Vector2i, b: Vector2i) -> bool:
	if get_crossing(a, b) != "bridge":
		return false
	set_crossing(a, b, "broken_bridge")
	return true

func repair_bridge(a: Vector2i, b: Vector2i) -> bool:
	if get_crossing(a, b) != "broken_bridge":
		return false
	set_crossing(a, b, "bridge")
	return true

# Generates a meandering river with starting bridge(s) and impassable mountains
func generate_terrain(capital_hexes: Array, city_hexes: Array, occupied: Array = [], mountain_fraction: float = 0.10, bridge_count: int = 1) -> void:
	for attempt in range(MAX_MAP_ATTEMPTS):
		_clear_terrain()
		river_sides = _generate_river(capital_hexes, city_hexes, bridge_count)
		_generate_mountains(capital_hexes, city_hexes, occupied + _bridge_endpoint_hexes(), mountain_fraction, river_sides)
		if _capitals_connected(capital_hexes):
			return
	push_error("Grid: no route between the capitals after %d attempts" % MAX_MAP_ATTEMPTS)

# Removes every river and mountain so the map can be generated again
func _clear_terrain() -> void:
	for e in rivers.values():
		connect_hexes(e["a"], e["b"])
	rivers.clear()
	for hex in Grid:
		if get_terrain(hex) == "mountain":
			set_terrain(hex, "plain")
	queue_redraw()

func _bridge_endpoint_hexes() -> Array:
	var out: Array = []
	for k in rivers:
		var e: Dictionary = rivers[k]
		if e["crossing"] == "bridge":
			out.append(e["a"])
			out.append(e["b"])
	return out

func _generate_river(capital_hexes: Array, city_hexes: Array, bridge_count: int) -> Dictionary:
	var side := _grow_territories(capital_hexes)
	if side.is_empty():
		return side

	var seen: Dictionary = {}
	for hex in Grid:
		for nb in HexUtils.utils.axial_neighbours(hex):
			if not Grid.has(nb):
				continue
			var k := edge_key(hex, nb)
			if seen.has(k):
				continue
			seen[k] = true
			if side.get(hex, 0) != side.get(nb, 0):
				rivers[k] = { "a": hex, "b": nb, "crossing": "river" }

	# Place starting bridge(s) on river crossings nearest a city (never directly on a city hex)
	if bridge_count > 0 and not rivers.is_empty():
		var candidate_edges: Array = []
		for k in rivers:
			var e: Dictionary = rivers[k]
			if not (e["a"] in city_hexes) and not (e["b"] in city_hexes):
				candidate_edges.append(k)

		candidate_edges.sort_custom(func(x, y): return _edge_city_dist(rivers[x], city_hexes) < _edge_city_dist(rivers[y], city_hexes))
		for i in range(mini(bridge_count, candidate_edges.size())):
			rivers[candidate_edges[i]]["crossing"] = "bridge"

	# Cut all unbridged river borders in A*
	for k in rivers:
		var e: Dictionary = rivers[k]
		if e["crossing"] != "bridge":
			disconnect_hexes(e["a"], e["b"])

	return side

func _grow_territories(capital_hexes: Array) -> Dictionary:
	var side: Dictionary = {}
	if capital_hexes.size() < 2:
		return side

	var frontiers: Array = [[], []]
	for i in range(2):
		var cap: Vector2i = capital_hexes[i]
		side[cap] = i
		frontiers[i].append(cap)

	var turn := randi() % 2
	while not frontiers[0].is_empty() or not frontiers[1].is_empty():
		var i := turn if not frontiers[turn].is_empty() else 1 - turn

		var idx: int = randi() % frontiers[i].size()
		var cur: Vector2i = frontiers[i][idx]

		var unclaimed: Array = []
		for nb in HexUtils.utils.axial_neighbours(cur):
			if Grid.has(nb) and not side.has(nb):
				unclaimed.append(nb)

		if unclaimed.is_empty():
			frontiers[i].remove_at(idx)
		else:
			var pick: Vector2i = unclaimed[randi() % unclaimed.size()]
			side[pick] = i
			frontiers[i].append(pick)
			turn = 1 - i

	return side

func _edge_city_dist(e: Dictionary, city_hexes: Array) -> int:
	var best := 9999
	for c in city_hexes:
		best = mini(best, HexUtils.utils.axial_distance(e["a"], c))
		best = mini(best, HexUtils.utils.axial_distance(e["b"], c))
	return best

func _generate_mountains(capital_hexes: Array, city_hexes: Array, occupied: Array, mfraction: float, side: Dictionary = {}) -> void:
	var protected: Dictionary = {}
	for h in city_hexes:
		protected[h] = true
		for nb in HexUtils.utils.axial_neighbours(h):
			protected[nb] = true
	for h in capital_hexes:
		protected[h] = true
	for h in occupied:
		protected[h] = true

	var side_candidates: Array = [[], []]
	for hex in Grid:
		if protected.has(hex) or get_piece(hex) != null:
			continue
		side_candidates[side.get(hex, 0)].append(hex)

	side_candidates[0].shuffle()
	side_candidates[1].shuffle()

	var target: int = clampi(int(Grid.size() * mfraction), 2, int(Grid.size() / 4.0))
	var half: int = target / 2
	var counts: Array[int] = [half, target - half]
	for s in range(2):
		for i in range(mini(counts[s], side_candidates[s].size())):
			set_terrain(side_candidates[s][i], "mountain")

	_open_surrounded_cities(city_hexes, capital_hexes)

func _open_surrounded_cities(city_hexes: Array, capital_hexes: Array) -> void:
	# Never completely surround a city or capital
	for h in city_hexes + capital_hexes:
		if not Grid.has(h):
			continue
		var open := false
		for nb in HexUtils.utils.axial_neighbours(h):
			if Grid.has(nb) and is_passable(nb) and is_crossable(h, nb):
				open = true
				break
		if not open:
			for nb in HexUtils.utils.axial_neighbours(h):
				if get_terrain(nb) == "mountain":
					set_terrain(nb, "plain")
					break

# True if a unit could walk from one capital to the other
func _capitals_connected(capital_hexes: Array) -> bool:
	var goal: Vector2i = capital_hexes[1]
	var seen: Dictionary = { capital_hexes[0]: true }
	var stack: Array = [capital_hexes[0]]
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		for nb in HexUtils.utils.axial_neighbours(cur):
			if not Grid.has(nb) or seen.has(nb) or not is_crossable(cur, nb):
				continue
			if nb == goal:
				return true
			# Mountains and cities are disabled, so units can't walk through them
			if astar.is_point_disabled(hex_to_id[nb]):
				continue
			seen[nb] = true
			stack.append(nb)
	return false

# --- Coordinates & Pathfinding ---

# Returns the world pixel position for an axial hex
func get_hex_pos(hex: Vector2i) -> Vector2:
	return base_layer.map_to_local(HexUtils.utils.axial_to_oddr(hex))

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
	var m_size := Vector2.ONE * (hex_size * 2.0)
	for hex in Grid:
		if Grid[hex]["terrain"] == "mountain":
			var center := get_hex_pos(hex)
			draw_texture_rect(MOUNTAIN_TEX, Rect2(center - m_size * 0.5, m_size), false)

	for k in rivers:
		var e: Dictionary = rivers[k]
		var ca := get_hex_pos(e["a"])
		var cb := get_hex_pos(e["b"])
		var mid := (ca + cb) * 0.5
		var dir := (cb - ca).normalized()
		var perp := Vector2(-dir.y, dir.x) * (hex_size * 0.5)
		var p1 := mid + perp
		var p2 := mid - perp

		if e["crossing"] == "bridge":
			draw_line(p1, p2, RIVER_COLOR, RIVER_WIDTH * hex_size)
			var angle := (cb - ca).angle()
			draw_set_transform(mid, angle, Vector2.ONE)
			var bridge_size := Vector2(hex_size * 1.5, hex_size * 0.8)
			draw_texture_rect(BRIDGE_TEX, Rect2(-bridge_size * 0.5, bridge_size), false)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif e["crossing"] == "broken_bridge":
			draw_line(p1, p2, BROKEN_BRIDGE_COLOR, 0.14 * hex_size)
		else:
			draw_line(p1, p2, RIVER_COLOR, RIVER_WIDTH * hex_size)

# Removes the previous highlighted hexes the mouse went over
func _erase_highlight(highlight_cells):
	for i in highlight_cells:
		select_layer.erase_cell(i)
	return []

func select_cell(oddr_hex):
	deselect()
	selected = oddr_hex

func deselect():
	if selected != null:
		select_layer.erase_cell(selected)
		selected = null

func _process(_delta):
	# Inbuilt functions use oddr coords
	var hex = HexUtils.utils.oddr_to_axial(local_to_map(get_global_mouse_position()))

	if hex != last_hover_hex:
		last_hover_hex = hex
		# Deletes the previous highlights
		highlights = _erase_highlight(highlights)
		# Sets a hex to be highlighted
		if Grid.has(hex):
			var oddr_hex = HexUtils.utils.axial_to_oddr(hex)
			select_layer.set_cell(oddr_hex, 1, Vector2i(0,0), 0)
			highlights.append(oddr_hex)

	if selected != null:
		select_layer.set_cell(selected, 2, Vector2i(0,0), 0)
