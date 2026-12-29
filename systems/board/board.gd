extends Node2D
class_name Board

signal capital_captured(city: City)

# Preloaded board scenes
const UNIT_SCENES := {
	"infantry": preload("res://entities/units/infantry.tscn"),
	"logistics": preload("res://entities/units/logistics.tscn"),
	"artillery": preload("res://entities/units/artillery.tscn"),
}
# Every filter a card can use in "target_unit" or "if"
const UNIT_FILTERS := [
	"team", "unit_type", "min_weeks", "max_weeks", "min_resources", "max_resources",
	"min_attacks_made", "min_times_attacked", "min_hexes_moved", "has_tag", "not_tag",
	"on_hex_tag", "near_piece", "near_terrain", "near_hex_tag",
]
const CITY = preload("res://entities/infrastructure/city.tscn")
const LOGISTICS_RAID_BONUS := 20
const DEFAULT_UNIT_NAMES := ["Adam", "Baker", "Charlie", "David", "Edward", "Frank", "George", "Henry", "Ida", "John", "King", "Lincoln"]

# Board state
var grid
var cities = []
var units = []
var player_capital: City
var enemy_capital: City
var _next_name_index: int = 0

func setup(board_grid) -> void:
	grid = board_grid

# Spawns each side's capital city
func generate_capitals() -> void:
	var margin: int = grid.radius - 1
	var top_hexes: Array = grid.Grid.keys().filter(func(hex): return hex.y <= -margin)
	var bottom_hexes: Array = grid.Grid.keys().filter(func(hex): return hex.y >= margin)

	# Player capital (bottom)
	var player_cap = CITY.instantiate()
	add_child(player_cap, true)
	player_cap.set_hex(bottom_hexes.pick_random(), grid)
	player_cap.is_capital = true
	player_cap.capital_captured.connect(func(c): capital_captured.emit(c))
	player_capital = player_cap
	cities.append(player_cap)

	# Enemy capital (top)
	var enemy_cap = CITY.instantiate()
	add_child(enemy_cap, true)
	enemy_cap.set_enemy()
	enemy_cap.is_capital = true
	enemy_cap.capital_captured.connect(func(c): capital_captured.emit(c))
	enemy_cap.set_hex(top_hexes.pick_random(), grid)
	enemy_capital = enemy_cap
	cities.append(enemy_cap)

	# Temp neutral central city
	var center_city = CITY.instantiate()
	add_child(center_city, true)
	center_city.set_enemy()
	center_city.resource_comp.set_max_resources(300)
	center_city.resource_comp.resources = 200
	center_city.set_hex(Vector2i(0, 0), grid)
	cities.append(center_city)

	# Starting enemy infantry near the enemy capital for testing
	spawn_unit({ "unit": "infantry", "team": 2, "near": "enemy_capital" })

# Finds the closest empty passable hex around a starting hex
func _free_hex_near(center: Vector2i):
	for candidate in HexUtils.utils.axial_radius(center, grid.radius):
		if grid.Grid.has(candidate) and grid.is_passable(candidate) and grid.get_piece(candidate) == null:
			return candidate
	return null

# Turns a "near" value from deck.json into an empty hex to spawn on
func _resolve_spawn_hex(near):
	# Specific coords
	if near is Array and near.size() == 2:
		var exact_hex := Vector2i(int(near[0]), int(near[1]))
		if grid.Grid.has(exact_hex) and grid.is_passable(exact_hex) and grid.get_piece(exact_hex) == null:
			return exact_hex
		return _free_hex_near(exact_hex) if grid.Grid.has(exact_hex) else null

	# Capital city or tagged hex
	var target_city: City = null
	if near == "player_capital":
		target_city = player_capital
	elif near == "enemy_capital":
		target_city = enemy_capital
	else:
		var tagged_hex = grid.find_hex_by_tag(str(near))
		if tagged_hex != null:
			return _free_hex_near(tagged_hex)
		for city in cities:
			if city.name == str(near) or city.unit_name == str(near):
				target_city = city
				break

	if target_city == null or target_city.get_hex() == null:
		return null
	return _free_hex_near(target_city.get_hex())

