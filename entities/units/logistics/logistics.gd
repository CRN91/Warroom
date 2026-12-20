extends Unit
class_name Logistics

func _ready() -> void:
	$Sprite2D.material.set_shader_parameter("new_color", Color(0.126, 0.207, 0.065, 1.0))
	update_ui()

func set_enemy():
	$Sprite2D.texture = load("res://assets/logir.png")
	team = 2
