extends Node2D
class_name InputController

## Handles mouse and keyboard input on the hex board: selecting units, issuing
## move/attack/blind-fire orders, rail keys, engineer actions, and path preview.
##
## Keys:
##   1       = Toggle Fire Mode (target any hex in range for next turn)
##   M / F   = Clear movement / clear attack target
##   R / T   = Plan rail on hovered hex / commit or extend planned line
##   Esc     = Cancel Fire Mode -> cancel rail plan -> deselect
##   F3      = Toggle debug overlay

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")

var HEX = HEXGRID.new()
var s: GameServices
var path_preview_line: Line2D

var selected_unit: Unit = null
var attack_mode: bool = false
var _hover_hex: Vector2i = Vector2i.ZERO
var _has_hover_hex: bool = false

func setup(services: GameServices, p_preview_line: Line2D) -> void:
	s = services
	path_preview_line = p_preview_line
	path_preview_line.width = _board_metric() * 0.04

func set_attack_mode(active: bool) -> void:
	if active and (selected_unit == null or not is_instance_valid(selected_unit) or not selected_unit.is_combatant()):
		active = false
	attack_mode = active
	if s != null and s.ui != null:
		s.ui.set_fire_mode_ui(attack_mode)
	if selected_unit != null and is_instance_valid(selected_unit) and _has_hover_hex:
		_update_path_preview(selected_unit, _hover_hex)
	elif not attack_mode:
		path_preview_line.clear_points()

func _board_metric() -> float:
	for hex: Vector2i in s.grid.Grid:
		for nb: Vector2i in HEX.axial_neighbours(hex):
			if s.grid.Grid.has(nb):
				return s.grid.get_hex_pos(hex).distance_to(s.grid.get_hex_pos(nb))
	return 500.0

# ── Input routing ─────────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouse and s.ui.is_mouse_over_ui():
		return

	if event.is_action_pressed("select"):
		_on_select(_hex_under_mouse())
	elif event.is_action_pressed("deselect"):
		if attack_mode:
			set_attack_mode(false)
		else:
			deselect()
	elif event is InputEventMouseMotion:
		_on_mouse_moved(_hex_under_mouse())
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			_on_key(ke.keycode, _hex_under_mouse())

func _hex_under_mouse() -> Vector2i:
	var oddr: Vector2i = s.grid.base_layer.local_to_map(s.grid.get_global_mouse_position())
	return HEX.oddr_to_axial(oddr)

func _on_select(hex: Vector2i) -> void:
	if not s.grid.Grid.has(hex):
		return
	s.grid.select_hex(HEX.axial_to_oddr(hex))
	var clicked := s.board.get_piece(hex) as Unit

	if selected_unit != null and not is_instance_valid(selected_unit):
		selected_unit = null

	if selected_unit == null:
		if clicked == null:
			if s.rail_network.can_deploy_train(hex) and s.rail_network.player_train_stock > 0:
				s.rail_network.deploy_train_from_stock(hex)
		elif clicked.visible:
			_select_piece(clicked)
		return

	if clicked == selected_unit:
		_on_click_self(selected_unit)
	elif not attack_mode and clicked != null and clicked.team == selected_unit.team and clicked.visible:
		_select_piece(clicked)
	else:
		_play_selected(hex)
		if selected_unit != null and is_instance_valid(selected_unit):
			s.ui.show_stats(selected_unit)
			_update_path_preview(selected_unit, hex)

func _on_click_self(unit: Unit) -> void:
	if attack_mode:
		set_attack_mode(false)
		return
	var had_orders: bool = unit.movement_comp.goal != null \
		or not unit.movement_comp.path.is_empty() \
		or (unit.attack_comp != null and unit.attack_comp.has_blind_order())
	if had_orders:
		unit.clear_movement()
		unit.clear_attack_target()
		Events.notify("Orders cancelled.")
		s.ui.show_stats(unit)
		path_preview_line.clear_points()
	else:
		deselect()

func _on_mouse_moved(hex: Vector2i) -> void:
	_hover_hex = hex
	_has_hover_hex = s.grid.Grid.has(hex)
	if selected_unit != null and is_instance_valid(selected_unit):
		_update_path_preview(selected_unit, hex)
	else:
		path_preview_line.clear_points()