# Spawns a unit from a card action
func spawn_unit(unit_data: Dictionary):
	var unit_type: String = unit_data.get("unit", "")
	if not UNIT_SCENES.has(unit_type):
		push_error("Board: a card spawns an unknown unit '%s'" % unit_type)
		return null

	var spawn_hex = _resolve_spawn_hex(unit_data.get("near", "player_capital"))
	if spawn_hex == null:
		return null

	var new_unit = UNIT_SCENES[unit_type].instantiate()
	add_child(new_unit, true)
	if int(unit_data.get("team", 1)) != 1:
		new_unit.set_enemy()

	# Optional card overrides for unit properties
	if unit_data.has("unit_name"):
		new_unit.unit_name = str(unit_data["unit_name"])
	elif unit_data.has("name"):
		new_unit.unit_name = str(unit_data["name"])
	if unit_data.has("commander"):
		new_unit.commander = str(unit_data["commander"])
	if unit_data.has("gender"):
		new_unit.gender = str(unit_data["gender"])
	elif _next_name_index % 2 == 1:
		new_unit.gender = "Female"

	# Fallback phonetic names for testing/readability if none were supplied
	if new_unit.unit_name == "":
		new_unit.unit_name = DEFAULT_UNIT_NAMES[_next_name_index % DEFAULT_UNIT_NAMES.size()]
		_next_name_index += 1
	if new_unit.commander == "":
		new_unit.commander = "Col. " + new_unit.unit_name
	if unit_data.has("tags"):
		new_unit.tags = unit_data["tags"].duplicate()
	if unit_data.has("max_resources"):
		new_unit.resource_comp.set_max_resources(int(unit_data["max_resources"]))
	if bool(unit_data.get("fill", false)):
		new_unit.restore(new_unit.get_max_resources())

	new_unit.move_to(spawn_hex, null, grid)
	if new_unit.get_hex() == null:
		new_unit.queue_free()
		return null

	new_unit.unfreeze()
	units.append(new_unit)
	return new_unit

# Returns all units matching a card's "target_unit" filter dictionary
func find_matching_units(filter: Dictionary) -> Array:
	var matches: Array = []
	for unit in units:
		if not is_instance_valid(unit) or unit.get_hex() == null:
			continue
		if unit_matches_filter(unit, filter):
			matches.append(unit)
	return matches

