extends Unit
class_name Train

## Runs automatically along a committed rail rail_route, loading supplies at capitals
## and delivering them to towns. Can also be manually driven up to `speed` hexes.

var rail_network: RailNetwork
var rail_route: Array = []
var rail_route_id: int = -1
var direction: int = 1
var speed: int = 2
var manual_override: bool = false
var _halt_notified: bool = false

func setup_rail_route(new_rail_route: Array, id: int, p_grid: HexGrid, p_rail_network: RailNetwork, start_hex: Variant = null) -> void:
	setup(p_grid)
	rail_route = new_rail_route
	rail_route_id = id
	direction = 1
	manual_override = false
	rail_network = p_rail_network

	var start: Vector2i = start_hex if start_hex != null else rail_route[0]
	grid.set_piece(start, self)
	grid.disable_hex(start)
	movement_comp.force_hex(start, grid)
	update_ui()

	if has_node("Sprite2D"):
		($Sprite2D as Sprite2D).flip_h = false

func move_to(new_hex: Vector2i) -> void:
	if frozen:
		return

	var old_hex: Variant = get_hex()
	if old_hex == null:
		freeze()
		grid.disable_hex(new_hex)
		movement_comp.force_hex(new_hex, grid)
		return

	var old_idx: int = rail_route.find(old_hex)
	var new_idx: int = rail_route.find(new_hex)
	if new_idx == -1 or old_idx == -1 or new_idx == old_idx:
		return

	var distance: int = abs(new_idx - old_idx)
	if distance > speed:
		return

	var step_dir: int = 1 if new_idx > old_idx else -1
	for i: int in range(1, distance + 1):
		var check_hex: Vector2i = rail_route[old_idx + i * step_dir]
		if grid.get_piece(check_hex) != null:
			return

	freeze()
	direction = step_dir
	manual_override = true
	_face_direction()

	grid.enable_hex(old_hex)
	grid.disable_hex(new_hex)
	movement_comp.force_hex(new_hex, grid)
	_exchange_supplies()

func process_movement() -> void:
	if rail_route.is_empty():
		return

	if not _rail_route_intact():
		if not _halt_notified:
			Events.notify("%s halted — line broken at %s." % [name, str(_first_broken())])
			_halt_notified = true
		return
	_halt_notified = false

	var current_idx: int = rail_route.find(get_hex())
	if current_idx == -1:
		return

	var at_terminus: bool = (direction == -1 and current_idx == 0) \
		or (direction == 1 and current_idx == rail_route.size() - 1)

	if at_terminus:
		_exchange_supplies()
		if not manual_override:
			var stop_city: City = _adjacent_city()
			var ready_to_leave: bool = true
			if stop_city != null:
				if stop_city.is_capital:
					ready_to_leave = get_resources() >= get_max_resources()
				else:
					ready_to_leave = get_resources() <= 1 \
						or stop_city.get_resources() >= stop_city.get_max_resources()
			if ready_to_leave:
				direction = -direction
				_face_direction()
			else:
				return
		manual_override = false

	for _step: int in range(speed):
		current_idx = rail_route.find(get_hex())
		var next_idx: int = current_idx + direction
		if next_idx < 0 or next_idx >= rail_route.size():
			direction = -direction
			_face_direction()
			break

		var next_hex: Vector2i = rail_route[next_idx]
		if grid.get_piece(next_hex) != null:
			break

		var cur_hex: Vector2i = get_hex()
		grid.set_piece(cur_hex, null)
		grid.enable_hex(cur_hex)
		grid.set_piece(next_hex, self)
		grid.disable_hex(next_hex)
		movement_comp.force_hex(next_hex, grid)
		_exchange_supplies()

func on_rail_route_extended(new_rail_route: Array) -> void:
	rail_route = new_rail_route

func _face_direction() -> void:
	if has_node("Sprite2D"):
		($Sprite2D as Sprite2D).flip_h = (direction == -1)

func _adjacent_city() -> City:
	var current_hex: Variant = get_hex()
	if current_hex == null:
		return null
	for h: Vector2i in [current_hex] + HEX.axial_neighbours(current_hex):
		if not grid.Grid.has(h):
			continue
		var p: Node2D = grid.get_piece(h)
		if p is City and (p as City).team == team:
			return p as City
	return null

func _exchange_supplies() -> void:
	var current_hex: Variant = get_hex()
	if current_hex == null:
		return
	for h: Vector2i in [current_hex] + HEX.axial_neighbours(current_hex):
		if not grid.Grid.has(h):
			continue
		var city := grid.get_piece(h) as City
		if city == null or city.team != team:
			continue
		if city.is_capital:
			receive_from(city)
		else:
			var drop_off: int = mini(get_resources() - 1, city.get_max_resources() - city.get_resources())
			if drop_off > 0:
				city.replenish(drop_off)
				deplete(drop_off)

func _rail_route_intact() -> bool:
	for hex: Vector2i in rail_route:
		if not rail_network.rail_hexes.has(hex):
			return false
		if bool(rail_network.rail_hexes[hex].get("broken", false)):
			return false
	return true

func _first_broken() -> Vector2i:
	for hex: Vector2i in rail_route:
		if not rail_network.rail_hexes.has(hex) or bool(rail_network.rail_hexes[hex].get("broken", false)):
			return hex
	return Vector2i(-99, -99)
