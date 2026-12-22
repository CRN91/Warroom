extends Unit
class_name Infantry

func _ready() -> void:
	_apply_team_shade()
	update_ui()

func is_combatant() -> bool:
	return true