# Checks if a single unit matches a filter dictionary (default_team = 0 skips team check unless specified)
func unit_matches_filter(unit, filter: Dictionary, default_team: int = 1) -> bool:
	if not is_instance_valid(unit) or unit.get_hex() == null:
		return false

	for key in filter:
		if not key in UNIT_FILTERS:
			push_error("Board: a card uses an unknown filter '%s'" % key)
			return false

	if filter.has("team") or default_team != 0:
		var wanted_team: int = int(filter.get("team", default_team))
		if wanted_team == 1 and not unit.is_allied:
			return false
		if wanted_team != 1 and unit.is_allied:
			return false

	if filter.has("unit_type") and unit.get_unit_type() != str(filter["unit_type"]):
		return false
	if filter.has("min_weeks") and unit.weeks < int(filter["min_weeks"]):
		return false
	if filter.has("max_weeks") and unit.weeks > int(filter["max_weeks"]):
		return false
	if filter.has("min_resources") and unit.get_resources() < int(filter["min_resources"]):
		return false
	if filter.has("max_resources") and unit.get_resources() > int(filter["max_resources"]):
		return false
	if filter.has("min_attacks_made") and unit.attacks_made < int(filter["min_attacks_made"]):
		return false
	if filter.has("min_times_attacked") and unit.times_attacked < int(filter["min_times_attacked"]):
		return false
	if filter.has("min_hexes_moved") and unit.hexes_moved < int(filter["min_hexes_moved"]):
		return false
	if filter.has("has_tag") and not unit.has_tag(str(filter["has_tag"])):
		return false
	if filter.has("not_tag") and unit.has_tag(str(filter["not_tag"])):
		return false
	if filter.has("on_hex_tag") and not grid.has_hex_tag(unit.get_hex(), str(filter["on_hex_tag"])):
		return false

	# Adjacent hex checks
	var needs_piece_check: bool = filter.has("near_piece") and not filter["near_piece"].is_empty()
	var needs_terrain_check: bool = filter.has("near_terrain") and not filter["near_terrain"].is_empty()
	var needs_hex_tag_check: bool = filter.has("near_hex_tag") and not filter["near_hex_tag"].is_empty()
	if not needs_piece_check and not needs_terrain_check and not needs_hex_tag_check:
		return true

	var neighbours: Array = HexUtils.utils.axial_neighbours(unit.get_hex())

	if needs_piece_check:
		for wanted_label in filter["near_piece"]:
			var found := false
			for adj in neighbours:
				var adj_piece = grid.get_piece(adj)
				if adj_piece != null and _piece_matches_label(adj_piece, str(wanted_label)):
					found = true
					break
			if not found:
				return false

	if needs_terrain_check:
		var unit_hex: Vector2i = unit.get_hex()
		for wanted_terrain in filter["near_terrain"]:
			var label := str(wanted_terrain)
			if not grid.TERRAIN_TYPES.has(label) and not label in ["river", "bridge", "broken_bridge"]:
				push_error("Board: a card uses an unknown terrain '%s'" % label)
				return false
			var found := false
			for adj in neighbours:
				if not grid.Grid.has(adj):
					continue
				if label == "river" and grid.is_river_edge(unit_hex, adj):
					found = true
					break
				elif grid.get_crossing(unit_hex, adj) == label:
					found = true
					break
				elif grid.get_terrain(adj) == label:
					found = true
					break
			if not found:
				return false

	if needs_hex_tag_check:
		for wanted_tag in filter["near_hex_tag"]:
			var found = grid.has_hex_tag(unit.get_hex(), str(wanted_tag))
			if not found:
				for adj in neighbours:
					if grid.has_hex_tag(adj, str(wanted_tag)):
						found = true
						break
			if not found:
				return false

	return true

# Applies a "modify_unit" card action (resources delta or kill, no team swapping)
func modify_unit(unit, action: Dictionary) -> void:
	if not is_instance_valid(unit):
		return

	if bool(action.get("kill", false)):
		if not (unit is City):
			_die(unit)
		return

	if action.has("resources"):
		var delta: int = int(action["resources"])
		if delta > 0:
			unit.restore(delta)
		elif delta < 0:
			if unit.deplete(-delta):
				if unit is City:
					unit.resource_comp.resources = maxi(0, unit.get_resources())
				else:
					_die(unit)

# Applies a "modify_hex" card action (adds or removes a string tag on a hex)
# Returns the modified hex Vector2i, or null if no valid hex was found
func modify_hex(action: Dictionary, anchor_unit = null):
	var target_hex = _resolve_target_hex(action, anchor_unit)
	if target_hex == null:
		return null

	if action.has("tag"):
		grid.add_hex_tag(target_hex, str(action["tag"]))
	if action.has("remove_tag"):
		grid.remove_hex_tag(target_hex, str(action["remove_tag"]))
	return target_hex

