extends Node2D
class_name Attack

@export var damage: int = 25
@export var attack_cost: int = 0
@export var attack_range: int = 1
@export var fires_over_rivers: bool = false

var unit: Node2D
var target = null       # Locked enemy unit/city target
var target_hex = null   # Blind-fire hex ordered via Attack Mode (Key 1)

func _ready():
	unit = get_parent()

# Deals damage to enemy and spends any ammo/attack_cost; returns true if enemy hit 0
func attack(enemy, specific_damage = -1) -> bool:
	if unit.movement_comp:
		unit.movement_comp.frozen = true
	unit.attacks_made += 1
	var dmg: int = damage if specific_damage == -1 else specific_damage
	var destroyed := false

	if enemy != null and unit.is_allied != enemy.is_allied:
		enemy.times_attacked += 1
		destroyed = enemy.deplete(dmg)

	if attack_cost > 0:
		unit.deplete(attack_cost)

	return destroyed

func get_damage() -> int:
	return damage

func get_range() -> int:
	return attack_range

# True if this unit can attack a hex from where it stands
func can_reach(hex: Vector2i, grid) -> bool:
	var dist: int = HexUtils.utils.axial_distance(unit.get_hex(), hex)
	if dist < 1 or dist > attack_range:
		return false
	if not grid.is_line_of_sight(unit.get_hex(), hex):
		return false
	return fires_over_rivers or grid.is_crossable(unit.get_hex(), hex)

# Locks onto a specific enemy piece
func set_target(enemy) -> void:
	target_hex = null
	target = enemy

# Orders blind fire at a hex coordinate for next turn
func set_target_hex(hex: Vector2i) -> void:
	target = null
	target_hex = hex

func clear_target() -> void:
	target = null
	target_hex = null

func has_blind_order() -> bool:
	return target_hex != null

func consume_blind_order():
	var hex = target_hex
	target_hex = null
	return hex

# Returns a valid locked target in range, or auto-acquires the best enemy in range
func get_target(grid, fog = null):
	if unit.is_frozen:
		return null

	# Clear dead targets, neutral cities, cities that flipped to our side, or units hidden in fog
	if target != null and (not is_instance_valid(target) or (target is City and target.is_neutral) or unit.is_allied == target.is_allied):
		target = null
	if target != null and unit.is_allied and fog != null and not (target is City):
		if target.get_hex() == null or not fog.is_hex_visible(target.get_hex()):
			target = null

	if target != null and unit.get_hex() != null and target.get_hex() != null:
		if can_reach(target.get_hex(), grid):
			return target

	# Units with queued movement hold fire so they stay unfrozen to move this turn
	if unit.movement_comp and (unit.movement_comp.destination != null or unit.movement_comp.path.size() > 0):
		return null

	return _acquire_target(grid, fog)

# Finds the highest-priority hostile piece within attack_range
func _acquire_target(grid, fog = null):
	if unit.get_hex() == null:
		return null

	var candidates = []
	for hex in HexUtils.utils.axial_radius(unit.get_hex(), attack_range):
		if not grid.Grid.has(hex) or not can_reach(hex, grid):
			continue
		var candidate = grid.get_piece(hex)
		if candidate == null or (candidate is City and candidate.is_neutral) or unit.is_allied == candidate.is_allied:
			continue
		if unit.is_allied and fog != null and not (candidate is City) and not fog.is_hex_visible(hex):
			continue
		candidates.append(candidate)

	if candidates.is_empty():
		return null

	# Priority: combatants -> logistics -> cities
	for candidate in candidates:
		if candidate.is_combatant:
			target = candidate
			return candidate
	for candidate in candidates:
		if candidate.unit_type == "logistics":
			target = candidate
			return candidate

	target = candidates[0]
	return target
