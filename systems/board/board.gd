extends Node2D
class_name Board

## Single owner of every piece on the map (units, cities, trains).
## Handles spawning, registration, card-driven transforms, sieges, and death.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")
const UNIT_SCENES := {
	"infantry":  preload("res://entities/units/infantry/infantry.tscn"),
	"artillery": preload("res://entities/units/artillery/artillery.tscn"),
	"logistics": preload("res://entities/units/logistics/logistics.tscn"),
}
const CITY_SCENE: PackedScene = preload("res://entities/infrastructure/city/city.tscn")

const COST := {
	"infantry":  600,
	"artillery": 900,
	"logistics": 500,
}

const NAME_ORDINALS := ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th",
	"9th", "11th", "13th", "17th", "21st", "42nd"]
const NAME_REGIONS := ["Lowland", "Greymoor", "Ashvale", "Northern", "Veldt",
	"Brennish", "Kalten", "Eastmark", "Hollow Vale"]
const NAME_CORPS := {
	"infantry":  ["Rifles", "Fusiliers", "Grenadiers", "Foot", "Pickets"],
	"artillery": ["Battery", "Guns", "Howitzers", "Field Guns"],
	"logistics": ["Sappers", "Pioneers", "Supply Corps", "Field Engineers"],
}

const SURRENDER_WEEKS: int = 3
const CAPITAL_HEX_SHARE: float = 0.88
const TOWN_HEX_SHARE: float = 0.64
const HEX_WIDTH: float = 500.0

var HEX = HEXGRID.new()
var s: GameServices

var units: Array[Unit] = []
var cities: Array[City] = []
var trains: Array[Train] = []
var state: Dictionary = {}             # story flags set by cards
var recent_death_hexes: Array[Vector2i] = []
var purchase_city: City = null         # anchor for "near": "purchased_city" spawns

func setup(services: GameServices) -> void:
	s = services
	s.rail_network.train_created.connect(_on_train_created)
	Events.city_captured.connect(_on_city_changed_hands)

# ── Spawning & registration ───────────────────────────────────────────────────

func _on_train_created(train_node: Node2D) -> void:
	var train := train_node as Train
	train.inject(s.grid, s.modifiers, s.terrain)
	train.set_player()
	trains.append(train)
	units.append(train)

func add_unit(type: String, hex: Vector2i, team: int = 1) -> Unit:
	var unit: Unit = (UNIT_SCENES[type] as PackedScene).instantiate()
	add_child(unit, true)
	unit.inject(s.grid, s.modifiers, s.terrain)
	unit.unit_type = type
	unit.name = generate_unit_name(type)
	units.append(unit)

	match team:
		2: unit.set_enemy()
		3: unit.set_coalition()
		0: unit.set_neutral()
		_: unit.set_player()

	unit.move_to(hex)
	if unit.get_hex() == null:
		units.erase(unit)
		unit.queue_free()
		return null

	unit.update_ui()
	return unit

func add_city(city_name: String, hex: Vector2i, team: int, capital: bool = false) -> City:
	var city: City = CITY_SCENE.instantiate()
	add_child(city, true)
	city.inject(s.grid, s.modifiers, s.terrain)
	city.name = city_name
	city.is_capital = capital
	cities.append(city)

	if capital:
		city.resource_comp.replenish_rate = 80
	else:
		city.resource_comp.set_max_resources(400)
		city.resource_comp.replenish_rate = 5
		city.resource_comp.resources = 120
	_fit_city_scale(city, capital)

	match team:
		2: city.set_enemy()
		0: city.set_neutral()
		_: city.set_player()

	city.set_hex(hex)
	city.update_ui()
	return city

func spawn_unit_near_city(type: String, city: City) -> Unit:
	var hex: Variant = _free_hex_near(city.get_hex())
	if hex == null:
		Events.notify("No free hex adjacent to %s." % city.name)
		return null
	var unit: Unit = add_unit(type, hex, city.team)
	s.fow.update_fow()
	return unit

func execute_purchase(city: City, cost: int, effects: Array) -> void:
	city.deplete(cost)
	purchase_city = city
	s.card_manager.resolve_effects(effects)
	purchase_city = null

# ── Card-driven board changes ─────────────────────────────────────────────────

