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
const FATIGUED_WEEKS := 10
const DEFAULT_UNIT_NAMES := ["Adam", "Baker", "Charlie", "David", "Edward", "Frank", "George", "Henry", "Ida", "John", "King", "Lincoln"]

# Board state
var grid
var fog_of_war
var cities = []
var units = []
var player_capital: City
var enemy_capital: City
var _next_name_index: int = 0

func setup(board_grid, board_fog = null) -> void:
	grid = board_grid
	fog_of_war = board_fog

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
	player_cap.capital_captured.connect(func(city): capital_captured.emit(city))
	player_capital = player_cap
	cities.append(player_cap)

	# Enemy capital (top)
	var enemy_cap = CITY.instantiate()
	add_child(enemy_cap, true)
	enemy_cap.set_enemy()
	enemy_cap.is_capital = true
	enemy_cap.capital_captured.connect(func(city): capital_captured.emit(city))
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
func _free_hex_near(centre: Vector2i):
	for candidate in HexUtils.utils.axial_radius(centre, grid.radius):
		if grid.Grid.has(candidate) and grid.is_passable(candidate) and grid.get_piece(candidate) == null:
			return candidate
	return null

# Resolves a reference ("player_capital", "enemy_capital", "active_unit", hex tag, or city name) to a hex
func _find_anchor_hex(ref, anchor_unit = null):
	var key := str(ref)
	if key == "active_unit" and is_instance_valid(anchor_unit):
		return anchor_unit.get_hex()
	if key == "player_capital" and player_capital != null:
		return player_capital.get_hex()
	if key == "enemy_capital" and enemy_capital != null:
		return enemy_capital.get_hex()
	var tagged_hex = grid.find_hex_by_tag(key)
	if tagged_hex != null:
		return tagged_hex
	for city in cities:
		if city.name == key or city.unit_name == key:
			return city.get_hex()
	return null

# Turns a "near" value from deck.json into an empty hex to spawn on
func _resolve_spawn_hex(near):
	if near is Array and near.size() == 2:
		var exact_hex := Vector2i(int(near[0]), int(near[1]))
		if grid.Grid.has(exact_hex) and grid.is_passable(exact_hex) and grid.get_piece(exact_hex) == null:
			return exact_hex
		return _free_hex_near(exact_hex) if grid.Grid.has(exact_hex) else null

	var anchor_hex = _find_anchor_hex(near)
	return _free_hex_near(anchor_hex) if anchor_hex != null else null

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
		if unit.get_hex() == null:
			continue
		if unit_matches_filter(unit, filter):
			matches.append(unit)
	return matches

# Checks if a single unit matches a filter dictionary (default_team = 0 skips team check unless specified)
func unit_matches_filter(unit, filter: Dictionary, default_team: int = 1) -> bool:
	if unit == null or unit.get_hex() == null:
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

	var neighbours: Array[Vector2i] = grid.get_neighbours(unit.get_hex())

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

# Deducts a card choice cost from the player's capital without neutralising it
func pay_cost(cost: int) -> void:
	if cost <= 0 or player_capital == null:
		return
	player_capital.resource_comp.resources = maxi(0, player_capital.get_resources() - cost)

# Card based kill or deplete unit resources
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
					unit.set_neutral()
				else:
					_die(unit)

# Finds a valid hex, adds a tag and returns the hex, null if none found
func modify_hex(action: Dictionary, anchor_unit = null):
	var target_hex = _resolve_target_hex(action, anchor_unit)
	if target_hex == null:
		return null

	if action.has("tag"):
		grid.add_hex_tag(target_hex, str(action["tag"]))
	if action.has("remove_tag"):
		grid.remove_hex_tag(target_hex, str(action["remove_tag"]))
	return target_hex

# Returns all enemy units currently hidden in fog (optionally filtered by unit_type)
func _hidden_enemies(wanted_type: String = "") -> Array:
	var hidden: Array = []
	for unit in units:
		if unit.is_allied or unit.get_hex() == null:
			continue
		if fog_of_war != null and fog_of_war.is_hex_visible(unit.get_hex()):
			continue
		if wanted_type != "" and unit.get_unit_type() != wanted_type:
			continue
		hidden.append(unit)
	return hidden

func has_hidden_enemy(wanted_type: String = "") -> bool:
	return not _hidden_enemies(wanted_type).is_empty()

