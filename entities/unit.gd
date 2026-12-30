extends Node2D
class_name Unit

@export_group("Appearance")
@export var player_texture: Texture2D
@export var enemy_texture: Texture2D


@export_group("Identity")
@export var unit_type: String = "unit"
@export var unit_name: String = ""
@export var commander: String = ""
@export_enum("Male", "Female") var gender: String = "Male"

@export_group("Stats")
@export var is_allied: bool = true
@export var supply_tier: int = 0 # Higher tiers supply lower tiers
@export var weekly_deplete: int = 1
@export var vision_range: int = 1

var hex = null
var tags: Array = []
var weeks: int = 0
var attacks_made: int = 0
var times_attacked: int = 0
var hexes_moved: int = 0

# Optional components (pieces only carry the capabilities they actually have)
@onready var resource_comp = $Resources
@onready var movement_comp = get_node_or_null("Movement")
@onready var resupply_comp = get_node_or_null("Resupply")
@onready var attack_comp = get_node_or_null("Attack")

func _ready() -> void:
	_apply_team_texture()

func _apply_team_texture() -> void:
	var sprite = get_node_or_null("Sprite2D")
	if sprite == null:
		return
	if is_allied and player_texture:
		sprite.texture = player_texture
	elif not is_allied and enemy_texture:
		sprite.texture = enemy_texture

# Capability checks
func can_move() -> bool: return movement_comp != null
func can_supply() -> bool: return resupply_comp != null
var is_combatant: bool:
	get: return attack_comp != null

# Type and tag helpers
func get_unit_type() -> String:
	return unit_type

func has_tag(tag: String) -> bool:
	return tag in tags

func add_tag(tag: String) -> void:
	if not (tag in tags):
		tags.append(tag)

func remove_tag(tag: String) -> void:
	tags.erase(tag)

# Position on the hex board
func get_hex(): return hex

func set_hex(new_hex: Vector2i, grid) -> void:
	if not grid.Grid.has(new_hex):
		return
	if hex != null:
		grid.set_piece(hex, null)
	hex = new_hex
	grid.set_piece(new_hex, self)
	position = grid.get_hex_pos(new_hex)

# Resource helpers
func get_resources(): return resource_comp.get_resources()
func get_max_resources(): return resource_comp.get_max_resources()
func deplete(amount): return resource_comp.deplete(amount)
func auto_deplete(): return resource_comp.deplete(weekly_deplete)
func restore(amount): resource_comp.resupply(amount)
func set_player():
	is_allied = true
	_apply_team_texture()
func set_enemy():
	is_allied = false
	_apply_team_texture()

# Movement helpers (safe no-ops on stationary pieces like cities)
var is_frozen: bool:
	get: return movement_comp.frozen if movement_comp else false
func unfreeze() -> void:
	if movement_comp: movement_comp.frozen = false
func move_to(new_hex, previous_hex, grid) -> void:
	if movement_comp: movement_comp.move_to(new_hex, previous_hex, grid)

# Resupply helper (only pieces with a Resupply component can give supplies)
func supply_target(recipient) -> void:
	if resupply_comp: resupply_comp.supply_target(recipient)

# Attack helpers (safe no-ops on non-combatant pieces)
func get_attack_range() -> int: return attack_comp.get_range() if attack_comp else 0
func can_attack_hex(target_hex: Vector2i, grid) -> bool: return attack_comp.can_reach(target_hex, grid) if attack_comp else false
func get_damage() -> int: return attack_comp.get_damage() if attack_comp else 0
func attack(enemy, specific_damage = -1) -> bool: return attack_comp.attack(enemy, specific_damage) if attack_comp else false
func set_attack_target(enemy) -> void:
	if attack_comp: attack_comp.set_target(enemy)
func set_attack_hex(target_hex: Vector2i) -> void:
	if attack_comp: attack_comp.set_target_hex(target_hex)
func clear_attack_target() -> void:
	if attack_comp: attack_comp.clear_target()

func get_card_information() -> Dictionary:
	var is_male := gender == "Male"
	return {
		"unit": unit_name if unit_name != "" else str(name),
		"commander": commander,
		"he": "he" if is_male else "she",
		"him": "him" if is_male else "her",
		"his": "his" if is_male else "her",
		"resources": get_resources(),
		"weeks": weeks,
		"attacks_made": attacks_made,
		"times_attacked": times_attacked,
		"hexes_moved": hexes_moved
	}

func status() -> String:
	var res = get_resources()
	var max_res = get_max_resources()
	return "Hex: %s | Unit: %s | HP: %d/%d" % [
		get_hex(), name, res, max_res
	]
