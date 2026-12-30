extends Unit
class_name City

signal capital_captured(city: City)

@export var is_capital: bool = false
var is_neutral: bool = false

func set_hex(new_hex, grid) -> void:
	grid.disable_hex(new_hex)
	super.set_hex(new_hex, grid)

func set_player() -> void:
	is_neutral = false
	super.set_player()
	var sprite = get_node_or_null("Sprite2D")
	if sprite:
		sprite.modulate = Color.WHITE

func set_enemy() -> void:
	is_neutral = false
	super.set_enemy()
	var sprite = get_node_or_null("Sprite2D")
	if sprite:
		sprite.modulate = Color.WHITE

func set_neutral() -> void:
	is_neutral = true
	resource_comp.resources = 0
	var sprite = get_node_or_null("Sprite2D")
	if sprite:
		sprite.modulate = Color(0.6, 0.6, 0.6)

# Flips a non-capital city to the capturing team, or signals game over for a capital
func capture(by_allied: bool) -> void:
	if is_capital and by_allied != is_allied:
		capital_captured.emit(self)
		return

	if by_allied:
		set_player()
	else:
		set_enemy()

	# Give the newly captured city a small resource buffer so it doesn't sit at 0
	resource_comp.resources = mini(100, get_max_resources())

# Captures the city if it is at 0 resources and only one side has crossable adjacent units
func check_capture(grid) -> void:
	if get_resources() > 0:
		return
	var my_hex = get_hex()
	if my_hex == null:
		return

	var player_adjacent := false
	var enemy_adjacent := false
	for adj in HexUtils.utils.axial_neighbours(my_hex):
		if not grid.is_crossable(my_hex, adj):
			continue
		var adj_piece = grid.get_piece(adj)
		if adj_piece == null or adj_piece is City:
			continue
		if adj_piece.is_allied:
			player_adjacent = true
		else:
			enemy_adjacent = true

	if player_adjacent and not enemy_adjacent:
		if is_neutral or not is_allied:
			capture(true)
	elif enemy_adjacent and not player_adjacent:
		if is_neutral or is_allied:
			capture(false)

# Returns true if an adjacent crossable hostile combatant is besieging this city
func is_sieged(grid) -> bool:
	if is_neutral:
		return true
	var my_hex = get_hex()
	if my_hex == null:
		return false
	for adj in HexUtils.utils.axial_neighbours(my_hex):
		if not grid.is_crossable(my_hex, adj):
			continue
		var adj_piece = grid.get_piece(adj)
		if adj_piece and adj_piece.is_allied != is_allied and adj_piece.is_combatant:
			return true
	return false
