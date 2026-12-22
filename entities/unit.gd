extends Node2D
class_name Unit

## Base class for everything on a hex: Infantry, Artillery, Logistics, Train,
## and (via subclass) City. Dependencies are injected by Board on spawn.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")
const CUT_OFF_ICON: Texture2D = preload("res://assets/drain_icon.png")

# Recolor-shader team colors (sprites use magenta as the mask color)
const SHADE_PLAYER := Color(0.198, 0.311, 0.113, 1.0)
const SHADE_ENEMY := Color(0.8, 0.1, 0.1, 1.0)
const SHADE_COALITION := Color(0.85, 0.45, 0.08, 1.0)
const SHADE_NEUTRAL := Color(0.42, 0.44, 0.48, 1.0)

# Veterancy milestones
const SURVIVAL_MILESTONES := [[14, 5], [28, 2]]   # [weeks survived, +max supplies]
const KILL_MILESTONES := [[3, 2], [5, 2]]         # [kills, +damage]
const SUPPLY_STREAK_WEEKS: int = 10               # unsupplied weeks -> -1 drain

@export var unit_type: String = ""

@onready var movement_comp: Movement = $Movement
@onready var resource_comp: Resources = $Resources
@onready var resupply_comp: Resupply = get_node_or_null("Resupply")
@onready var attack_comp: Attack = get_node_or_null("Attack")
@onready var resource_bar: ProgressBar = get_node_or_null("ResourceBar")

var HEX = HEXGRID.new()
var grid: HexGrid = null
var modifiers: ModifierManager = null
var terrain: TerrainManager = null

var team: int = 1            # 1 = Player, 2 = Enemy, 3 = Coalition, 0 = Neutral
var tags: Array = []
var frozen: bool = false
var cut_off: bool = false

# Service record (veterancy)
var kills: int = 0
var weeks_survived: int = 0
var weeks_since_resupply: int = 0
var _survival_rank: int = 0
var _kill_rank: int = 0
var _drain_improved: bool = false

# Cached visual intents drawn in _draw()
var _hex_unit: float = 0.0
var _next_move_hex: Variant = null
var _target_piece: Unit = null
var _target_hex: Variant = null
var _resupply_piece: Unit = null

func setup(p_grid: HexGrid) -> void:
	grid = p_grid

func inject(p_grid: HexGrid, p_modifiers: ModifierManager, p_terrain: TerrainManager) -> void:
	grid = p_grid
	modifiers = p_modifiers
	terrain = p_terrain

# ── Action / Movement / Resources / Resupply ──────────────────────────────────

func is_frozen() -> bool: return frozen
func freeze() -> void: frozen = true
func unfreeze() -> void: frozen = false

func get_hex() -> Variant: return movement_comp.get_hex()
func move_to(hex: Vector2i) -> void: movement_comp.move_to(hex, grid)

func clear_movement() -> void:
	if movement_comp != null:
		movement_comp.clear_movement()
	refresh_intent()

func process_movement() -> void:
	if get_hex() == null or is_frozen():
		return
	movement_comp.process_movement(grid)

func set_destination(hex: Vector2i) -> void:
	movement_comp.set_goal(hex)
	refresh_intent()

func get_resources() -> int: return resource_comp.get_resources()
func get_max_resources() -> int: return resource_comp.get_max_resources()

func deplete(amount: int) -> bool:
	var starved: bool = resource_comp.deplete(amount)
	update_ui()
	return starved

func replenish(amount: int) -> void:
	resource_comp.replenish(amount)
	update_ui()

func process_resupply() -> void:
	if resupply_comp != null:
		resupply_comp.process_resupply(grid)

func receive_from(donor: Unit) -> void:
	if resupply_comp != null:
		resupply_comp.receive_from(donor)

# ── Combat ────────────────────────────────────────────────────────────────────

func is_combatant() -> bool:
	return "combatant" in tags

func get_attack_target() -> Unit:
	return attack_comp.get_target(grid) if attack_comp != null else null

func get_attack_range() -> int:
	return attack_comp.get_range() if attack_comp != null else 1

func get_damage() -> int:
	var base: int = attack_comp.get_damage() if attack_comp != null else 0
	if modifiers != null:
		return int(round(modifiers.get_value("attack", float(base), self)))
	return base

func attack(enemy: Unit) -> bool:
	return attack_comp.attack(enemy) if attack_comp != null else false

func set_attack_target(piece: Unit) -> void:
	if attack_comp != null:
		attack_comp.set_target(piece)
	refresh_intent()

