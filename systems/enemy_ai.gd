extends Node
class_name EnemyAI

## Opposing commander: buys fresh units when its cities have a surplus and
## gives simple standing orders to enemy (team 2) and coalition (team 3) forces.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")

var HEX = HEXGRID.new()
var s: GameServices

func setup(services: GameServices) -> void:
	s = services

func run_turn() -> void:
	_purchase_units()
	_command_units()

func _purchase_units() -> void:
	if s.turn.week % 4 != 0:
		return
	for city: City in s.board.cities:
		if not is_instance_valid(city) or city.team != 2:
			continue
		var res: int = city.get_resources()
		if res >= Board.COST["infantry"] + 600:
			var choices: Array[String] = ["infantry"]
			if res >= Board.COST["artillery"] + 600: choices.append("artillery")
			if res >= Board.COST["logistics"] + 600: choices.append("logistics")
			var choice: String = choices[randi() % choices.size()]
			if s.board.spawn_unit_near_city(choice, city) != null:
				city.deplete(Board.COST[choice])
				return   # max one purchase per turn

func _command_units() -> void:
	for unit: Unit in s.board.units:
		if not is_instance_valid(unit):
			continue
		if Sides.side_of(unit.team) != 2 or unit is City or unit is Train:
			continue
		if unit is Artillery:
			_command_artillery(unit)
		elif unit.is_combatant():
			_command_combatant(unit)
		else:
			_command_logistics(unit)

func _command_combatant(unit: Unit) -> void:
	unit.clear_movement()
	if unit.get_resources() <= int(unit.get_max_resources() * 0.3):
		var city: City = _nearest_own_city(unit.get_hex())
		if city != null:
			unit.set_destination(city.get_hex())
		return
	var target: Unit = _nearest_player_piece(unit.get_hex())
	if target != null:
		unit.set_destination(target.get_hex())

func _command_artillery(unit: Unit) -> void:
	var target: Unit = _nearest_player_piece(unit.get_hex())
	if target == null:
		return
	var dist: int = int(HEX.axial_distance(unit.get_hex(), target.get_hex()))
	unit.clear_movement()
	if dist <= 1:
		var fallback: City = _nearest_own_city(unit.get_hex())
		if fallback != null:
			unit.set_destination(fallback.get_hex())
	elif dist > unit.get_attack_range():
		unit.set_destination(target.get_hex())

func _command_logistics(unit: Unit) -> void:
	if unit.get_resources() > int(unit.get_max_resources() * 0.7):
		var ally: Unit = _nearest_own_combatant(unit.get_hex(), unit)
		if ally != null:
			unit.set_destination(ally.get_hex())
	else:
		var city: City = _nearest_own_city(unit.get_hex())
		if city != null:
			unit.set_destination(city.get_hex())

func _nearest_own_city(start_hex: Vector2i) -> City:
	var best: City = null
	var best_dist: int = 9999
	for city: City in s.board.cities:
		if is_instance_valid(city) and Sides.side_of(city.team) == 2:
			var d: int = int(HEX.axial_distance(start_hex, city.get_hex()))
			if d < best_dist:
				best_dist = d
				best = city
	return best

func _nearest_player_piece(start_hex: Vector2i) -> Unit:
	var best: Unit = null
	var best_dist: int = 9999
	for piece: Unit in s.board.units:
		if is_instance_valid(piece) and piece.team == 1 and piece.get_hex() != null:
			var d: int = int(HEX.axial_distance(start_hex, piece.get_hex()))
			if d < best_dist:
				best_dist = d
				best = piece
	for city: City in s.board.cities:
		if is_instance_valid(city) and city.team == 1 and city.get_hex() != null:
			var d: int = int(HEX.axial_distance(start_hex, city.get_hex()))
			if d < best_dist:
				best_dist = d
				best = city
	return best

func _nearest_own_combatant(start_hex: Vector2i, self_unit: Unit) -> Unit:
	var best: Unit = null
	var best_dist: int = 9999
	for unit: Unit in s.board.units:
		if is_instance_valid(unit) and unit != self_unit and Sides.side_of(unit.team) == 2 and unit.is_combatant():
			var d: int = int(HEX.axial_distance(start_hex, unit.get_hex()))
			if d < best_dist:
				best_dist = d
				best = unit
	return best
