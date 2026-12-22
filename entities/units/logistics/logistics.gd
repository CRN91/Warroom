extends Unit
class_name Logistics

const ENEMY_TEX: Texture2D = preload("res://assets/logir.png")

func _ready() -> void:
	_apply_team_shade()
	update_ui()

func set_enemy() -> void:
	var spr: Sprite2D = $Sprite2D
	var old_w: float = float(spr.texture.get_width()) if spr.texture != null else 64.0
	spr.texture = ENEMY_TEX
	spr.scale = Vector2.ONE * (old_w / maxf(1.0, float(ENEMY_TEX.get_width())))
	team = 2