# Places a translucent intel ghost on a fogged hex (real hidden enemy, fuzzy nearby hex, or fake decoy)
func place_intel_marker(action: Dictionary) -> bool:
	if fog_of_war == null:
		return false

	var wanted_type: String = str(action.get("unit_type", ""))
	var turns: int = int(action.get("turns", FogOfWar.GHOST_START_TURNS))

	if bool(action.get("fake", false)):
		var fake_hex = _resolve_target_hex(action)
		if fake_hex != null and not fog_of_war.is_hex_visible(fake_hex):
			return fog_of_war.add_intel_ghost(fake_hex, wanted_type if wanted_type != "" else "infantry", turns)
		var fogged_hexes: Array = grid.Grid.keys().filter(func(hex): return grid.is_passable(hex) and not fog_of_war.is_hex_visible(hex))
		if fogged_hexes.is_empty():
			return false
		return fog_of_war.add_intel_ghost(fogged_hexes.pick_random(), wanted_type if wanted_type != "" else "infantry", turns)

	var hidden_enemies := _hidden_enemies(wanted_type)
	if hidden_enemies.is_empty():
		return false

	var chosen = hidden_enemies.pick_random()
	var inaccuracy: int = int(action.get("inaccuracy", 0))
	var marker_hex: Vector2i = chosen.get_hex()
	if inaccuracy > 0:
		var nearby: Array = [marker_hex]
		for candidate in HexUtils.utils.axial_radius(marker_hex, inaccuracy):
			if grid.Grid.has(candidate) and grid.is_passable(candidate) and not fog_of_war.is_hex_visible(candidate):
				nearby.append(candidate)
		marker_hex = nearby.pick_random()

	return fog_of_war.add_intel_ghost(marker_hex, chosen.get_unit_type(), turns)

func _resolve_target_hex(action: Dictionary, anchor_unit = null):
	var exact: bool = bool(action.get("exact", false))

	if action.has("hex") and action["hex"] is Array and action["hex"].size() == 2:
		var exact_hex := Vector2i(int(action["hex"][0]), int(action["hex"][1]))
		return exact_hex if grid.Grid.has(exact_hex) else null

	if action.has("near"):
		var anchor_hex = _find_anchor_hex(action["near"], anchor_unit)
		if anchor_hex == null:
			return null
		return anchor_hex if exact else _free_hex_near(anchor_hex)

	if is_instance_valid(anchor_unit) and anchor_unit.get_hex() != null:
		return anchor_unit.get_hex() if exact else _free_hex_near(anchor_unit.get_hex())

	# Fallback: pick a random empty passable hex on the board
	var empty_hexes: Array = grid.Grid.keys().filter(func(hex): return grid.is_passable(hex) and grid.get_piece(hex) == null)
	return empty_hexes.pick_random() if not empty_hexes.is_empty() else null

func _piece_matches_label(piece, label: String) -> bool:
	match label:
		"player_capital": return piece == player_capital
		"enemy_capital": return piece == enemy_capital
		"player_city": return piece is City and not piece.is_neutral and piece.is_allied
		"enemy_city": return piece is City and not piece.is_neutral and not piece.is_allied
		"any_city": return piece is City
		"ally_unit": return not (piece is City) and piece.is_allied
		"enemy_unit": return not (piece is City) and not piece.is_allied
	push_error("Board: a card uses an unknown piece '%s'" % label)
	return false

# Removes a dead piece from the grid, unit list, and scene tree
func _die(dead_piece) -> void:
	# Clear any combatant targeting this dead piece
	for unit in units:
		if unit.attack_comp and unit.attack_comp.target == dead_piece:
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

# Collects hexes of stationary movable units grouped by team for pathfinding
func get_idle_unit_hexes() -> Dictionary:
	var allied: Array[Vector2i] = []
	var enemy: Array[Vector2i] = []
	for unit in units:
		if not unit.can_move():
			continue
		var unit_hex = unit.get_hex()
		if unit_hex == null:
			continue
		var move_comp = unit.movement_comp
		if move_comp.destination == null and move_comp.path.is_empty():
			if unit.is_allied:
				allied.append(unit_hex)
			else:
				enemy.append(unit_hex)
	return { "allied": allied, "enemy": enemy, "all": allied + enemy }

func _has_adjacent_hostile(unit) -> bool:
	var unit_hex = unit.get_hex()
	if unit_hex == null:
		return false
	for adj in grid.get_neighbours(unit_hex):
		var adj_piece = grid.get_piece(adj)
		if adj_piece != null and adj_piece.is_allied != unit.is_allied and not (adj_piece is City and adj_piece.is_neutral):
			return true
	return false

