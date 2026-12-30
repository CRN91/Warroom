extends Node2D
class_name TerritoryMap

# Shades the map based on who controls the hex

const NEUTRAL := 0
const PLAYER := 1
const ENEMY := 2

@export var player_colour := Color(0.88, 1.0, 0.88)
@export var enemy_colour := Color(1.0, 0.74, 0.72)
@export var neutral_colour := Color(0.88, 0.88, 0.88)
@export var border_colour := Color(0.45, 0.45, 0.45)
@export var border_width := 0.09 

var board: Board
var grid
var owners: Dictionary = {} # hex -> NEUTRAL, PLAYER or ENEMY

func setup(param_board: Board, param_grid) -> void:
	board = param_board
	grid = param_grid
	
	for hex in grid.Grid:
		if hex.y < 0:
			owners[hex] = ENEMY
		elif hex.y > 0:
			owners[hex] = PLAYER
		else:
			owners[hex] = PLAYER if randi() % 2 == 0 else ENEMY

	update_territory()

# Calculates who owns what territory
func update_territory() -> void:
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

func get_territory_percent(side: int) -> int:
	if owners.is_empty():
		return 0
	var held_count := 0
	for hex in owners:
		if owners[hex] == side:
			held_count += 1
	return int(round(float(held_count) / float(owners.size()) * 100.0))

func _claimed_hexes(is_allied: bool) -> Dictionary:
	var claimed: Dictionary = {}
	for piece in board.cities + board.units:
		if not is_instance_valid(piece) or piece.is_allied != is_allied or piece.get_hex() == null:
			continue
		if piece is City and piece.is_neutral:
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
	var index := 0
	while index < patch.size():
		for adj in HexUtils.utils.axial_neighbours(patch[index]):
			if not seen.has(adj) and owners.get(adj) == owners[start]:
				seen[adj] = true
				patch.append(adj)
		index += 1
	return patch

func _has_piece_of(hex: Vector2i, side: int) -> bool:
	var piece = grid.get_piece(hex)
	if piece == null or (piece is City and piece.is_neutral):
		return false
	return piece.is_allied == (side == PLAYER)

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
	for corner in range(6):
		corners.append(centre + Vector2.from_angle(deg_to_rad(60 * corner - 30)) * grid.hex_size)
	return corners