func _on_key(keycode: int, hex: Vector2i) -> void:
	match keycode:
		KEY_1:
			set_attack_mode(not attack_mode)
		KEY_M:
			if selected_unit != null and is_instance_valid(selected_unit):
				selected_unit.clear_movement()
				s.ui.show_stats(selected_unit)
				_update_path_preview(selected_unit, hex)
		KEY_F:
			if selected_unit != null and is_instance_valid(selected_unit) and selected_unit.is_combatant():
				selected_unit.clear_attack_target()
				s.ui.show_stats(selected_unit)
		KEY_R:
			if s.grid.Grid.has(hex):
				s.rail_network.plan_rail(hex)
		KEY_T:
			s.rail_network.commit_rail_route()
		KEY_F3:
			s.ui.toggle_debug()
		KEY_ESCAPE:
			if attack_mode:
				set_attack_mode(false)
			elif not s.rail_network.rail_planning_path.is_empty():
				s.rail_network.cancel_rail_plan()
			else:
				deselect()

# ── Selection ─────────────────────────────────────────────────────────────────

func _select_piece(piece: Unit) -> void:
	set_attack_mode(false)
	if piece is City:
		if piece.team == 1:
			selected_unit = null
			path_preview_line.clear_points()
			s.ui.show_stats(piece)
	elif piece.team == 1:
		selected_unit = piece
		s.ui.show_stats(piece)

func deselect() -> void:
	set_attack_mode(false)
	path_preview_line.clear_points()
	selected_unit = null
	s.grid.deselect()
	s.ui.hide_panels()

# ── Orders ────────────────────────────────────────────────────────────────────

func _play_selected(hex: Vector2i) -> void:
	var active_unit: Unit = selected_unit
	if active_unit == null or not is_instance_valid(active_unit):
		return
	var active_hex: Vector2i = active_unit.get_hex()
	var clicked := s.board.get_piece(hex) as Unit
	var dist: int = int(HEX.axial_distance(active_hex, hex))

	# 1. Fire Mode (Battleship blind fire — resolves next turn on End Turn)
	if attack_mode:
		if not active_unit.is_combatant() or dist < 1 or dist > active_unit.get_attack_range():
			Events.notify("Target hex out of range.")
			return
		if dist > 1 and s.terrain.blocks_line_of_fire(active_hex, hex):
			Events.notify("Line of fire blocked by a mountain.")
			return
		active_unit.set_attack_hex(hex)
		set_attack_mode(false)
		Events.notify("%s targeting %s for next turn." % [active_unit.name, str(hex)])
		return

	# 2. Trains drive along their rail route
	if active_unit is Train:
		if s.rail_network.rail_hexes.has(hex):
			active_unit.move_to(hex)
		return

	# 3. Engineers: build tunnel / repair broken rail on adjacent hex
	if active_unit is Logistics and dist == 1:
		if _try_logistics_action(active_unit, hex):
			return

	# 4. Treat fogged enemies as empty ground so clicks never leak fog of war
	var visible_piece: Unit = clicked if (clicked != null and (clicked.visible or clicked.team == active_unit.team)) else null
	if visible_piece == null:
		_handle_movement_command(active_unit, hex)
		return

	# 5. Visible hostile target or adjacent friendly supply transfer
	if Sides.hostile(active_unit.team, visible_piece.team):
		if active_unit.is_combatant() and dist <= active_unit.get_attack_range():
			if dist > 1 and s.terrain.blocks_line_of_fire(active_hex, hex):
				Events.notify("Line of fire blocked by a mountain.")
			else:
				active_unit.set_attack_target(visible_piece)
	elif dist == 1:
		_handle_supply_transfer(active_unit, visible_piece)

	s.board.cull_dead()

func _try_logistics_action(unit: Unit, hex: Vector2i) -> bool:
	if s.terrain.is_mountain(hex) and not s.terrain.has_tunnel(hex):
		if s.terrain.tunnel_stock > 0:
			s.terrain.build_tunnel(hex)
			s.terrain.tunnel_stock -= 1
			Events.notify("Tunnel built.")
			return true
		Events.notify("No tunnels in stock.")
		return false

	if s.board.get_piece(hex) == null and s.rail_network.rail_hexes.has(hex) and bool(s.rail_network.rail_hexes[hex]["broken"]):
		return s.rail_network.repair_rail_at(hex, unit)

	return false

func _handle_supply_transfer(active_unit: Unit, other: Unit) -> void:
	var active_is_supplier: bool = not active_unit.is_combatant()
	var other_is_supplier: bool = not other.is_combatant()
	if active_is_supplier and not other_is_supplier:
		other.receive_from(active_unit)
	else:
		active_unit.receive_from(other)