# Resolves all combat simultaneously
func resolve_all_combat() -> void:
	# If a hostile unit blocks a moving combatant's next step, stop and fight instead of stalling
	var idle_hexes: Dictionary = {}
	for unit in units:
		if not unit.is_combatant or not unit.can_move() or unit.attack_comp == null:
			continue
		if unit.attack_comp.has_blind_order() or unit.attack_comp.target != null:
			continue
		if not _has_adjacent_hostile(unit):
			continue
		if idle_hexes.is_empty():
			idle_hexes = get_idle_unit_hexes()
		var next_hex = unit.movement_comp.get_next_step(grid, idle_hexes)
		if next_hex == null:
			continue
		var blocker = grid.get_piece(next_hex)
		if blocker != null and blocker.is_allied != unit.is_allied and not (blocker is City and blocker.is_neutral):
			if unit.can_attack_hex(next_hex, grid):
				unit.movement_comp.clear_movement()
				unit.set_attack_target(blocker)

	var shots = []   # [{ "attacker": unit, "target": piece }]

	# Get all attack targets
	for unit in units:
		if not unit.is_combatant or unit.attack_comp == null:
			continue
		if unit.attack_comp.has_blind_order():
			var fire_hex = unit.attack_comp.consume_blind_order()
			var victim = grid.get_piece(fire_hex)
			shots.append({ "attacker": unit, "target": victim })
		else:
			var target = unit.attack_comp.get_target(grid, fog_of_war)
			if target != null:
				shots.append({ "attacker": unit, "target": target })

	# Apply all attacks
	var to_die = []
	var raiders = []
	for shot in shots:
		var attacker = shot["attacker"]
		var victim = shot["target"]
		if attacker.attack(victim):
			if victim is City:
				victim.set_neutral()
			elif not (victim in to_die):
				to_die.append(victim)
				# Raid the remains if an adjacent unit kills a logistics unit
				if victim.get_unit_type() == "logistics" and attacker.get_hex() != null and victim.get_hex() != null:
					if HexUtils.utils.axial_distance(attacker.get_hex(), victim.get_hex()) == 1 and grid.is_crossable(attacker.get_hex(), victim.get_hex()):
						raiders.append(attacker)

	# Remove dead units
	for unit in units:
		if unit.get_resources() <= 0 and not (unit in to_die):
			to_die.append(unit)
	for raider in raiders:
		if not (raider in to_die):
			raider.restore(LOGISTICS_RAID_BONUS)
	for dead_piece in to_die:
		_die(dead_piece)

	check_city_captures()

# Checks all cities at 0 resources for uncontested adjacent capture
func check_city_captures() -> void:
	for city in cities:
		city.check_capture(grid)

# Weekly unit tick: drain supplies, remove starved units, age, apply fatigue, and unfreeze
func tick_units() -> void:
	for unit in units.duplicate():
		if unit.auto_deplete():
			_die(unit)
			continue
		unit.weeks += 1
		if unit.weeks > FATIGUED_WEEKS:
			unit.add_tag("fatigued")
		unit.unfreeze()

# Transfers resources from the higher-tier supplier to the lower-tier ally
func supply(piece_a, piece_b) -> void:
	if (piece_a is City and piece_a.is_neutral) or (piece_b is City and piece_b.is_neutral):
		return
	# Supplies can't cross a river without a bridge
	if not grid.is_crossable(piece_a.get_hex(), piece_b.get_hex()):
		return
	if piece_a.can_supply() and piece_a.supply_tier > piece_b.supply_tier:
		piece_a.supply_target(piece_b)
	elif piece_b.can_supply() and piece_b.supply_tier > piece_a.supply_tier:
		piece_b.supply_target(piece_a)

# Resolves all queued unit movement together
func resolve_all_movement() -> void:
	# Collects every unfrozen unit's desired next hex for this turn
	var idle_hexes := get_idle_unit_hexes()
	var wants: Dictionary = {}   # unit -> Vector2i
	for unit in units:
		if not unit.can_move() or unit.is_frozen:
			continue
		var next_hex = unit.movement_comp.get_next_step(grid, idle_hexes)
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
				unit.movement_comp.clear_movement()
				if unit.is_combatant and unit.can_attack_hex(target, grid):
					unit.set_attack_target(occupant)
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
