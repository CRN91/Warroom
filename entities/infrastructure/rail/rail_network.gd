extends Node
class_name RailNetwork

signal train_created(train: Node2D)

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")
var HEX = HEXGRID.new()
const TRAIN = preload("res://entities/units/train/train.tscn")
const RAIL  = preload("res://entities/infrastructure/rail/rail.tscn")

const REPAIR_COST: int = 50

var rail_hexes: Dictionary = {}        # hex -> { route_id, broken, node }
var rail_routes: Dictionary = {}       # route_id -> Array[Vector2i]
var rail_route_trains: Dictionary = {}      # route_id -> Train node (null if none)
var next_rail_route_id: int = 0
var rail_planning_path: Array = []          # Hexes to be built upon player confirmation
var temp_rail_nodes: Dictionary = {}   # Maps hex to visual rail piece
var player_rail_stock: int  = 0
var player_train_stock: int = 0

var grid: Node
var terrain: Node2D

func setup(_grid: Node, _terrain: Node2D):
	grid = _grid
	terrain = _terrain

# ── Rail Planning ─────────────────────────────────────────────────────────────

func plan_rail(hex: Vector2i) -> void:
	# If a planned rail already exists in that hex, remove if front or end of railway
	if hex in rail_planning_path:
		if _remove_planned_track(hex): return

	if not(_is_eligable_hex(hex)): return 
		
	# Extending planned route	
	if rail_planning_path.size() > 0:
		var to_back  = _can_connect(rail_planning_path.back(), hex)
		var to_front = _can_connect(rail_planning_path.front(), hex)
		if not to_back and not to_front:
			Events.notify("Rail cannot be placed here.")
			return
		if to_back:
			rail_planning_path.append(hex)
		else:
			rail_planning_path.insert(0, hex)
	# Creating a new route
	else:
		rail_planning_path.append(hex)

	# Creating the rail node
	var rail_node = RAIL.instantiate()
	add_child(rail_node)
	rail_node.hex_pos  = hex
	rail_node.position = grid.get_hex_pos(hex)
	rail_node.modulate = Color(0.6, 0.6, 1.0)   # blue tint = planned

	temp_rail_nodes[hex] = rail_node
	player_rail_stock -= 1

func cancel_rail_plan() -> void:
	player_rail_stock += rail_planning_path.size()
	for hex in rail_planning_path:
		if temp_rail_nodes.has(hex):
			temp_rail_nodes[hex].queue_free()
	rail_planning_path.clear()
	temp_rail_nodes.clear()

func _remove_planned_track(hex: Vector2i) -> bool:
	# Rail must be removed from either end
	var is_back  = hex == rail_planning_path.back()
	var is_front = hex == rail_planning_path.front()
	if is_back or is_front:
		if is_back: rail_planning_path.pop_back()
		else:       rail_planning_path.pop_front()

		# Adjacent data structure to store rail nodes
		if temp_rail_nodes.has(hex):
			temp_rail_nodes[hex].queue_free()
			temp_rail_nodes.erase(hex)
		player_rail_stock += 1
		return true
	else:
		Events.notify("Rail can only be removed from either end of the route.")
	return false

func _is_eligable_hex(hex: Vector2i) -> bool:
	# Returns true if a rail can be built here, false if not
	if rail_hexes.has(hex) or grid.get_piece(hex) is City:
		return false
	if player_rail_stock < 1:
		Events.notify("No rail in stock.")
		return false
	if terrain.is_mountain(hex) and not terrain.has_tunnel(hex):
		Events.notify("Cannot lay rail on a mountain without a tunnel.")
		return false
	if not _logistics_nearby(hex):
		Events.notify("Rail must be laid near your Engineers.")
		return false
	return true

func _can_connect(track_a: Vector2i, track_b: Vector2i) -> bool:
	"""Checks hexes are unobstructed neighbours."""
	if not (track_b in HEX.axial_neighbours(track_a)):
		return false
	return terrain.is_crossable(track_a, track_b)

func _logistics_nearby(hex: Vector2i) -> bool:
	## Checks there is a logistics unit on or surrounding hex
	for h in [hex] + HEX.axial_neighbours(hex):
		if not grid.Grid.has(h): continue
		var p = grid.get_piece(h)
		if p and p.team == 1 and p is Logistics:
			return true
	return false

# ── Rail building ────────────────────────────────────────────────────────

func commit_rail_route() -> void:
	## Builds the planned railway.
	if rail_planning_path.is_empty():
		return

	# Extending existing route
	var adjacent_rail_route := _adjacent_existing_rail_route()
	var is_extension := not(adjacent_rail_route.is_empty())
	var rail_route_id: int = _extend_existing_route(adjacent_rail_route) if is_extension else _create_new_rail_route()

	if rail_route_id == -1:
		return

	# Planning cleanup
	for hex in rail_planning_path:
		var rail_node = temp_rail_nodes[hex]
		rail_node.modulate = Color(1.0, 1.0, 1.0)
		rail_hexes[hex] = { "route_id": rail_route_id, "broken": false, "node": rail_node }

	rail_planning_path.clear()
	temp_rail_nodes.clear()

	# Train spawning
	if is_extension:
		var train = rail_route_trains.get(rail_route_id)
		if train != null and is_instance_valid(train):
			train.on_rail_route_extended(rail_routes[rail_route_id])
		Events.notify("Rail line extended.")
	else:
		if _spawn_train_on_route(rail_route_id):
			player_train_stock -= 1
		Events.notify("Rail line opened.")

	Events.railway_established.emit(rail_route_id)

