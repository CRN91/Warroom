extends Node2D
class_name ControlMap

## Grease-pencil territory overlay: tracks who holds each hex.
##
## Rules:
##   • Map starts neutral no-man's-land (NML).
##   • Each week, combat units and cities project control onto their hex + 6 neighbours.
##   • Contested hexes (both sides projecting) become grey NML.
##   • Pockets with no friendly units or cities flip to the surrounding side.
##   • Hexes disconnected from a side's capital flag units/cities there as `cut_off`.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")
const NML: int = 0

# Multiply-blend tints (1.0 leaves ground art untouched; lower values tint it)
const COLOR_PLAYER := Color(0.88, 1.00, 0.88)
const COLOR_ENEMY := Color(1.00, 0.74, 0.72)
const COLOR_NML := Color(0.88, 0.88, 0.88)
const LOC_LINE := Color(0.45, 0.45, 0.45)

var HEX = HEXGRID.new()
var owner_map: Dictionary = {}   # Vector2i -> 0 (NML) / 1 (player) / 2 (enemy)
var s: GameServices
var hex_size: float = 32.0

func setup(services: GameServices) -> void:
	s = services
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	material = mat
	_compute_hex_size()

	for hex: Vector2i in s.grid.Grid.keys():
		owner_map[hex] = NML
	queue_redraw()

func _compute_hex_size() -> void:
	for hex: Vector2i in s.grid.Grid.keys():
		for nb: Vector2i in HEX.axial_neighbours(hex):
			if s.grid.Grid.has(nb):
				hex_size = s.grid.get_hex_pos(hex).distance_to(s.grid.get_hex_pos(nb)) / sqrt(3.0)
				return

func territory_share(side: int) -> float:
	var held: int = 0
	var total: int = owner_map.size()
	for hex: Vector2i in owner_map:
		if int(owner_map[hex]) == side:
			held += 1
	return float(held) / float(maxi(1, total))

# ── Weekly update ─────────────────────────────────────────────────────────────

func weekly_update() -> void:
	var proj := { 1: {}, 2: {} }

	for u: Node in s.board.units:
		if not is_instance_valid(u) or u is Train:
			continue
		var unit := u as Unit
		if not unit.is_combatant():
			continue
		var side: int = Sides.side_of(unit.team)
		if side != 0:
			_project(proj[side], unit.get_hex())

	for c: Node in s.board.cities:
		if not is_instance_valid(c):
			continue
		var city := c as City
		var side: int = Sides.side_of(city.team)
		if side != 0:
			_project(proj[side], city.get_hex())

	for hex: Vector2i in s.grid.Grid.keys():
		var p1: bool = proj[1].has(hex)
		var p2: bool = proj[2].has(hex)
		if p1 and p2:
			owner_map[hex] = NML
		elif p1:
			owner_map[hex] = 1
		elif p2:
			owner_map[hex] = 2

	_absorb_pockets()
	queue_redraw()

func _project(into: Dictionary, hex: Variant) -> void:
	if hex == null:
		return
	into[hex] = true
	for nb: Vector2i in HEX.axial_neighbours(hex):
		if s.grid.Grid.has(nb):
			into[nb] = true

func _absorb_pockets() -> void:
	for side: int in [1, 2]:
		var other: int = 2 if side == 1 else 1
		for region: Array in _regions_of(side):
			if not _region_has_assets(region, side):
				for hex: Vector2i in region:
					owner_map[hex] = other

func update_isolation() -> void:
	for side: int in [1, 2]:
		var connected: Dictionary = {}
		var cap: City = s.board.player_capital() if side == 1 else s.board.enemy_capital()
		if cap != null and is_instance_valid(cap):
			connected = _flood_owned(cap.get_hex(), side)

		for u: Node in s.board.units:
			if not is_instance_valid(u):
				continue
			var unit := u as Unit
			if Sides.side_of(unit.team) != side:
				continue
			var hex: Variant = unit.get_hex()
			unit.cut_off = hex != null and not connected.has(hex)

		for c: Node in s.board.cities:
			if not is_instance_valid(c):
				continue
			var city := c as City
			if Sides.side_of(city.team) != side:
				continue
			city.cut_off = not connected.has(city.get_hex())

func _regions_of(side: int) -> Array[Array]:
	var seen: Dictionary = {}
	var regions: Array[Array] = []
	for hex: Vector2i in owner_map:
		if int(owner_map[hex]) != side or seen.has(hex):
			continue
		var region: Array[Vector2i] = []
		var stack: Array[Vector2i] = [hex]
		seen[hex] = true
		while not stack.is_empty():
			var cur: Vector2i = stack.pop_back()
			region.append(cur)
			for nb: Vector2i in HEX.axial_neighbours(cur):
				if seen.has(nb) or int(owner_map.get(nb, -1)) != side:
					continue
				seen[nb] = true
				stack.append(nb)
		regions.append(region)
	return regions

func _region_has_assets(region: Array, side: int) -> bool:
	for hex: Vector2i in region:
		var p: Node2D = s.grid.get_piece(hex)
		if p != null and Sides.side_of((p as Unit).team) == side:
			return true
	return false

func _flood_owned(start: Variant, side: int) -> Dictionary:
	var seen: Dictionary = {}
	if start == null or not s.grid.Grid.has(start):
		return seen
	var stack: Array[Vector2i] = [start]
	seen[start] = true
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		for nb: Vector2i in HEX.axial_neighbours(cur):
			if seen.has(nb) or not s.grid.Grid.has(nb):
				continue
			var o: int = int(owner_map.get(nb, NML))
			if o != side and o != NML:
				continue
			seen[nb] = true
			stack.append(nb)
	return seen

# ── Rendering ─────────────────────────────────────────────────────────────────

func _draw() -> void:
	if s == null:
		return

	for hex: Vector2i in owner_map:
		var color: Color
		match int(owner_map[hex]):
			1: color = COLOR_PLAYER
			2: color = COLOR_ENEMY
			_: color = COLOR_NML
		draw_colored_polygon(_hex_corners(hex), color)

	var drawn: Dictionary = {}
	for hex: Vector2i in owner_map:
		for nb: Vector2i in HEX.axial_neighbours(hex):
			if not owner_map.has(nb) or owner_map[nb] == owner_map[hex]:
				continue
			var key: String = "%s|%s" % [hex, nb] if str(hex) < str(nb) else "%s|%s" % [nb, hex]
			if drawn.has(key):
				continue
			drawn[key] = true
			var ca: Vector2 = s.grid.get_hex_pos(hex)
			var cb: Vector2 = s.grid.get_hex_pos(nb)
			var mid: Vector2 = (ca + cb) * 0.5
			var dir: Vector2 = (cb - ca).normalized()
			var perp: Vector2 = Vector2(-dir.y, dir.x) * (hex_size * 0.5)
			draw_line(mid + perp, mid - perp, LOC_LINE, hex_size * 0.09)

func _hex_corners(hex: Vector2i) -> PackedVector2Array:
	var center: Vector2 = s.grid.get_hex_pos(hex)
	var corners := PackedVector2Array()
	for i: int in range(6):
		var angle: float = deg_to_rad(60.0 * i - 30.0)
		corners.append(center + Vector2(cos(angle), sin(angle)) * hex_size)
	return corners
