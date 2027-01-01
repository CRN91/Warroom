extends Panel
class_name CardUI

signal choice_made(choice: Dictionary)

@onready var lbl_type = $VBoxContainer/type
@onready var lbl_text = $VBoxContainer/text
@onready var button_container = $VBoxContainer/ButtonContainer

var hovered_choice: int = 0

# Updates the UI based on the dictionary passed from the Deck
func display_card(card_data: Dictionary, available_resources: int = 0) -> void:
	lbl_type.text = str(card_data.get("type", "")).capitalize()
	lbl_text.text = str(card_data.get("text", ""))

	for child in button_container.get_children():
		child.queue_free()

	# Decision card buttons
	if card_data.get("type", "") == "decision":
		button_container.show()
		var choices: Array = card_data.get("choices", [])
		var first_enabled := -1
		for index in range(choices.size()):
			var choice: Dictionary = choices[index]
			var btn := Button.new()
			var label := str(choice.get("label", "OK"))
			var cost: int = int(choice.get("cost", 0))
			if cost > 0:
				btn.text = "[%d] %s (Cost: %d)" % [index + 1, label, cost]
				if available_resources < cost:
					btn.disabled = true
			else:
				btn.text = "[%d] %s" % [index + 1, label]
			if not btn.disabled and first_enabled == -1:
				first_enabled = index
			btn.pressed.connect(func():
				print("Card '%s': selected '%s'" % [card_data.get("id", ""), label])
				choice_made.emit(choice)
				button_container.hide()
			)
			button_container.add_child(btn)
		hovered_choice = first_enabled if first_enabled != -1 else 0
		if first_enabled != -1:
			button_container.get_child(first_enabled).grab_focus()
	else:
		# Hides buttons for Intel and Event cards
		button_container.hide()

	# Show the panel
	show()

func has_pending_decision() -> bool:
	return visible and button_container.visible and button_container.get_child_count() > 0

func move_choice_hover(delta: int) -> void:
	if not has_pending_decision():
		return
	var num_buttons := button_container.get_child_count()
	for step in range(num_buttons):
		hovered_choice = wrapi(hovered_choice + delta, 0, num_buttons)
		var btn: Button = button_container.get_child(hovered_choice)
		if not btn.disabled:
			btn.grab_focus()
			return

func select_choice(index: int) -> void:
	if not has_pending_decision():
		return
	if index >= 0 and index < button_container.get_child_count():
		var btn: Button = button_container.get_child(index)
		if not btn.disabled:
			btn.pressed.emit()

func confirm_hovered_choice() -> void:
	select_choice(hovered_choice)

# Appends follow-up outcome text onto a displayed Intel or Event card
func append_text(extra_text: String) -> void:
	if extra_text != "":
		lbl_text.text += "\n\n" + extra_text

# Replaces decision prompt text with the outcome of the player's choice
func show_outcome(outcome_text: String) -> void:
	if outcome_text != "":
		lbl_text.text = outcome_text
