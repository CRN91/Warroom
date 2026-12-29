extends Node2D
class_name Resupply

@export var min_reserve: int = 10

var piece: Node2D

func _ready() -> void:
	piece = get_parent()

# Transfers resources from this supplier piece to a recipient ally
func supply_target(recipient: Unit) -> void:
	var resource_gap: int = recipient.get_max_resources() - recipient.get_resources()
	if resource_gap <= 0:
		return

	var available: int = piece.get_resources() - min_reserve
	var amount_to_give: int = mini(resource_gap, available)
	if amount_to_give <= 0:
		return

	piece.deplete(amount_to_give)
	recipient.restore(amount_to_give)