func spawn_unit(effect: Dictionary) -> Unit:
	var type: String = str(effect.get("unit", "infantry"))
	var team: int = int(effect.get("team", 1))
	var hex: Variant = _resolve_spawn_hex(effect.get("near", "player_capital"))
	if hex == null:
		Events.notify("No room to deploy %s." % type)
		return null

	var unit: Unit = add_unit(type, hex, team)
	if unit == null:
		return null
	unit.unit_type = str(effect.get("unit_type", type))

	if effect.has("name"):          unit.name = str(effect["name"])
	if effect.has("tags"):          unit.tags = (effect["tags"] as Array).duplicate()
	if effect.has("max_resources"): unit.resource_comp.set_max_resources(int(effect["max_resources"]))
	if bool(effect.get("fill", false)): unit.replenish(unit.get_max_resources())

	for m: Dictionary in effect.get("modifiers", []):
		var mm: Dictionary = m.duplicate(true)
		mm["scope"] = "unit:%d" % unit.get_instance_id()
		s.modifiers.add_modifier(mm)

	s.fow.update_fow()
	return unit

func transform_units(effect: Dictionary) -> void:
	var scope: String = str(effect.get("scope", "player"))
	var pieces: Array = s.modifiers.select_pieces(units, cities, scope)
	if bool(effect.get("combatants_only", false)):
		pieces = pieces.filter(func(p: Unit) -> bool: return p.is_combatant())

	var count: int = int(effect.get("count", 1))
	var done: int = 0
	for p: Unit in pieces:
		if done >= count:
			break
		if effect.has("unit_type"):     p.unit_type = str(effect["unit_type"])
		if effect.has("rename"):        p.name = str(effect["rename"])
		if effect.has("add_tags"):      p.tags.append_array(effect["add_tags"])
		if effect.has("max_resources"): p.resource_comp.set_max_resources(int(effect["max_resources"]))
		if effect.has("set_resources"): p.resource_comp.resources = int(effect["set_resources"])
		if effect.has("replenish"):     p.replenish(int(effect["replenish"]))
		if effect.has("grant_attack"):  _grant_attack(p, effect["grant_attack"])
		for m: Dictionary in effect.get("modifiers", []):
			var mm: Dictionary = m.duplicate(true)
			mm["scope"] = "unit:%d" % p.get_instance_id()
			s.modifiers.add_modifier(mm)
		p.update_ui()
		done += 1

func generate_unit_name(type: String) -> String:
	var corps: Array = NAME_CORPS.get(type, ["Company"])
	var ordinal: String = NAME_ORDINALS[randi() % NAME_ORDINALS.size()]
	var corp: String = corps[randi() % corps.size()]
	if randf() < 0.6:
		var region: String = NAME_REGIONS[randi() % NAME_REGIONS.size()]
		return "%s %s %s" % [ordinal, region, corp]
	return "%s %s" % [ordinal, corp]

func _fit_city_scale(city: City, capital: bool) -> void:
	var spr: Sprite2D = city.get_node_or_null("Sprite2D")
	if spr == null or spr.texture == null:
		return
	var art_w: float = maxf(1.0, float(spr.texture.get_width()))
	var target: float = HEX_WIDTH * (CAPITAL_HEX_SHARE if capital else TOWN_HEX_SHARE)
	city.scale = Vector2.ONE * (target / art_w)

func _grant_attack(piece: Unit, spec: Dictionary) -> void:
	if piece.attack_comp != null:
		piece.attack_comp.damage = int(spec.get("damage", piece.attack_comp.damage))
		piece.attack_comp.attack_range = int(spec.get("range", piece.attack_comp.attack_range))
		return
	var a := Attack.new()
	a.name = "Attack"
	a.damage = int(spec.get("damage", 40))
	a.attack_range = int(spec.get("range", 1))
	piece.add_child(a)
	piece.attack_comp = a

# ── Spawn-location helpers ────────────────────────────────────────────────────

func resolve_center(near: Variant) -> Variant:
	if near is Array and (near as Array).size() == 2:
		var hex := Vector2i(int(near[0]), int(near[1]))
		return hex if s.grid.Grid.has(hex) else null
	if str(near) == "player_capital":
		var cap: City = player_capital()
		return cap.get_hex() if cap != null else null
	if str(near) == "enemy_capital":
		var cap: City = enemy_capital()
		return cap.get_hex() if cap != null else null
	if str(near) == "purchased_city":
		var anchor: City = purchase_city if purchase_city != null else player_capital()
		return anchor.get_hex() if anchor != null else null
	var c: City = find_city_by_name(str(near))
	return c.get_hex() if c != null else null

