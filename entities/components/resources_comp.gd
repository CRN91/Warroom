extends Node2D
class_name Resources

@export var max_resources: int = 100
@export var initial_resources: int = -1 # -1 means start full (max_resources)
@export var weekly_resupply_rate: int = 0
var resources : int # Current resources

func _ready() -> void:
	resources = max_resources if initial_resources < 0 else mini(initial_resources, max_resources)
	
func get_resources() -> int:
	return resources
	
func deplete(amount: int) -> bool:
	resources -= amount
	if resources <= 0:
		return true
	return false

func set_max_resources(new_max: int) -> void:
	max_resources = new_max
	
func get_max_resources() -> int:
	return max_resources

func set_resupply_rate(rate: int) -> void:
	weekly_resupply_rate = rate

func resupply(amount: int) -> void:
	resources += amount
	if resources > max_resources:
		resources = max_resources

# Called once per game week
func clock_cycle() -> void:
	resupply(weekly_resupply_rate)
