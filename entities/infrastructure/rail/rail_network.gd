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
var route_trains: Dictionary = {}      # route_id -> Train node (null if none)
var next_route_id: int = 0
var planned_route: Array = []          # Hexes to be built upon player confirmation
var temp_rail_nodes: Dictionary = {}   # Maps hex to visual rail piece
var player_rail_stock: int  = 0
var player_train_stock: int = 0

var grid: Node
var terrain: Node2D

func setup(_grid: Node, _terrain: Node2D):
	grid = _grid
	terrain = _terrain

# ── Rail building ─────────────────────────────────────────────────────────────

func _remove_planned_rail(hex):
	# Rail must be removed from either end
	var is_back  = hex == planned_route.back()
	var is_front = hex == planned_route.front()
	if is_back or is_front:
		if is_back: planned_route.pop_back()
		else:       planned_route.pop_front()

		# Adjacent data structure to store rail nodes
		if temp_rail_nodes.has(hex):
			temp_rail_nodes[hex].queue_free()
			temp_rail_nodes.erase(hex)
		player_rail_stock += 1
		return true
	else:
		Events.notify("Rail can only be removed from either end of the route.")
	return false

func _eligable_hex(hex):
	# Returns true if a rail can be built here, false if not
	if rail_hexes.has(hex): return false
	if grid.get_piece(hex) is City: return false

	if player_rail_stock < 1:
		Events.notify("No rail in stock.")
		return false

	if terrain.is_mountain(hex) and not terrain.has_tunnel(hex):
		Events.notify("Cannot lay rail on a mountain without a tunnel.")
		return false

	if not _engineer_nearby(hex):
		Events.notify("Rail must be laid near your Engineers.")
		return false

	return true

func plan_rail(hex):
	# If a planned rail already exists in that hex, remove if front or end of railway
	if hex in planned_route:
		if _remove_planned_rail(hex): return

	if not(_eligable_hex(hex)): return 
		
	# Extending planned route	
	if planned_route.size() > 0:
		var to_back  = _can_link(planned_route.back(), hex)
		var to_front = _can_link(planned_route.front(), hex)
		if not to_back and not to_front:
			Events.notify("Rail cannot be placed here.")
			return
		if to_back:
			planned_route.append(hex)
		else:
			planned_route.insert(0, hex)
	# Creating a new route
	else:
		planned_route.append(hex)

	# Creating the rail node
	var rail_node = RAIL.instantiate()
	add_child(rail_node)
	rail_node.hex_pos  = hex
	rail_node.position = grid.get_hex_pos(hex)
	rail_node.modulate = Color(0.6, 0.6, 1.0)   # blue tint = planned

	temp_rail_nodes[hex] = rail_node
	player_rail_stock -= 1

func _can_link(a: Vector2i, b: Vector2i) -> bool:
	## Two rail hexes can connect if adjacent and not split by an unbridged river.
	if not (b in HEX.axial_neighbours(a)):
		return false
	return terrain.is_crossable(a, b)

func _engineer_nearby(hex: Vector2i) -> bool:
	## Rails are laid by Engineers: the hex (or a neighbour) must hold one.
	for h in [hex] + HEX.axial_neighbours(hex):
		if not grid.Grid.has(h): continue
		var p = grid.get_piece(h)
		if p and p.team == 1 and p is Engineers:
			return true
	return false

func _adjacent_existing_route() -> Dictionary:
	var endpoints: Array[Vector2i] = [planned_route.back()]
	if planned_route.size() > 1:
		endpoints.append(planned_route.front())

	for i in endpoints.size():
		var hex: Vector2i = endpoints[i]
		for route_id in rail_routes:
			var route: Array = rail_routes[route_id]
			if route.is_empty():
				continue
			if hex in HEX.axial_neighbours(route.front()) and terrain.is_crossable(hex, route.front()):
				return { "route_id": route_id, "at_front_route": true, "at_front_plan": i == 1 }
			if hex in HEX.axial_neighbours(route.back()) and terrain.is_crossable(hex, route.back()):
				return { "route_id": route_id, "at_front_route": false, "at_front_plan": i == 1 }

	return {}
	
