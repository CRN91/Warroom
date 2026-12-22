extends PanelContainer
class_name StatsPanel

## Displays the currently selected unit or city: name (click to rename),
## supply bar, veterancy meters, current status/orders, and Fire Mode toggle.

signal rename_requested(piece: Node2D)
signal fire_mode_toggled(active: bool)

@onready var name_button: Button = $VBox/NameButton
@onready var supply_icon: TextureRect = $VBox/SupplyRow/SupplyIcon
@onready var supply_bar: ProgressBar = $VBox/SupplyRow/SupplyBar
@onready var veterancy_box: VBoxContainer = $VBox/VeterancyBox
@onready var attack_row: HBoxContainer = $VBox/VeterancyBox/AttackRow
@onready var attack_bar: ProgressBar = $VBox/VeterancyBox/AttackRow/AttackBar
@onready var capacity_row: HBoxContainer = $VBox/VeterancyBox/CapacityRow
@onready var capacity_bar: ProgressBar = $VBox/VeterancyBox/CapacityRow/CapacityBar
@onready var drain_row: HBoxContainer = $VBox/VeterancyBox/DrainRow
@onready var drain_bar: ProgressBar = $VBox/VeterancyBox/DrainRow/DrainBar
@onready var action_label: Label = $VBox/ActionLabel
@onready var mode_label: Label = $VBox/ModeLabel
@onready var fire_mode_button: Button = $VBox/FireModeButton

var current_piece: Node2D = null

func show_piece(piece: Node2D, fire_mode_active: bool = false) -> void:
	current_piece = piece

	# Name (player pieces can be renamed by clicking)
	name_button.text = str(piece.name)
	name_button.disabled = piece.team != 1
	name_button.tooltip_text = "Click to rename" if piece.team == 1 else ""

	# Supply bar + hover tooltip
	var unit_piece := piece as Unit
	supply_bar.max_value = unit_piece.get_max_resources()
	supply_bar.value = unit_piece.get_resources()
	var supply_tip: String = "Supplies %d / %d" % [unit_piece.get_resources(), unit_piece.get_max_resources()]
	if piece is City:
		supply_tip += " — income %d/wk" % unit_piece.resource_comp.replenish_rate
	else:
		supply_tip += " — drain %d/wk" % unit_piece.resource_comp.deplete_rate
		if unit_piece.is_combatant() and unit_piece.attack_comp != null:
			supply_tip += ", damage %d (range %d)" % [unit_piece.get_damage(), unit_piece.get_attack_range()]
	supply_bar.tooltip_text = supply_tip
	supply_icon.tooltip_text = supply_tip

	# Veterancy meters (player units only)
	_update_veterancy(unit_piece)

	# Action / status line
	if piece is City:
		var city := piece as City
		var role: String = "Capital" if city.is_capital else "Town"
		action_label.text = "%s — income %d/wk%s" % [
			role, city.resource_comp.replenish_rate, "  •  CUT OFF" if city.cut_off else ""
		]
		action_label.remove_theme_color_override("font_color")
	elif unit_piece.cut_off:
		action_label.text = "CUT OFF — no line back to home territory"
		action_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
	else:
		action_label.text = "Action: %s" % ("Used" if unit_piece.is_frozen() else "Ready")
		action_label.remove_theme_color_override("font_color")

	# Orders / target line
	mode_label.text = _format_orders(unit_piece)

	# Fire Mode button (player combatants only)
	var can_fire: bool = not (piece is City) and piece.team == 1 and unit_piece.is_combatant()
	fire_mode_button.visible = can_fire
	set_fire_mode_pressed(fire_mode_active)

	show()

func set_fire_mode_pressed(active: bool) -> void:
	fire_mode_button.set_pressed_no_signal(active)
	fire_mode_button.text = "Cancel Fire Mode (1)" if active else "Fire Mode (1)"

func clear_piece() -> void:
	current_piece = null
	hide()

func _update_veterancy(unit: Unit) -> void:
	if unit is City or unit.team != 1:
		veterancy_box.hide()
		return

	var rows := {
		"attack": [attack_row, attack_bar],
		"capacity": [capacity_row, capacity_bar],
		"drain": [drain_row, drain_bar],
	}
	for row_pair: Array in rows.values():
		(row_pair[0] as HBoxContainer).hide()

	var meters: Array[Dictionary] = unit.service_meters()
	veterancy_box.visible = not meters.is_empty()
	for m: Dictionary in meters:
		var id: String = str(m.get("id", ""))
		if not rows.has(id):
			continue
		var row: HBoxContainer = rows[id][0]
		var bar: ProgressBar = rows[id][1]
		bar.max_value = float(m["max"])
		bar.value = float(m["value"])
		bar.tooltip_text = str(m["tip"])
		(row.get_child(0) as Control).tooltip_text = str(m["tip"])
		row.show()

func _format_orders(unit: Unit) -> String:
	var parts: Array[String] = []
	if unit.is_combatant() and unit.attack_comp != null:
		if unit.attack_comp.target_hex != null:
			parts.append("Bombarding %s  (F to clear)" % str(unit.attack_comp.target_hex))
		elif unit.attack_comp.target != null and is_instance_valid(unit.attack_comp.target):
			parts.append("Target: %s  (F to clear)" % unit.attack_comp.target.name)
		else:
			parts.append("Press 1 to target a hex, or click an enemy")

	if not (unit is City) and unit.movement_comp != null:
		if unit.movement_comp.path.size() > 0:
			parts.append("Manual path (%d steps)" % unit.movement_comp.path.size())
		elif unit.movement_comp.goal != null:
			parts.append("Moving to %s" % str(unit.movement_comp.goal))

	return " | ".join(parts)

func _on_name_button_pressed() -> void:
	if current_piece != null and is_instance_valid(current_piece) and current_piece.team == 1:
		rename_requested.emit(current_piece)

func _on_fire_mode_button_toggled(toggled_on: bool) -> void:
	fire_mode_toggled.emit(toggled_on)
