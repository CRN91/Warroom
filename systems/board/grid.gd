extends Node2D
class_name HexGrid

## The hex board: tilemap rendering, piece lookup table, A* pathfinding,
## and hover/selection highlights.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")

## Tile art by source id — swap/overwrite these PNGs at any resolution and
## _build_tileset() fits them cleanly to the hex cell at startup.
const TILE_ART := {
	0: "res://assets/bluehex.png",        # base ground tile
	1: "res://assets/hexoutline.png",     # hover highlight
	2: "res://assets/hexoutlinered.png",  # selection highlight
	3: "res://assets/redhex.png",         # reserved
}
const CELL := Vector2i(500, 580)

@onready var base_layer: TileMapLayer = $base
@onready var highlight_layer: TileMapLayer = $select

var HEX = HEXGRID.new()
var Grid: Dictionary = {}        # axial Vector2i -> { "Piece": Node2D or null }
var terrain: TerrainManager      # set by Game after terrain generation

var astar: AStar2D = AStar2D.new()
var hex_to_id: Dictionary = {}
var id_to_hex: Dictionary = {}
var _next_id: int = 0

var _hover_oddr: Variant = null
var _selected_oddr: Variant = null

func _ready() -> void:
	_build_tileset()
	base_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	highlight_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	make_grid_axial()

func _build_tileset() -> void:
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_HEXAGON
	ts.tile_size = CELL

	for id: int in TILE_ART:
		var path: String = TILE_ART[id]
		if not ResourceLoader.exists(path):
			push_warning("HexGrid: tile art missing: %s" % path)
			continue
		var tex: Texture2D = load(path)
		var img: Image = tex.get_image() if tex != null else null
		if img == null or img.is_empty():
			push_warning("HexGrid: couldn't read image: %s" % path)
			continue
		if img.is_compressed():
			img.decompress()
		if Vector2i(img.get_width(), img.get_height()) != CELL:
			img.resize(CELL.x, CELL.y, Image.INTERPOLATE_NEAREST)
		img.generate_mipmaps()

		var src := TileSetAtlasSource.new()
		src.texture = ImageTexture.create_from_image(img)
		src.texture_region_size = CELL
		src.create_tile(Vector2i.ZERO)
		ts.add_source(src, id)

	base_layer.tile_set = ts
	highlight_layer.tile_set = ts

func make_grid_axial(radius: int = 4) -> void:
	var grid_list: Array = HEX.cube_spiral(Vector3i.ZERO, radius)
	for cube: Vector3i in grid_list:
		var oddr: Vector2i = HEX.axial_to_oddr(cube)
		var hex := Vector2i(cube.x, cube.y)
		Grid[hex] = { "Piece": null }
		base_layer.set_cell(oddr, 0, Vector2i.ZERO, 0)
		_add_hex_to_astar(hex, oddr)
	_connect_all_astar_points()

# ── Pieces & positions ────────────────────────────────────────────────────────

func get_piece(hex: Vector2i) -> Node2D:
	return Grid[hex]["Piece"] if Grid.has(hex) else null

func set_piece(hex: Vector2i, piece: Node2D = null) -> void:
	if Grid.has(hex):
		Grid[hex]["Piece"] = piece

func get_hex_pos(hex: Vector2i) -> Vector2:
	return base_layer.map_to_local(HEX.axial_to_oddr(hex))

# ── A* pathfinding ────────────────────────────────────────────────────────────

func _add_hex_to_astar(hex: Vector2i, oddr: Vector2i) -> void:
	hex_to_id[hex] = _next_id
	id_to_hex[_next_id] = hex
	astar.add_point(_next_id, base_layer.map_to_local(oddr))
	_next_id += 1

func _connect_all_astar_points() -> void:
	for hex: Vector2i in Grid.keys():
		var id: int = hex_to_id[hex]
		for adj: Vector2i in HEX.axial_neighbours(hex):
			if Grid.has(adj):
				astar.connect_points(id, hex_to_id[adj])

func enable_hex(hex: Vector2i) -> void:
	if hex_to_id.has(hex):
		astar.set_point_disabled(hex_to_id[hex], false)

func disable_hex(hex: Vector2i) -> void:
	if hex_to_id.has(hex):
		astar.set_point_disabled(hex_to_id[hex], true)

func sync_pathing(passable: Array = []) -> void:
	## Recomputes blocked A* cells. Pass `passable` to temporarily allow pathing
	## through selected hexes (e.g. friendly traffic); call with no args to reset.
	for hex: Vector2i in Grid.keys():
		var blocked: bool = get_piece(hex) != null
		if terrain != null and terrain.is_mountain(hex):
			blocked = true
		if hex in passable:
			blocked = false
		astar.set_point_disabled(hex_to_id[hex], blocked)

func get_hex_path(start_hex: Vector2i, end_hex: Vector2i) -> PackedVector2Array:
	if not hex_to_id.has(start_hex) or not hex_to_id.has(end_hex):
		return PackedVector2Array()
	return astar.get_point_path(hex_to_id[start_hex], hex_to_id[end_hex])

func get_map_path(start_hex: Vector2i, end_hex: Vector2i) -> Array[Vector2i]:
	if not hex_to_id.has(start_hex) or not hex_to_id.has(end_hex):
		return []
	var hex_path: Array[Vector2i] = []
	for id: int in astar.get_id_path(hex_to_id[start_hex], hex_to_id[end_hex]):
		hex_path.append(id_to_hex[id])
	return hex_path

# ── Hover & selection highlights ──────────────────────────────────────────────

func select_hex(oddr_hex: Vector2i) -> void:
	deselect()
	_selected_oddr = oddr_hex

func deselect() -> void:
	if _selected_oddr != null:
		highlight_layer.erase_cell(_selected_oddr)
		_selected_oddr = null

func _process(_delta: float) -> void:
	var hex: Vector2i = HEX.oddr_to_axial(base_layer.local_to_map(get_global_mouse_position()))

	if _hover_oddr != null:
		highlight_layer.erase_cell(_hover_oddr)
		_hover_oddr = null

	if Grid.has(hex):
		_hover_oddr = HEX.axial_to_oddr(hex)
		highlight_layer.set_cell(_hover_oddr, 1, Vector2i.ZERO, 0)

	if _selected_oddr != null:
		highlight_layer.set_cell(_selected_oddr, 2, Vector2i.ZERO, 0)
