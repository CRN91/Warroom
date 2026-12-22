extends Node
class_name FOWManager

## Fog of war: enemies and rail are only visible within 1 hex of player units,
## on player cities, or inside hexes lifted by a recon card until next turn.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")
const UNIT_VISION: int = 1

var HEX = HEXGRID.new()
var grid: HexGrid
var rail_network: RailNetwork
var board: Board
var _revealed_hexes: Dictionary = {}   # temporary recon-flight reveals

func setup(p_grid: HexGrid, p_rail_network: RailNetwork, p_board: Board) -> void:
	grid = p_grid
	rail_network = p_rail_network
	board = p_board

func clear_reveals() -> void:
	_revealed_hexes.clear()

func reveal_hexes(hexes: Array) -> void:
	for h: Vector2i in hexes:
		_revealed_hexes[h] = true
	update_fow()

func update_fow() -> void:
	var visible_hexes: Dictionary = _get_visible_hexes()

	for hex: Vector2i in grid.Grid:
		var piece: Node2D = grid.get_piece(hex)
		if piece != null:
			piece.visible = (piece as Unit).team == 1 \
				or visible_hexes.has(hex) \
				or _revealed_hexes.has(hex)

	for hex: Vector2i in rail_network.rail_hexes:
		var entry: Dictionary = rail_network.rail_hexes[hex]
		if entry.has("node") and is_instance_valid(entry["node"]):
			(entry["node"] as Node2D).visible = visible_hexes.has(hex) or _revealed_hexes.has(hex)

func _get_visible_hexes() -> Dictionary:
	var seen: Dictionary = {}
	for c: Node in board.cities:
		if is_instance_valid(c) and (c as Unit).team == 1:
			seen[(c as Unit).get_hex()] = true

	for u: Node in board.units:
		if is_instance_valid(u) and (u as Unit).team == 1:
			var hex: Variant = (u as Unit).get_hex()
			if hex == null:
				continue
			seen[hex] = true
			for h: Vector2i in HEX.axial_radius(hex, UNIT_VISION):
				seen[h] = true

	return seen