func _resolve_spawn_hex(near: Variant) -> Variant:
	if near is Array and (near as Array).size() == 2:
		var hex := Vector2i(int(near[0]), int(near[1]))
		if s.grid.Grid.has(hex) and get_piece(hex) == null:
			return hex
	var center: Variant = resolve_center(near)
	return _free_hex_near(center) if center != null else null

func _free_hex_near(center: Vector2i) -> Variant:
	for adj: Vector2i in HEX.axial_radius(center, 2):
		if not s.grid.Grid.has(adj): continue
		if get_piece(adj) != null: continue
		if s.rail_network.rail_hexes.has(adj): continue
		if adj in recent_death_hexes: continue
		if s.terrain.is_mountain(adj): continue
		return adj
	return null

# ── Maintenance, sieges & death ───────────────────────────────────────────────

func _on_city_changed_hands(city_node: Node2D, _by_team: int, _prev: int) -> void:
	var city := city_node as City
	for unit: Unit in units:
		if not is_instance_valid(unit) or unit.attack_comp == null:
			continue
		var ac: Attack = unit.attack_comp
		if (ac.target == city or ac.pending_attack == city) and not Sides.hostile(unit.team, city.team):
			ac.clear_target()
			unit.refresh_intent()

func scrub_grid() -> void:
	for hex: Vector2i in s.grid.Grid:
		var p: Variant = s.grid.Grid[hex]["Piece"]
		if p != null and not is_instance_valid(p):
			s.grid.Grid[hex]["Piece"] = null
			s.grid.enable_hex(hex)

func check_sieges() -> void:
	for city: City in cities.duplicate():
		if not is_instance_valid(city) or city.is_capital:
			continue
		if city.cut_off and city.get_resources() <= 0:
			city.surrender_weeks += 1
			if city.surrender_weeks == 1 and Sides.side_of(city.team) == 2:
				Events.notify("%s is starving under siege." % city.name)
			if city.surrender_weeks >= SURRENDER_WEEKS:
				var captor: int = 1 if Sides.side_of(city.team) == 2 else 2
				Events.report("%s surrendered after a %d-week siege." % [city.name, SURRENDER_WEEKS])
				city.capture(captor)
		else:
			city.surrender_weeks = 0

func get_piece(hex: Vector2i) -> Node2D:
	return s.grid.get_piece(hex)

func find_city_by_name(city_name: String) -> City:
	for c: City in cities:
		if is_instance_valid(c) and c.name == city_name:
			return c
	return null

func player_capital() -> City:
	for c: City in cities:
		if is_instance_valid(c) and c.is_capital and c.team == 1:
			return c
	return null

func enemy_capital() -> City:
	for c: City in cities:
		if is_instance_valid(c) and c.is_capital and c.team == 2:
			return c
	return null

func unit_counts_by_type(team: int = -1) -> Dictionary:
	var by_type: Dictionary = {}
	for u: Unit in units:
		if not is_instance_valid(u):
			continue
		if team != -1 and u.team != team:
			continue
		if u.unit_type != "":
			by_type[u.unit_type] = int(by_type.get(u.unit_type, 0)) + 1
	return by_type

func cull_dead() -> void:
	var to_die: Array[Unit] = []
	for unit: Unit in units:
		if is_instance_valid(unit) and not (unit is City) and unit.get_resources() <= 0:
			to_die.append(unit)
	for dead: Unit in to_die:
		if is_instance_valid(dead):
			kill(dead)

func kill(dead_piece: Unit) -> void:
	for unit: Unit in units:
		if is_instance_valid(unit) and unit.attack_comp != null and unit.attack_comp.target == dead_piece:
			unit.clear_attack_target()

	var dead_hex: Variant = dead_piece.get_hex()
	if dead_hex != null and s.grid.Grid.has(dead_hex):
		s.grid.set_piece(dead_hex, null)
		s.grid.enable_hex(dead_hex)
		if not (dead_hex in recent_death_hexes):
			recent_death_hexes.append(dead_hex)

	if dead_piece is City:
		cities.erase(dead_piece)
		if (dead_piece as City).is_capital:
			Events.game_over.emit(dead_piece.team == 1, "%s has fallen. The war is over." % dead_piece.name)
	else:
		units.erase(dead_piece)
		if dead_piece is Train:
			trains.erase(dead_piece)

	dead_piece.queue_free()
