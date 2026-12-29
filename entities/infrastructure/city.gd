extends Unit
class_name City

signal capital_captured(city: City)

@export var is_capital: bool = false

func set_hex(new_hex, grid) -> void:
	grid.disable_hex(new_hex)
	super.set_hex(new_hex, grid)

# Flips a non-capital city to the capturing team, or signals game over for a capital
func capture(by_allied: bool) -> void:
	if is_capital:
		capital_captured.emit(self)
		return

	if by_allied:
		set_player()
	else:
		set_enemy()

	# Give the newly captured city a small resource buffer so it doesn't sit at 0
	resource_comp.resources = mini(100, get_max_resources())

# Returns true if an adjacent hostile combatant is besieging this city
func is_sieged(grid) -> bool:
	var my_hex = get_hex()
	if my_hex == null:
		return false
	for adj in HexUtils.utils.axial_neighbours(my_hex):
		var adj_piece = grid.get_piece(adj)
		if adj_piece and adj_piece.is_allied != is_allied and adj_piece.is_combatant:
			return true
	return false