func _handle_movement_command(unit: Unit, target_hex: Vector2i) -> void:
	var mc: Movement = unit.movement_comp
	var extending: bool = mc.goal != null or not mc.path.is_empty()
	var passable: Array = _passable_for_pathing()

	if not extending:
		var probe: Array[Vector2i] = _routed_path(unit.get_hex(), target_hex, passable)
		if probe.size() < 2 and unit.get_hex() != target_hex:
			Events.notify("No route to that hex.")
			return
		unit.clear_movement()
		unit.set_destination(target_hex)
		return

	var start_hex: Vector2i = unit.get_hex()
	var route_start: Vector2i = mc.goal if mc.goal != null else mc.path.back()
	var next_leg: Array[Vector2i] = _routed_path(route_start, target_hex, passable)
	if next_leg.size() < 2 and route_start != target_hex:
		Events.notify("No route to that hex.")
		return

	if mc.goal != null:
		var first_leg: Array[Vector2i] = _routed_path(start_hex, mc.goal, passable)
		for i: int in range(1, first_leg.size()):
			mc.path.append(first_leg[i])
		mc.goal = null

	for i: int in range(1, next_leg.size()):
		mc.path.append(next_leg[i])
	unit.refresh_intent()

func _routed_path(from_hex: Vector2i, to_hex: Vector2i, passable: Array) -> Array[Vector2i]:
	s.grid.sync_pathing(passable)
	var p: Array[Vector2i] = s.grid.get_map_path(from_hex, to_hex)
	s.grid.sync_pathing()
	return p

func _passable_for_pathing() -> Array:
	var passable: Array = []
	for h: Vector2i in s.grid.Grid:
		var p: Node2D = s.board.get_piece(h)
		if p != null:
			passable.append(h)
	return passable

# ── Path & fire preview line ──────────────────────────────────────────────────

func _update_path_preview(piece: Unit, target_hex: Vector2i) -> void:
	if not s.grid.Grid.has(target_hex) or not is_instance_valid(piece) or piece.get_hex() == null:
		path_preview_line.clear_points()
		return

	if attack_mode and piece.is_combatant():
		var from_hex: Vector2i = piece.get_hex()
		var dist: int = int(HEX.axial_distance(from_hex, target_hex))
		var valid: bool = dist >= 1 and dist <= piece.get_attack_range() \
			and not (dist > 1 and s.terrain.blocks_line_of_fire(from_hex, target_hex))
		path_preview_line.default_color = Color(0.95, 0.18, 0.1, 0.95) if valid else Color(0.55, 0.25, 0.25, 0.45)
		path_preview_line.points = PackedVector2Array([s.grid.get_hex_pos(from_hex), s.grid.get_hex_pos(target_hex)])
		return

	var passable: Array = _passable_for_pathing()
	var mc: Movement = piece.movement_comp

	if not mc.path.is_empty():
		path_preview_line.default_color = Color(1.0, 0.8, 0.2)
		var points := PackedVector2Array([s.grid.get_hex_pos(piece.get_hex())])
		var prev: Vector2i = piece.get_hex()
		for p: Vector2i in mc.path:
			points.append(s.grid.get_hex_pos(p))
			prev = p
		points.append_array(_preview_leg(prev, target_hex, passable))
		path_preview_line.points = points
	elif mc.goal != null:
		path_preview_line.default_color = Color(1.0, 0.8, 0.2)
		var points := PackedVector2Array()
		s.grid.sync_pathing(passable)
		points.append_array(s.grid.get_hex_path(piece.get_hex(), mc.goal))
		s.grid.sync_pathing()
		points.append_array(_preview_leg(mc.goal, target_hex, passable))
		path_preview_line.points = points
	else:
		path_preview_line.default_color = Color(0.5, 1.0, 0.2)
		s.grid.sync_pathing(passable)
		path_preview_line.points = s.grid.get_hex_path(piece.get_hex(), target_hex)
		s.grid.sync_pathing()

func _preview_leg(from_hex: Vector2i, to_hex: Vector2i, passable: Array) -> PackedVector2Array:
	s.grid.sync_pathing(passable)
	var leg: PackedVector2Array = s.grid.get_hex_path(from_hex, to_hex)
	s.grid.sync_pathing()
	return leg.slice(1) if leg.size() > 1 else PackedVector2Array()
