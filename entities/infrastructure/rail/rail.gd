extends Node2D
class_name Rail

## Functions to change the rail texture to broken or repaired

const BROKEN_TEXTURE = preload("res://assets/rail_broken.png")
const INTACT_TEXTURE = preload("res://assets/rail.png")

var hex_pos: Vector2i  # Axial coords of this rail hex
var broken: bool = false

func break_rail():
	broken = true
	if has_node("Sprite2D") and BROKEN_TEXTURE:
		$Sprite2D.texture = BROKEN_TEXTURE
	else:
		modulate = Color(0.6, 0.15, 0.15)

func repair_rail():
	broken = false
	if has_node("Sprite2D") and INTACT_TEXTURE:
		$Sprite2D.texture = INTACT_TEXTURE
	else:
		modulate = Color(1.0, 1.0, 1.0)