func set_attack_hex(hex: Vector2i) -> void:
	if movement_comp != null:
		movement_comp.clear_movement()
	if attack_comp != null:
		attack_comp.set_target_hex(hex)
	refresh_intent()

func clear_attack_target() -> void:
	if attack_comp != null:
		attack_comp.clear_target()
	refresh_intent()

# ── Team coloring ─────────────────────────────────────────────────────────────

func _apply_team_shade() -> void:
	var spr := get_node_or_null("Sprite2D") as Sprite2D
	if spr == null or not (spr.material is ShaderMaterial):
		return
	var shade: Color = SHADE_PLAYER
	match team:
		2: shade = SHADE_ENEMY
		3: shade = SHADE_COALITION
		0: shade = SHADE_NEUTRAL
	(spr.material as ShaderMaterial).set_shader_parameter("new_color", shade)

func set_player() -> void:
	team = 1
	_apply_team_shade()

func set_enemy() -> void:
	team = 2
	_apply_team_shade()

func set_coalition() -> void:
	team = 3
	_apply_team_shade()

func set_neutral() -> void:
	team = 0
	_apply_team_shade()

# ── Service record (veterancy) ────────────────────────────────────────────────

func record_kill() -> void:
	kills += 1
	while _kill_rank < KILL_MILESTONES.size() and kills >= int(KILL_MILESTONES[_kill_rank][0]):
		if attack_comp != null:
			attack_comp.damage += int(KILL_MILESTONES[_kill_rank][1])
			if team == 1:
				Events.notify("%s hardened by battle — damage now %d." % [name, attack_comp.damage])
		_kill_rank += 1

func mark_resupplied() -> void:
	weeks_since_resupply = 0

func _check_service_milestones() -> void:
	while _survival_rank < SURVIVAL_MILESTONES.size() and weeks_survived >= int(SURVIVAL_MILESTONES[_survival_rank][0]):
		var bonus: int = int(SURVIVAL_MILESTONES[_survival_rank][1])
		resource_comp.set_max_resources(get_max_resources() + bonus)
		if team == 1:
			Events.notify("%s endures — max supplies now %d." % [name, get_max_resources()])
		_survival_rank += 1

	if not _drain_improved and weeks_since_resupply >= SUPPLY_STREAK_WEEKS:
		_drain_improved = true
		if resource_comp.deplete_rate > 1:
			resource_comp.deplete_rate -= 1
			if team == 1:
				Events.notify("%s lives off the land — supply drain now %d/week." % [name, resource_comp.deplete_rate])

func service_meters() -> Array[Dictionary]:
	var meters: Array[Dictionary] = []
	if attack_comp != null:
		if _kill_rank < KILL_MILESTONES.size():
			var goal: int = int(KILL_MILESTONES[_kill_rank][0])
			meters.append({ "id": "attack", "value": kills, "max": goal,
				"tip": "Damage %d — +%d at %d kills (%d/%d)" % [attack_comp.damage, KILL_MILESTONES[_kill_rank][1], goal, kills, goal] })
		else:
			meters.append({ "id": "attack", "value": 1, "max": 1,
				"tip": "Damage %d — veteran (%d kills)" % [attack_comp.damage, kills] })

	if _survival_rank < SURVIVAL_MILESTONES.size():
		var goal2: int = int(SURVIVAL_MILESTONES[_survival_rank][0])
		meters.append({ "id": "capacity", "value": weeks_survived, "max": goal2,
			"tip": "Max supplies %d — +%d at %d weeks (%d/%d)" % [get_max_resources(), SURVIVAL_MILESTONES[_survival_rank][1], goal2, weeks_survived, goal2] })
	else:
		meters.append({ "id": "capacity", "value": 1, "max": 1,
			"tip": "Max supplies %d — veteran (%d weeks)" % [get_max_resources(), weeks_survived] })

	if resource_comp.deplete_rate > 1 and not _drain_improved:
		meters.append({ "id": "drain", "value": mini(weeks_since_resupply, SUPPLY_STREAK_WEEKS), "max": SUPPLY_STREAK_WEEKS,
			"tip": "Drain %d/wk — −1 after %d weeks unsupplied (%d/%d)" % [resource_comp.deplete_rate, SUPPLY_STREAK_WEEKS, weeks_since_resupply, SUPPLY_STREAK_WEEKS] })
	elif _drain_improved:
		meters.append({ "id": "drain", "value": 1, "max": 1,
			"tip": "Drain %d/wk — lives off the land" % resource_comp.deplete_rate })

	return meters

