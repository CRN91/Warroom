extends Node
class_name Attack

## Handles combat stats and targeting for combat units (Infantry, Artillery,
## or promoted units like an Armoured Train).
##
## Supports two order types:
##   • target     — lock onto a specific enemy piece (visible or auto-acquired)
##   • target_hex — Battleship-style blind fire at a hex coordinate next turn

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")

@export var damage: int = 20
@export var attack_cost: int = 0
@export var attack_range: int = 1

var HEX = HEXGRID.new()
var unit: Unit
var target: Unit = null          # sticky unit target
var pending_attack: Unit = null  # manual unit target ordered this turn
var target_hex: Variant = null   # Vector2i blind-fire hex ordered via Fire Mode (1)

func _ready() -> void:
	unit = get_parent() as Unit

func attack(enemy: Unit, damage_override: Variant = null) -> bool:
	if enemy == null:
		if attack_cost > 0:
			unit.deplete(attack_cost)
		return false

	var dmg: int = int(damage_override) if damage_override != null else damage
	if unit.modifiers != null:
		dmg = maxi(0, int(round(unit.modifiers.get_value("attack", float(dmg), unit))))

	var destroyed: bool = false
	if Sides.hostile(unit.team, enemy.team):
		destroyed = enemy.deplete(dmg)

	if attack_cost > 0:
		unit.deplete(attack_cost)

	if destroyed and not (enemy is City):
		unit.record_kill()

	return destroyed

func get_damage() -> int:
	return damage

func get_range() -> int:
	return attack_range

# ── Targeting ─────────────────────────────────────────────────────────────────

func set_target(enemy: Unit) -> void:
	if unit.is_frozen():
		return
	unit.freeze()
	target_hex = null
	pending_attack = enemy
	target = enemy

func set_target_hex(hex: Vector2i) -> void:
	if unit.is_frozen():
		return
	unit.freeze()
	target = null
	pending_attack = null
	target_hex = hex

func clear_target() -> void:
	target = null
	pending_attack = null
	target_hex = null

func has_blind_order() -> bool:
	return target_hex != null

func consume_blind_order() -> Variant:
	var hex: Variant = target_hex
	target_hex = null
	return hex

func get_target(_grid: HexGrid = null) -> Unit:
	# Clean up dead targets or cities that changed sides
	if target != null and (not is_instance_valid(target) or not Sides.hostile(unit.team, target.team)):
		target = null
	if pending_attack != null and (not is_instance_valid(pending_attack) or not Sides.hostile(unit.team, pending_attack.team)):
		pending_attack = null

	# 1. Manual unit target ordered this turn
	if pending_attack != null:
		var t: Unit = pending_attack
		pending_attack = null
		return t

	# 2. Moved this turn -> cannot auto-attack
	if unit.is_frozen():
		return null

	# 3. Existing locked target (must still be in range and clear LOF)
	if target != null and unit.get_hex() != null and target.get_hex() != null:
		var dist: int = int(HEX.axial_distance(unit.get_hex(), target.get_hex()))
		if dist <= unit.get_attack_range():
			if dist <= 1 or unit.terrain == null or not unit.terrain.blocks_line_of_fire(unit.get_hex(), target.get_hex()):
				return target
	return null

func acquire_target(grid: HexGrid) -> Unit:
	target = _find_enemy_in_range(grid)
	return target

func _find_enemy_in_range(grid: HexGrid) -> Unit:
	if unit.get_hex() == null:
		return null
	var possible: Array[Unit] = []
	for hex: Vector2i in HEX.axial_radius(unit.get_hex(), unit.get_attack_range()):
		if not grid.Grid.has(hex):
			continue
		if unit.terrain != null and unit.terrain.blocks_line_of_fire(unit.get_hex(), hex):
			continue
		var candidate := grid.get_piece(hex) as Unit
		if candidate != null and Sides.hostile(unit.team, candidate.team):
			possible.append(candidate)

	if possible.is_empty():
		return null
	for t: Unit in possible:
		if t.is_combatant():
			return t
	for t: Unit in possible:
		if t is Logistics:
			return t
	return possible[0]
