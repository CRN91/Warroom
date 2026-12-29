extends Node
class_name EnemyAI

var units
var grid

func setup(board_units, board_grid) -> void:
	units = board_units
	grid = board_grid

func take_turn() -> void:
	_command_units()

func _closest_player_unit(center):
	var closest_hex = null
	var least_distance := 1000
	for unit in units:
		if is_instance_valid(unit) and unit.is_allied and unit.get_hex() != null:
			var dist: int = HexUtils.utils.axial_distance(center, unit.get_hex())
			if dist < least_distance:
				least_distance = dist
				closest_hex = unit.get_hex()
	return closest_hex

func _command_units() -> void:
	for unit: Unit in units:
		if not is_instance_valid(unit):
			continue
		# Skip player units and stationary pieces (EnemyAI only commands movable enemy units)
		if unit.is_allied or not unit.can_move():
			continue

		# Move towards or fight closest player unit
		var target_hex = _closest_player_unit(unit.get_hex())
		if target_hex == null:
			continue
		if unit.can_attack_hex(target_hex, grid):
			unit.movement_comp.clear_movement()
		else:
			unit.movement_comp.set_destination(target_hex)