# ── Daily tick & bar update ───────────────────────────────────────────────────

func next_week() -> bool:
	weeks_survived += 1
	weeks_since_resupply += 1
	_check_service_milestones()
	var starved: bool = resource_comp.clock_cycle()
	update_ui()
	return starved

func update_ui() -> void:
	if resource_bar != null:
		resource_bar.max_value = get_max_resources()
		resource_bar.value = get_resources()

# ── Intent arrows (player side only) ──────────────────────────────────────────

func _hex_metric() -> float:
	if _hex_unit <= 0.0 and is_instance_valid(grid) and get_hex() != null:
		for nb: Vector2i in HEX.axial_neighbours(get_hex()):
			if grid.Grid.has(nb):
				_hex_unit = grid.get_hex_pos(get_hex()).distance_to(grid.get_hex_pos(nb))
				break
	return _hex_unit if _hex_unit > 0.0 else 500.0

func refresh_intent() -> void:
	_next_move_hex = null
	_target_piece = null
	_target_hex = null
	_resupply_piece = null

	if get_hex() == null or not is_instance_valid(grid):
		queue_redraw()
		return

	if movement_comp != null:
		_next_move_hex = movement_comp.get_next_step(grid)

	if _next_move_hex == null and attack_comp != null:
		if attack_comp.target_hex != null:
			_target_hex = attack_comp.target_hex
		elif attack_comp.target != null and is_instance_valid(attack_comp.target) and Sides.hostile(team, attack_comp.target.team):
			_target_piece = attack_comp.target

	if _next_move_hex == null and _target_piece == null and _target_hex == null and resupply_comp != null and resupply_comp.can_receive:
		_resupply_piece = resupply_comp.find_best_donor(grid)

	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(grid):
		return

	var inv: float = 1.0 / maxf(scale.x, 0.001)
	var h: float = _hex_metric() * inv
	var thickness: float = h * 0.055

	if cut_off and not (self is City):
		var sz: float = h * 0.2
		draw_texture_rect(CUT_OFF_ICON, Rect2(Vector2(h * 0.12, -h * 0.62), Vector2(sz, sz)), false, Color(1.0, 0.25, 0.25, 0.95))

	if team != 1:
		return

	if _next_move_hex != null and grid.Grid.has(_next_move_hex):
		var target_pos: Vector2 = (grid.get_hex_pos(_next_move_hex) - position) * inv
		_draw_arrow(Vector2.ZERO, target_pos * 0.75, Color(0.2, 0.9, 0.2, 0.9), thickness)
	elif _target_hex != null and grid.Grid.has(_target_hex):
		var target_pos: Vector2 = (grid.get_hex_pos(_target_hex) - position) * inv
		_draw_crosshair(target_pos, h, thickness, Color(0.95, 0.2, 0.12, 0.95))
	elif _target_piece != null and is_instance_valid(_target_piece) and _target_piece.visible:
		var target_pos: Vector2 = (_target_piece.position - position) * inv
		_draw_crosshair(target_pos, h, thickness, Color(0.9, 0.1, 0.1, 0.9))
	elif _resupply_piece != null and is_instance_valid(_resupply_piece):
		var target_pos: Vector2 = (_resupply_piece.position - position) * inv
		_draw_arrow(target_pos * 0.75, target_pos * 0.25, Color(0.1, 0.6, 1.0, 0.9), thickness)

func _draw_crosshair(target_pos: Vector2, h: float, thickness: float, color: Color) -> void:
	_draw_arrow(Vector2.ZERO, target_pos * 0.75, color, thickness)
	draw_arc(target_pos, h * 0.04, 0.0, TAU, 16, color, thickness / 1.5)
	draw_line(target_pos - Vector2(h * 0.055, 0.0), target_pos + Vector2(h * 0.055, 0.0), color, thickness / 1.5)
	draw_line(target_pos - Vector2(0.0, h * 0.055), target_pos + Vector2(0.0, h * 0.055), color, thickness / 1.5)

func _draw_arrow(start: Vector2, end: Vector2, color: Color, thickness: float) -> void:
	if start.distance_to(end) < 1.0:
		return
	draw_line(start, end * 0.9, color, thickness)
	var dir: Vector2 = (end - start).normalized()
	var arrow_size: float = thickness * 3.0
	var p1: Vector2 = end - dir * arrow_size + dir.orthogonal() * arrow_size * 0.6
	var p2: Vector2 = end - dir * arrow_size - dir.orthogonal() * arrow_size * 0.6
	draw_colored_polygon(PackedVector2Array([end, p1, p2]), color)
