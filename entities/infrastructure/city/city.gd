extends Unit
class_name City

## A capital or town hex. Generates supplies each week unless sieged by an
## adjacent enemy combat unit, and can be captured when emptied or starved.

var is_capital: bool = false
var surrender_weeks: int = 0

func _ready() -> void:
	_apply_team_shade()
	update_ui()

func next_week() -> bool:
	if _is_sieged():
		var starved: bool = resource_comp.clock_cycle_depleting_only()
		update_ui()
		return starved

	var base_rate: int = resource_comp.replenish_rate
	var rate: int = base_rate
	if modifiers != null:
		rate = int(round(modifiers.get_value("city_income", float(base_rate), self)))

	if rate > 0:
		resource_comp.replenish(rate)
		update_ui()
		return false

	var depleted: bool = resource_comp.deplete(resource_comp.deplete_rate)
	update_ui()
	return depleted

func freeze() -> void: pass
func unfreeze() -> void: pass
func is_frozen() -> bool: return false
func move_to(_hex: Vector2i) -> void: pass

func set_hex(hex: Vector2i) -> void:
	grid.disable_hex(hex)
	movement_comp.set_hex(hex, grid)

func capture(new_team: int) -> void:
	if is_capital:
		Events.game_over.emit(team == 1, "%s has fallen. The war is over." % name)
		return

	var prev: int = team
	team = new_team
	surrender_weeks = 0
	resource_comp.resources = int(resource_comp.resources * 0.5)

	match team:
		1: set_player()
		2, 3: set_enemy()
		_: set_neutral()
	update_ui()

	Events.city_captured.emit(self, new_team, prev)
	Events.notify("%s captured." % name)

func _is_sieged() -> bool:
	if grid == null or get_hex() == null:
		return false
	for adj: Vector2i in HEX.axial_neighbours(get_hex()):
		if not grid.Grid.has(adj):
			continue
		var p := grid.get_piece(adj) as Unit
		if p != null and Sides.hostile(team, p.team) and p.is_combatant():
			return true
	return false