func _extend_existing_route(adjacent: Dictionary) -> int:
	var route_id: int = adjacent["route_id"]
	var at_front_route: bool = adjacent["at_front_route"]
	var at_front_plan: bool = adjacent["at_front_plan"]
	var existing_route: Array = rail_routes[route_id]

	# Orient the planned route so it can connect
	var strip: Array = rail_planning_path.duplicate()
	if at_front_route == at_front_plan:
		strip.reverse()

	if at_front_route:
		rail_routes[route_id] = strip + existing_route
	else:
		rail_routes[route_id] = existing_route + strip

	return route_id

func _create_new_rail_route() -> int:
	if rail_planning_path.size() < 2:
		Events.notify("A new rail route needs at least 2 hexes.")
		return -1
	if player_train_stock < 1:
		Events.notify("Need a train in stock to open a new line.")
		return -1

	var rail_route_id := next_rail_route_id
	next_rail_route_id += 1
	
	rail_routes[rail_route_id] = rail_planning_path.duplicate()
	rail_route_trains[rail_route_id] = null
	
	return rail_route_id

func _adjacent_existing_rail_route() -> Dictionary:
	var endpoints: Array[Vector2i] = [rail_planning_path.back()]
	if rail_planning_path.size() > 1:
		endpoints.append(rail_planning_path.front())

	for i in endpoints.size():
		var hex: Vector2i = endpoints[i]
		for route_id in rail_routes:
			var rail_route: Array = rail_routes[route_id]
			if _can_connect(hex, rail_route.front()):
				return { "route_id": route_id, "at_front_route": true, "at_front_plan": i == 1 }
			if _can_connect(hex, rail_route.back()):
				return { "route_id": route_id, "at_front_route": false, "at_front_plan": i == 1 }

	return {}

# ── Rail damage & repair ──────────────────────────────────────────────────────

func break_rail_at(hex: Vector2i) -> void:
	# Breaks a single track, preventing the train from passing through it.
	if _set_rail_broken(hex, true):
		Events.railtrack_broken.emit(hex)
		Events.notify("Rail broken at %s." % str(hex))

func repair_rail_at(hex: Vector2i, logistics_unit: Node) -> bool:
	# Repairs a broken rail hex. Costs REPAIR_COST from the logistics unit.
	var track = rail_hexes.get(hex)
	if track == null or not track["broken"]:
		return false
	if logistics_unit.get_resources() < REPAIR_COST:
		Events.notify("Not enough supplies to repair rail (need %d)." % REPAIR_COST)
		return false

	logistics_unit.deplete(REPAIR_COST)
	_set_rail_broken(hex, false)
	Events.railtrack_repaired.emit(hex)
	Events.notify("Rail repaired.")
	return true

func _set_rail_broken(hex: Vector2i, broken: bool) -> bool:
	var track = rail_hexes.get(hex)
	if track == null or track["broken"] == broken:
		return false

	track["broken"] = broken
	var node = track.get("node")
	if is_instance_valid(node):
		if broken:
			node.break_rail()
		else:
			node.repair_rail()
	return true

# ── Train deployment ──────────────────────────────────────────────────────────
	
func get_hex_route_id(hex: Vector2i) -> int:
	return rail_hexes.get(hex, {}).get("route_id", -1)

func has_train_on_route(route_id: int) -> bool:
	return is_instance_valid(rail_route_trains.get(route_id))

func can_deploy_train(hex: Vector2i) -> bool:
	var id = get_hex_route_id(hex)
	if id == -1: 
		return false
	return not has_train_on_route(id)

func deploy_train_from_stock(hex: Vector2i) -> bool:
	# Places a train at the start of the route going through hex
	if player_train_stock < 1:
		Events.notify("No trains in stock.")
		return false
		
	var id = get_hex_route_id(hex)
	if id == -1: 
		return false
		
	if has_train_on_route(id):
		Events.notify("That line already has a train.")
		return false

	if not _spawn_train_on_route(id):
		return false
	player_train_stock -= 1
	
	return true

func _spawn_train_on_route(route_id: int) -> bool:
	# Deploy at the first unoccupied hex of the route (normally terminus A).
	var start_hex = null
	for hex in rail_routes[route_id]:
		if grid.get_piece(hex) == null:
			start_hex = hex
			break
	if start_hex == null:
		Events.notify("No free hex on the line to deploy a train.")
		return false

	var train = TRAIN.instantiate()
	add_child(train)
	train.name = "Locomotive %d" % (route_id + 1)
	train.setup_rail_route(rail_routes[route_id], route_id, grid, self, start_hex)
	rail_route_trains[route_id] = train
	# When the train is destroyed, clear its slot so the route can be reused.
	train.tree_exiting.connect(func(): rail_route_trains[route_id] = null)
	train_created.emit(train)
	
	return true