func _resolve_target_hex(action: Dictionary, anchor_unit = null):
	var exact: bool = bool(action.get("exact", false))

	if action.has("hex") and action["hex"] is Array and action["hex"].size() == 2:
		var exact_hex := Vector2i(int(action["hex"][0]), int(action["hex"][1]))
		return exact_hex if grid.Grid.has(exact_hex) else null

	if action.has("near"):
		var near = action["near"]
		var anchor_hex = null
		if near == "active_unit" and is_instance_valid(anchor_unit):
			anchor_hex = anchor_unit.get_hex()
		elif near == "player_capital" and is_instance_valid(player_capital):
			anchor_hex = player_capital.get_hex()
		elif near == "enemy_capital" and is_instance_valid(enemy_capital):
			anchor_hex = enemy_capital.get_hex()
		else:
			anchor_hex = grid.find_hex_by_tag(str(near))
			if anchor_hex == null:
				for city in cities:
					if is_instance_valid(city) and (city.name == str(near) or city.unit_name == str(near)):
						anchor_hex = city.get_hex()
						break
		if anchor_hex == null:
			return null
		return anchor_hex if exact else _free_hex_near(anchor_hex)

	if is_instance_valid(anchor_unit) and anchor_unit.get_hex() != null:
		return anchor_unit.get_hex() if exact else _free_hex_near(anchor_unit.get_hex())

	# Fallback: pick a random empty passable hex on the board
	var empty_hexes: Array = grid.Grid.keys().filter(func(h): return grid.is_passable(h) and grid.get_piece(h) == null)
	return empty_hexes.pick_random() if not empty_hexes.is_empty() else null

func _piece_matches_label(piece, label: String) -> bool:
	match label:
		"player_capital": return piece == player_capital
		"enemy_capital": return piece == enemy_capital
		"player_city": return piece is City and piece.is_allied
		"enemy_city": return piece is City and not piece.is_allied
		"any_city": return piece is City
		"ally_unit": return not (piece is City) and piece.is_allied
		"enemy_unit": return not (piece is City) and not piece.is_allied
	push_error("Board: a card uses an unknown piece '%s'" % label)
	return false

# Removes a dead piece from the grid, unit list, and scene tree
func _die(dead_piece) -> void:
	# Clear any combatant targeting this dead piece
	for unit in units:
		if is_instance_valid(unit) and unit.attack_comp and unit.attack_comp.target == dead_piece:
			unit.clear_attack_target()

	var dead_hex = dead_piece.get_hex()
	# Clear its grid slot
	if dead_hex != null and grid.Grid.has(dead_hex):
		grid.set_piece(dead_hex, null)
		if grid.is_passable(dead_hex):
			grid.enable_hex(dead_hex)

	# Remove from active units list
	if dead_piece in units:
		units.erase(dead_piece)

	# Delete node
	dead_piece.queue_free()

# Resolves all combat simultaneously
func resolve_all_combat() -> void:
	var shots = []   # [{ "attacker": unit, "target": piece }]

	# Get all attack targets
	for unit in units:
		if not is_instance_valid(unit) or not unit.is_combatant or unit.attack_comp == null:
			continue
		if unit.attack_comp.has_blind_order():
			var fire_hex = unit.attack_comp.consume_blind_order()
			var victim = grid.get_piece(fire_hex)
			shots.append({ "attacker": unit, "target": victim })
		else:
			var target = unit.attack_comp.get_target(grid)
			if target != null:
				shots.append({ "attacker": unit, "target": target })

	# Apply all attacks
	var to_die = []
	var raiders = []
	for shot in shots:
		var attacker = shot["attacker"]
		var victim = shot["target"]
		if not is_instance_valid(attacker):
			continue
		var target_valid: bool = victim != null and is_instance_valid(victim)
		if attacker.attack(victim if target_valid else null):
			if victim is City:
				victim.capture(attacker.is_allied)
			elif not (victim in to_die):
				to_die.append(victim)
				# Raid the remains if an adjacent unit kills a logistics unit
				if victim.get_unit_type() == "logistics" and attacker.get_hex() != null and victim.get_hex() != null:
					if HexUtils.utils.axial_distance(attacker.get_hex(), victim.get_hex()) == 1 and grid.is_crossable(attacker.get_hex(), victim.get_hex()):
						raiders.append(attacker)

	# Remove dead units
	for unit in units:
		if is_instance_valid(unit) and unit.get_resources() <= 0 and not (unit in to_die):
			to_die.append(unit)
	for raider in raiders:
		if is_instance_valid(raider) and not (raider in to_die):
			raider.restore(LOGISTICS_RAID_BONUS)
	for dead_piece in to_die:
		if is_instance_valid(dead_piece):
			_die(dead_piece)

