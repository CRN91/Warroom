extends Unit
class_name Artillery

## Long-range support piece. Fires like any other combatant — no set-up step.

func _ready():
	_apply_team_shade()
	update_ui()

func is_combatant(): return true
