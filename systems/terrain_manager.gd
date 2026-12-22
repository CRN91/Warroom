extends Node2D
class_name TerrainManager

## Manages map terrain: mountains (impassable to ground units and block ranged
## line of fire) and tunnels (built by Engineers so rail_track/trains can pass through
## a mountain hex).

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")
const MOUNTAIN_TEX: Texture2D = preload("res://assets/mountain.png")
const TUNNEL_TEX: Texture2D = preload("res://assets/tunnel.png")

var HEX = HEXGRID.new()
var grid: HexGrid
var hex_size: float = 32.0

# hex (Vector2i) -> { "tunnel": bool }
var mountains: Dictionary = {}
var tunnel_stock: int = 0

func setup(p_grid: HexGrid) -> void:
	grid = p_grid
	_compute_hex_size()

func _compute_hex_size() -> void:
	for hex: Vector2i in grid.Grid.keys():
		for nb: Vector2i in HEX.axial_neighbours(hex):
			if grid.Grid.has(nb):
				hex_size = grid.get_hex_pos(hex).distance_to(grid.get_hex_pos(nb)) / sqrt(3.0)
				return

# ── Generation ────────────────────────────────────────────────────────────────

func generate(opts: Dictionary) -> void:
	var capital_hexes: Array = opts.get("capital_hexes", [])
	var city_hexes: Array = opts.get("city_hexes", [])
	var occupied: Array = opts.get("occupied", [])
	var mfraction: float = float(opts.get("mountain_fraction", 0.10))
	if opts.has("seed"):
		seed(int(opts["seed"]))

	_generate_mountains(capital_hexes, city_hexes, occupied, mfraction)
	queue_redraw()

func _generate_mountains(capital_hexes: Array, city_hexes: Array, occupied: Array, mfraction: float) -> void:
	var protected: Dictionary = {}
	for h: Vector2i in city_hexes:
		protected[h] = true
		for nb: Vector2i in HEX.axial_neighbours(h):
			protected[nb] = true
	for h: Vector2i in capital_hexes:
		protected[h] = true
	for h: Vector2i in occupied:
		protected[h] = true

	var candidates: Array[Vector2i] = []
	for hex: Vector2i in grid.Grid.keys():
		if protected.has(hex) or grid.get_piece(hex) != null:
			continue
		candidates.append(hex)
	candidates.shuffle()

	var target: int = clampi(int(grid.Grid.size() * mfraction), 2, int(grid.Grid.size() / 4.0))
	for i: int in range(mini(target, candidates.size())):
		_add_mountain(candidates[i])

	_relieve_softlocks(city_hexes, capital_hexes)

func _add_mountain(hex: Vector2i) -> void:
	mountains[hex] = { "tunnel": false }
	grid.disable_hex(hex)

func _remove_mountain(hex: Vector2i) -> void:
	if not mountains.has(hex):
		return
	mountains.erase(hex)
	grid.enable_hex(hex)

func _relieve_softlocks(city_hexes: Array, capital_hexes: Array) -> void:
	# 1. Never completely surround a city or capital with mountains.
	for h: Vector2i in city_hexes + capital_hexes:
		if not grid.Grid.has(h):
			continue
		var open: bool = false
		for nb: Vector2i in HEX.axial_neighbours(h):
			if grid.Grid.has(nb) and is_passable(nb):
				open = true
				break
		if not open:
			for nb: Vector2i in HEX.axial_neighbours(h):
				if mountains.has(nb):
					_remove_mountain(nb)
					break

	# 2. Ensure each capital can reach a healthy portion of the map.
	var min_reach: int = maxi(4, int(grid.Grid.size() / 6.0))
	for capital: Vector2i in capital_hexes:
		if not grid.Grid.has(capital):
			continue
		var tries: int = 0
		while _reachable_count(capital) < min_reach and not mountains.is_empty() and tries < 8:
			_remove_mountain(mountains.keys()[0])
			tries += 1

func _reachable_count(start: Vector2i) -> int:
	var seen: Dictionary = { start: true }
	var stack: Array[Vector2i] = [start]
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		for nb: Vector2i in HEX.axial_neighbours(cur):
			if not grid.Grid.has(nb) or seen.has(nb) or not is_passable(nb):
				continue
			seen[nb] = true
			stack.append(nb)
	return seen.size()

# ── Queries & building ────────────────────────────────────────────────────────

func is_mountain(hex: Vector2i) -> bool:
	return mountains.has(hex)

func has_tunnel(hex: Vector2i) -> bool:
	return mountains.has(hex) and bool(mountains[hex]["tunnel"])

func is_passable(hex: Vector2i) -> bool:
	return not mountains.has(hex)

func is_crossable(_a: Vector2i, _b: Vector2i) -> bool:
	# Kept so RailNetwork / Train can query edge passability cleanly.
	return true

func build_tunnel(hex: Vector2i) -> bool:
	if not mountains.has(hex) or bool(mountains[hex]["tunnel"]):
		return false
	mountains[hex]["tunnel"] = true
	queue_redraw()
	return true

func blocks_line_of_fire(from_hex: Vector2i, to_hex: Vector2i) -> bool:
	var n: int = int(HEX.axial_distance(from_hex, to_hex))
	if n <= 1:
		return false
	var ax: float = from_hex.x
	var az: float = from_hex.y
	var ay: float = -ax - az
	var bx: float = to_hex.x
	var bz: float = to_hex.y
	var by: float = -bx - bz
	for i: int in range(1, n):
		var t: float = float(i) / float(n)
		var h: Vector2i = _cube_round(lerp(ax, bx, t), lerp(ay, by, t), lerp(az, bz, t))
		if is_mountain(h):
			return true
	return false

func _cube_round(x: float, y: float, z: float) -> Vector2i:
	var rx: int = int(round(x))
	var ry: int = int(round(y))
	var rz: int = int(round(z))
	var dx: float = absf(rx - x)
	var dy: float = absf(ry - y)
	var dz: float = absf(rz - z)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(rx, rz)

# ── Rendering ─────────────────────────────────────────────────────────────────

func _draw() -> void:
	if grid == null:
		return

	var m_size: Vector2 = Vector2.ONE * (hex_size * 2.0)
	var t_size: Vector2 = Vector2.ONE * hex_size

	for hex: Vector2i in mountains.keys():
		var center: Vector2 = grid.get_hex_pos(hex)
		draw_texture_rect(MOUNTAIN_TEX, Rect2(center - m_size * 0.5, m_size), false)
		if bool(mountains[hex]["tunnel"]):
			var t_pos: Vector2 = center - t_size * 0.5 + Vector2(0.0, hex_size * 0.3)
			draw_texture_rect(TUNNEL_TEX, Rect2(t_pos, t_size), false)
