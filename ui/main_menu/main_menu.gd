extends Control

@onready var version_label: Label = $VersionLabel
@onready var controls_popup: CenterContainer = $ControlsPopup

func _ready() -> void:
	version_label.text = Events.VERSION
	controls_popup.hide()

func _on_new_game_button_pressed() -> void:
	get_tree().change_scene_to_file("res://game/game.tscn")

func _on_controls_button_pressed() -> void:
	controls_popup.visible = not controls_popup.visible

func _on_close_controls_pressed() -> void:
	controls_popup.hide()

func _on_quit_button_pressed() -> void:
	get_tree().quit()
