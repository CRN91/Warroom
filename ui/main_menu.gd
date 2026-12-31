extends Control

@onready var new_game_button: Button = $CenterContainer/VBoxContainer/NewGameButton

func _ready() -> void:
	new_game_button.grab_focus()

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.is_action_pressed("select"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused is Button and not focused.disabled:
			get_viewport().set_input_as_handled()
			focused.pressed.emit()

func _on_new_game_button_pressed() -> void:
	get_tree().change_scene_to_file("res://game/game.tscn")

func _on_quit_button_pressed() -> void:
	get_tree().quit()