# Weekly resource drain
func deplete_units() -> void:
	for unit in units.duplicate():
		if is_instance_valid(unit) and unit.auto_deplete():
			_die(unit)

# Transfers resources from the higher-tier supplier to the lower-tier ally
func supply(piece_a, piece_b) -> void:
	# Supplies can't cross a river without a bridge
	if not grid.is_crossable(piece_a.get_hex(), piece_b.get_hex()):
		return
	if piece_a.can_supply() and piece_a.supply_tier > piece_b.supply_tier:
		piece_a.supply_target(piece_b)
	elif piece_b.can_supply() and piece_b.supply_tier > piece_a.supply_tier:
		piece_b.supply_target(piece_a)

# Resets the frozen state on every active unit
func unfreeze_all() -> void:
	for unit in units:
		if is_instance_valid(unit):
			unit.unfreeze()

# Resolves all queued unit movement together
func resolve_all_movement() -> void:
	# Collects every unfrozen unit's desired next hex for this turn
	var wants: Dictionary = {}   # unit -> Vector2i
	for unit in units:
		if not is_instance_valid(unit) or not unit.can_move() or unit.is_frozen:
			continue
		var next_hex = unit.movement_comp.get_next_step(grid, units)
		if next_hex == null:
			continue
		# A manual path can lead over a bridge that has since been broken
		if not grid.is_passable(next_hex) or not grid.is_crossable(unit.get_hex(), next_hex):
			unit.movement_comp.clear_movement()
			continue
		wants[unit] = next_hex

	var moved_any := true
	while moved_any:
		moved_any = false

		for unit in wants.keys():
			if not wants.has(unit):
				continue

			var target: Vector2i = wants[unit]
			var occupant = grid.get_piece(target)

			# Highest resource unit priority into empty hex
			if occupant == null:
				var winner = _pick_priority_unit(target, wants)
				var prev_hex = winner.get_hex()
				winner.move_to(target, prev_hex, grid)
				if winner.get_hex() != prev_hex:
					winner.hexes_moved += 1
				winner.movement_comp.advance_order(target)
				wants.erase(winner)
				moved_any = true

			# Allied units swapping
			elif occupant in wants and wants[occupant] == unit.get_hex() and occupant.is_allied == unit.is_allied:
				_swap_units(unit, occupant)
				wants.erase(unit)
				wants.erase(occupant)
				moved_any = true

			# Blocked by a city
			elif occupant is City:
				unit.movement_comp.clear_movement()
				wants.erase(unit)

			# Blocked by an enemy unit
			elif occupant.is_allied != unit.is_allied:
				wants.erase(unit)

# Tie-breaker, highest resource units move first
func _pick_priority_unit(target: Vector2i, wants: Dictionary):
	var best_unit = null
	var best_resources := -1
	for unit in wants:
		if wants[unit] == target:
			var res: int = unit.get_resources()
			if res > best_resources:
				best_resources = res
				best_unit = unit
	return best_unit

# Swaps two allied units' hexes directly and advances both of their orders
func _swap_units(unit_a, unit_b) -> void:
	var hex_a: Vector2i = unit_a.get_hex()
	var hex_b: Vector2i = unit_b.get_hex()
	unit_a.movement_comp.force_hex(hex_b, grid)
	unit_b.movement_comp.force_hex(hex_a, grid)
	unit_a.movement_comp.advance_order(hex_b)
	unit_b.movement_comp.advance_order(hex_a)
	unit_a.hexes_moved += 1
	unit_b.hexes_moved += 1
