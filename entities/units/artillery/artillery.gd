extends Unit
class_name Artillery

func _ready():
	_apply_team_shade()
	update_ui()

func is_combatant(): return true
