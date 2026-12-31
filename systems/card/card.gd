extends Panel
class_name CardUI

signal choice_made(choice: Dictionary)

@onready var lbl_type = $VBoxContainer/type
@onready var lbl_text = $VBoxContainer/text
@onready var button_container = $VBoxContainer/ButtonContainer

var hovered_choice: int = 0

# Updates the UI based on the dictionary passed from the Deck
func display_card(card_data: Dictionary) -> void:
	lbl_type.text = str(card_data.get("type", "")).capitalize()
	lbl_text.text = str(card_data.get("text", ""))

	for child in button_container.get_children():
		child.queue_free()

	# Decision card buttons
	if card_data.get("type", "") == "decision":
		button_container.show()
		var choices: Array = card_data.get("choices", [])
		for index in range(choices.size()):
			var choice: Dictionary = choices[index]
			var btn := Button.new()
			var label := str(choice.get("label", "OK"))
			btn.text = "[%d] %s" % [index + 1, label]
			btn.pressed.connect(func():
				print("Card '%s': selected '%s'" % [card_data.get("id", ""), label])
				choice_made.emit(choice)
				button_container.hide()
			)
			button_container.add_child(btn)
		hovered_choice = 0
		if button_container.get_child_count() > 0:
			button_container.get_child(0).grab_focus()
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
	hovered_choice = wrapi(hovered_choice + delta, 0, num_buttons)
	button_container.get_child(hovered_choice).grab_focus()

func select_choice(index: int) -> void:
	if not has_pending_decision():
		return
	if index >= 0 and index < button_container.get_child_count():
		button_container.get_child(index).pressed.emit()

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
