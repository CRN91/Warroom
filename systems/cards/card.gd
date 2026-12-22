extends PanelContainer
class_name CardUI

## Displays the daily card (Reigns-style):
##   intel / event — click anywhere on the card to dismiss
##   decision      — shows choice buttons; End Turn stays locked until answered

signal card_chosen(card_data: Dictionary, choice: String)

const TYPE_COLORS := {
	"intel":    Color(0.45, 0.75, 1.0),
	"event":    Color(1.0, 0.65, 0.3),
	"decision": Color(1.0, 0.45, 0.45),
}

@onready var lbl_type: Label = $Margin/VBoxContainer/TypeLabel
@onready var lbl_text: Label = $Margin/VBoxContainer/BodyLabel
@onready var button_container: VBoxContainer = $Margin/VBoxContainer/ButtonContainer
@onready var dismiss_hint: Label = $Margin/VBoxContainer/DismissHint

var current_card_data: Dictionary = {}
var _dismissible: bool = false

func _ready() -> void:
	gui_input.connect(_on_gui_input)

func display_card(card_data: Dictionary, max_funds: int = -1) -> void:
	current_card_data = card_data
	var card_type: String = str(card_data.get("type", "intel"))
	var accent: Color = TYPE_COLORS.get(card_type, Color.WHITE)

	lbl_type.text = card_type.to_upper()
	lbl_type.add_theme_color_override("font_color", accent)
	lbl_text.text = str(card_data.get("text", ""))

	var style := get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		style.border_color = accent

	for child: Node in button_container.get_children():
		child.queue_free()

	_dismissible = card_type != "decision"
	dismiss_hint.visible = _dismissible

	if card_type == "decision":
		var keys: Array[String] = []
		for k: Variant in card_data.keys():
			var ks: String = str(k)
			if ks.begins_with("choice_"):
				keys.append(ks)
		keys.sort()
		for ck: String in keys:
			var choice_dict: Dictionary = card_data[ck]
			_add_button(str(choice_dict.get("label", ck)), ck, max_funds)

	show()

func _on_gui_input(event: InputEvent) -> void:
	if _dismissible and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			hide()

func _add_button(label: String, choice: String, max_funds: int) -> void:
	var btn := Button.new()
	var choice_dict: Dictionary = current_card_data.get(choice, {})
	var cost: int = int(choice_dict.get("cost", 0))
	btn.text = "%s   (−%d)" % [label, cost] if cost > 0 else label
	btn.disabled = max_funds >= 0 and cost > max_funds
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.pressed.connect(func() -> void:
		card_chosen.emit(current_card_data, choice)
		hide()
	)
	button_container.add_child(btn)
