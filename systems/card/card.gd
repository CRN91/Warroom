extends Panel
class_name CardUI

signal choice_made(choice: Dictionary)

@onready var lbl_type = $VBoxContainer/type
@onready var lbl_text = $VBoxContainer/text
@onready var button_container = $VBoxContainer/ButtonContainer

# Updates the UI based on the dictionary passed from the Deck
func display_card(card_data: Dictionary) -> void:
	lbl_type.text = str(card_data.get("type", "")).capitalize()
	lbl_text.text = str(card_data.get("text", ""))

	for child in button_container.get_children():
		child.queue_free()

	# Decision card buttons
	if card_data.get("type", "") == "decision":
		button_container.show()
		for choice in card_data.get("choices", []):
			var btn := Button.new()
			var label := str(choice.get("label", "OK"))
			btn.text = label
			btn.pressed.connect(func():
				print("Card '%s': selected '%s'" % [card_data.get("id", ""), label])
				choice_made.emit(choice)
				button_container.hide()
			)
			button_container.add_child(btn)
	else:
		# Hides buttons for Intel and Event cards
		button_container.hide()

	# Show the panel
	show()

# Appends follow-up outcome text onto a displayed Intel or Event card
func append_text(extra_text: String) -> void:
	if extra_text != "":
		lbl_text.text += "\n\n" + extra_text

# Replaces decision prompt text with the outcome of the player's choice
func show_outcome(outcome_text: String) -> void:
	if outcome_text != "":
		lbl_text.text = outcome_text
