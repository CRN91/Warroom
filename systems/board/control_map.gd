extends Node2D
class_name ControlMap

# Shades the map by who holds each hex. This is only visual: no rules depend on it.
#
# - The war starts with each side holding its own bank of the river
# - Every week, cities and combat units claim their hex and the six around it
# - Claims never cross a river, even over a bridge. A unit has to cross it first
# - Hexes claimed by both sides become no man's land
# - Held hexes stay held after the unit leaves, until the other side claims them
# - A cut off patch with none of its side's pieces in it goes to the other side

const NEUTRAL := 0
const PLAYER := 1
const ENEMY := 2

# These are multiplied with the ground, so white changes nothing
@export var player_colour := Color(0.88, 1.0, 0.88)
@export var enemy_colour := Color(1.0, 0.74, 0.72)
@export var neutral_colour := Color(0.88, 0.88, 0.88)
@export var border_colour := Color(0.45, 0.45, 0.45)
@export var border_width := 0.09 # Fraction of hex_size

var board: Board
var grid
var owners: Dictionary = {} # hex -> NEUTRAL, PLAYER or ENEMY

func setup(p_board: Board, p_grid) -> void:
	board = p_board
	grid = p_grid
	for hex in grid.Grid:
		owners[hex] = PLAYER if grid.river_sides.get(hex, 0) == 0 else ENEMY
	update_control()

# Works out who holds each hex. Called once a week, after units have moved
func update_control() -> void:
	var player_claims := _claimed_hexes(true)
	var enemy_claims := _claimed_hexes(false)
	for hex in owners:
		if player_claims.has(hex) and enemy_claims.has(hex):
			owners[hex] = NEUTRAL
		elif player_claims.has(hex):
			owners[hex] = PLAYER
		elif enemy_claims.has(hex):
			owners[hex] = ENEMY
	_absorb_pockets(PLAYER, ENEMY)
	_absorb_pockets(ENEMY, PLAYER)
	queue_redraw()

func _claimed_hexes(is_allied: bool) -> Dictionary:
	var claimed: Dictionary = {}
	for piece in board.cities + board.units:
		if not is_instance_valid(piece) or piece.is_allied != is_allied or piece.get_hex() == null:
			continue
		if not (piece is City or piece.is_combatant):
			continue
		var hex: Vector2i = piece.get_hex()
		claimed[hex] = true
		for adj in HexUtils.utils.axial_neighbours(hex):
			if grid.Grid.has(adj) and not grid.is_river_edge(hex, adj):
				claimed[adj] = true
	return claimed

# Gives a side's empty patches to the other side
func _absorb_pockets(side: int, other_side: int) -> void:
	var seen: Dictionary = {}
	for hex in owners:
		if owners[hex] != side or seen.has(hex):
			continue
		var patch := _get_patch(hex, seen)
		if not patch.any(_has_piece_of.bind(side)):
			for patch_hex in patch:
				owners[patch_hex] = other_side

# Returns every hex joined to this one and held by the same side
func _get_patch(start: Vector2i, seen: Dictionary) -> Array:
	var patch: Array = [start]
	seen[start] = true
	var i := 0
	while i < patch.size():
		for adj in HexUtils.utils.axial_neighbours(patch[i]):
			if not seen.has(adj) and owners.get(adj) == owners[start]:
				seen[adj] = true
				patch.append(adj)
		i += 1
	return patch

func _has_piece_of(hex: Vector2i, side: int) -> bool:
	var piece = grid.get_piece(hex)
	return piece != null and piece.is_allied == (side == PLAYER)

func _draw() -> void:
	for hex in owners:
		var colour: Color = [neutral_colour, player_colour, enemy_colour][owners[hex]]
		draw_colored_polygon(_hex_corners(hex), colour)

	# A line wherever control changes hands
	for hex in owners:
		for adj in HexUtils.utils.axial_neighbours(hex):
			# Each edge is shared by two hexes, so only draw it from one of them
			if not owners.has(adj) or owners[adj] == owners[hex] or adj < hex:
				continue
			var centre: Vector2 = grid.get_hex_pos(hex)
			var to_adj: Vector2 = (grid.get_hex_pos(adj) - centre) * 0.5
			var along: Vector2 = to_adj.normalized().orthogonal() * grid.hex_size * 0.5
			draw_line(centre + to_adj + along, centre + to_adj - along, border_colour, border_width * grid.hex_size)

func _hex_corners(hex: Vector2i) -> PackedVector2Array:
	var centre: Vector2 = grid.get_hex_pos(hex)
	var corners := PackedVector2Array()
	for i in range(6):
		corners.append(centre + Vector2.from_angle(deg_to_rad(60 * i - 30)) * grid.hex_size)
	return corners