func commit_rail_route():
	if planned_route.is_empty():
		return

	var route_id = -1

	# Extending existing route
	var adjacent_route = _adjacent_existing_route()
	if not(adjacent_route.is_empty()):
		var at_front_route: bool = adjacent_route["at_front_route"]
		var at_front_plan: bool = adjacent_route["at_front_plan"]
		route_id = adjacent_route["route_id"]
		var route: Array = rail_routes[route_id]
		
		var route_connection_point: Vector2i = route.front() if at_front_route else route.back()
		var plan_connection_point: Vector2i = planned_route.front() if at_front_plan else planned_route.back()

		if not _can_link(route_connection_point, plan_connection_point):
			Events.notify("Rail cannot be placed here.")
			return

		# Orient the planned route so it can connect
		var strip: Array = planned_route.duplicate()
		if at_front_route == at_front_plan:
			strip.reverse()

		if at_front_route:
			rail_routes[route_id] = strip + route
		else:
			rail_routes[route_id] = route + strip
		
		var train = route_trains.get(route_id)
		if train != null and is_instance_valid(train):
			# Update the train's route reference (and shift its index if prepended)
			var index_offset := planned_route.size() if adjacent_route["at_front_route"] else 0
			train.on_route_extended(rail_routes[route_id], index_offset)
		Events.notify("Rail line extended.")
		Events.rail_established.emit(route_id)	
			
	# Creating a new route
	else:
		if planned_route.size() < 2:
			Events.notify("A new rail route needs at least 2 hexes.")
			return
		if player_train_stock < 1:
			Events.notify("Need a train in stock to open a new line.")
			return

		route_id = next_route_id
		next_route_id += 1
		
		rail_routes[route_id] = planned_route.duplicate()
		route_trains[route_id] = null

		if _spawn_train_on_route(route_id):
			player_train_stock -= 1
			
		Events.notify("Rail line opened.")
		Events.rail_established.emit(route_id)

	# Planning cleanup
	for hex in planned_route:
		var rail_node = temp_rail_nodes[hex]
		rail_node.modulate = Color(1.0, 1.0, 1.0)
		rail_hexes[hex] = { "route_id": route_id, "broken": false, "node": rail_node }

	planned_route.clear()
	temp_rail_nodes.clear()

func cancel_rail_build():
	player_rail_stock += planned_route.size()
	for hex in planned_route:
		if temp_rail_nodes.has(hex):
			temp_rail_nodes[hex].queue_free()
	planned_route.clear()
	temp_rail_nodes.clear()

# ── Rail damage & repair ──────────────────────────────────────────────────────

func break_rail_at(hex: Vector2i):
	if not rail_hexes.has(hex): return
	var entry = rail_hexes[hex]
	if entry["broken"]: return
	entry["broken"] = true
	var node = entry.get("node")
	if node and is_instance_valid(node):
		node.break_rail()
	Events.rail_broken.emit(hex)
	Events.notify("Rail broken at %s." % str(hex))

func repair_rail_at(hex: Vector2i, logistics_unit: Node) -> bool:
	"""Repairs a broken rail hex. Costs REPAIR_COST from the logistics unit."""
	if not rail_hexes.has(hex):
		return false
	var entry = rail_hexes[hex]
	if not entry["broken"]:
		return false
	if logistics_unit.get_resources() < REPAIR_COST:
		Events.notify("Not enough supplies to repair rail (need %d)." % REPAIR_COST)
		return false

	logistics_unit.deplete(REPAIR_COST)
	entry["broken"] = false
	var node = entry.get("node")
	if node and is_instance_valid(node):
		node.repair_rail()
	Events.rail_repaired.emit(hex)
	Events.notify("Rail repaired.")
	return true

# ── Train deployment ──────────────────────────────────────────────────────────

func get_route_id_for_hex(hex: Vector2i) -> int:
	if not rail_hexes.has(hex): return -1
	return rail_hexes[hex]["route_id"]

func has_train_on_route(route_id: int) -> bool:
	if not route_trains.has(route_id): return false
	var t = route_trains[route_id]
	return t != null and is_instance_valid(t)

func can_deploy_train(hex: Vector2i) -> bool:
	var id = get_route_id_for_hex(hex)
	if id == -1: return false
	return not has_train_on_route(id)

func deploy_train_from_stock(hex: Vector2i) -> bool:
	"""Places a train on the route containing hex, starting from route[0].
	Consumes one from player_train_stock."""
	if player_train_stock < 1:
		Events.notify("No trains in stock.")
		return false
	var id = get_route_id_for_hex(hex)
	if id == -1: return false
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
	for h in rail_routes[route_id]:
		if grid.get_piece(h) == null:
			start_hex = h
			break
	if start_hex == null:
		Events.notify("No free hex on the line to deploy a train.")
		return false

	var train = TRAIN.instantiate()
	add_child(train, true)
	train.name = "Locomotive %d" % (route_id + 1)
	train.setup_route(rail_routes[route_id], route_id, grid, self, start_hex)
	route_trains[route_id] = train
	# When the train is freed (e.g. destroyed), clear its slot so the route can be reused.
	train.tree_exiting.connect(func(): _on_train_removed(route_id))
	train_created.emit(train)
	return true

func _on_train_removed(route_id: int):
	if route_trains.has(route_id):
		route_trains[route_id] = null
