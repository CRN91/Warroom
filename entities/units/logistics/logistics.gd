extends Unit
class_name Logistics

func _ready() -> void:
	$Sprite2D.material.set_shader_parameter("new_color", Color(0.126, 0.207, 0.065, 1.0))
	update_ui()

func set_enemy():
	# The enemy art is a bigger image (400px vs the player's 64px) and the unit
	# root is already scaled to the board, so shrink the sprite by the same ratio
	# to keep the enemy truck the same on-board size as yours.
	var old_w: float = $Sprite2D.texture.get_width()
	var tex: Texture2D = load("res://assets/logir.png")
	$Sprite2D.texture = tex
	$Sprite2D.scale = Vector2.ONE * (old_w / tex.get_width())
	team = 2
