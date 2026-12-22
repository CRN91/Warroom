extends Node
class_name Resources

## Stores supplies (which also act as health) and weekly income/drain.

@export var MAX_RESC: int = 100
@export var replenish_rate: int = 0
@export var deplete_rate: int = 0

var resources: int = 0

func _ready() -> void:
	resources = MAX_RESC

func get_resources() -> int: return resources
func get_max_resources() -> int: return MAX_RESC
func set_max_resources(value: int) -> void: MAX_RESC = value
func get_space() -> int: return MAX_RESC - resources

func deplete(amount: int) -> bool:
	resources = maxi(0, resources - amount)
	return resources <= 0

func replenish(amount: int) -> void:
	resources = mini(resources + amount, MAX_RESC)

func clock_cycle() -> bool:
	if replenish_rate > 0:
		replenish(replenish_rate)
		return false
	return deplete(deplete_rate)

func clock_cycle_depleting_only() -> bool:
	return deplete(deplete_rate)
