extends CenterContainer
class_name CityPickerDialog

## Modal popup that asks the player which city pays for a decision-card purchase.

signal closed

@onready var prompt_label: Label = $Panel/VBox/PromptLabel
@onready var button_list: VBoxContainer = $Panel/VBox/CityButtons

func open(cities: Array, cost: int, on_pick: Callable) -> void:
	prompt_label.text = "Select a city to pay %d resources:" % cost

	for child: Node in button_list.get_children():
		child.queue_free()

	for c: Node in cities:
		var city := c as City
		var btn := Button.new()
		btn.text = "%s (%d resources)" % [city.name, city.get_resources()]
		btn.pressed.connect(func() -> void:
			hide()
			on_pick.call(city)
			closed.emit()
		)
		button_list.add_child(btn)

	show()
