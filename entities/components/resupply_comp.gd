extends Node
class_name Resupply

## Handles automatic supply flow from higher-rank suppliers to adjacent units:
##   rank 3 = Cities -> rank 2 = Engineers & Trains -> rank 1 = Combat units

@export var supplier_rank: int = 1
@export var supplier_reserve: int = 0
@export var can_receive: bool = true

var _piece: Unit

func _ready() -> void:
	_piece = get_parent() as Unit

func process_resupply(grid: HexGrid) -> void:
	if not can_receive:
		return
	var donor: Unit = find_best_donor(grid)
	if donor != null:
		receive_from(donor)

func find_best_donor(grid: HexGrid) -> Unit:
	var hex: Variant = _piece.get_hex()
	if hex == null:
		return null

	var best_donor: Unit = null
	var best_rank: int = -1

	for adj: Vector2i in _piece.HEX.axial_neighbours(hex):
		if not grid.Grid.has(adj):
			continue
		var candidate := grid.get_piece(adj) as Unit
		if candidate == null or candidate.team != _piece.team:
			continue
		# Trains auto-load only at capitals (they deliver TO towns)
		if supplier_rank >= 2 and candidate is City and _piece is Train and not (candidate as City).is_capital:
			continue
		var donor_supply := candidate.get_node_or_null("Resupply") as Resupply
		if donor_supply == null:
			continue
		if donor_supply.supplier_rank > supplier_rank and donor_supply.supplier_rank > best_rank:
			var min_reserve: int = donor_supply.supplier_reserve if candidate is City else maxi(donor_supply.supplier_reserve, 1)
			if candidate.get_resources() > min_reserve:
				best_donor = candidate
				best_rank = donor_supply.supplier_rank

	return best_donor

func receive_from(donor: Unit) -> void:
	var gap: int = _piece.get_max_resources() - _piece.get_resources()
	var donor_res := donor.get_node_or_null("Resupply") as Resupply
	var reserve: int = donor_res.supplier_reserve if donor_res != null else 0
	if not (donor is City):
		reserve = maxi(reserve, 1)   # unit donors never kill themselves by transferring

	var available: int = donor.get_resources() - reserve
	if gap <= 0 or available <= 0:
		return

	var take: int = mini(gap, available)
	donor.deplete(take)
	_piece.replenish(take)
	if take > 0:
		_piece.mark_resupplied()
