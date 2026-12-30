extends Node2D

# Hexagonal tiled board
# HexUtils is an Autoload

@onready var grid = %Grid
@onready var board: Board = $Board

# MOVE LATER
var world_flags := {}

# UI
@onready var weekcounter = $CanvasLayer/WeekCount
@onready var nextweekbutton = $CanvasLayer/NextWeek
@onready var panel      = $CanvasLayer/Panel
@onready var lbl_name   = $CanvasLayer/Panel/VBoxContainer/Name
@onready var lbl_res     = $CanvasLayer/Panel/VBoxContainer/Resources
@onready var lbl_act = $CanvasLayer/Panel/VBoxContainer/Action
@onready var path_line = $PathLine
@onready var intent_arrows: IntentArrows = $IntentArrows
@onready var territory_map: TerritoryMap = $Grid/TerritoryMap
@onready var fog_of_war: FogOfWar = get_node_or_null("Grid/FogOfWar")
@onready var card_manager: CardManager = $CardManager
@onready var card_ui: CardUI = $CanvasLayer/CardUI
@onready var game_over_screen: GameOverScreen = $CanvasLayer/GameOverScreen

# Preview line colours
const ATTACK_COLOUR := Color(0.9, 0.1, 0.1, 0.9)
const OOR_COLOUR := Color(0.55, 0.25, 0.25, 0.45) # Out of range
const MANUAL_COLOUR := Color(0.9, 0.58, 0.16)
const AUTO_COLOUR := Color(0.27, 0.93, 0.0)

# Game logic
var week: int = 0
var hex_to_move
var attack_mode: bool = false
var preview_hex = null # Hex the path preview was last drawn to
@onready var enemy_ai: EnemyAI = $EnemyAI

func _ready():
	panel.hide()
	
	board.setup(grid, fog_of_war)
	board.generate_capitals()
	board.capital_captured.connect(_on_capital_captured)
	
	# Terrain & territory generation
	var capital_hexes: Array = [board.player_capital.get_hex(), board.enemy_capital.get_hex()]
	var city_hexes: Array = []
	for city in board.cities:
		city_hexes.append(city.get_hex())
	var occupied: Array = []
	for unit in board.units:
		if unit.get_hex() != null:
			occupied.append(unit.get_hex())
	grid.generate_river()
	territory_map.setup(board, grid)
	grid.place_bridges(city_hexes, territory_map.owners, 2)
	grid.generate_mountains(capital_hexes, city_hexes, occupied)
	if fog_of_war:
		fog_of_war.setup(board, grid)
	intent_arrows.setup(board, grid)
	
	nextweekbutton.pressed.connect(self._next_week_button)
	card_ui.hide()
	card_manager.setup(world_flags, board)
	card_ui.choice_made.connect(_on_choice_made)
	
	enemy_ai.setup(board.units, grid)

	_draw_card()

func _draw_card() -> void:
	var card = card_manager.next(week)
	if not card.is_empty():
		card_ui.display_card(card)
		var outcome_text := card_manager.resolve(card)
		if outcome_text != "":
			card_ui.append_text(outcome_text)
		if card.get("type", "") == "decision" and nextweekbutton.pressed.is_connected(_next_week_button):
			nextweekbutton.pressed.disconnect(_next_week_button)
	else:
		card_ui.hide()
	# After the card, because its actions can add or remove units
	if fog_of_war:
		fog_of_war.update_fog()
	intent_arrows.refresh()

func _on_choice_made(choice: Dictionary) -> void:
	var outcome_text := card_manager.resolve(choice)
	if outcome_text != "":
		card_ui.show_outcome(outcome_text)
	if fog_of_war:
		fog_of_war.update_fog()
	intent_arrows.refresh()
	if not nextweekbutton.pressed.is_connected(_next_week_button):
		nextweekbutton.pressed.connect(_next_week_button)

func _on_capital_captured(city: City) -> void:
	var player_lost := city.is_allied
	var headline := "Your capital has fallen." if player_lost else "The enemy capital has been captured!"
	var cities_held := 0
	for board_city in board.cities:
		if is_instance_valid(board_city) and board_city.is_allied and not board_city.is_neutral:
			cities_held += 1
	var territory_percent := territory_map.get_territory_percent(TerritoryMap.PLAYER)
	game_over_screen.open(player_lost, week, headline, cities_held, territory_percent)
	get_tree().paused = true

func _select_piece(piece: Node2D, hex: Vector2i):
	attack_mode = false
	grid.select_cell(HexUtils.utils.axial_to_oddr(hex))
	_show_stats(piece)
	# Only allow issuing orders to movable player units (enemies & cities are inspect-only)
	if piece.is_allied and piece.can_move():
		hex_to_move = hex
		_update_path_preview(hex)
	else:
		hex_to_move = null
		path_line.clear_points()
 
func _deselect_piece():
	attack_mode = false
	path_line.clear_points()
	hex_to_move = null
	grid.deselect()
	panel.hide()

# Queues an auto destination, or extends a manual path (Shift+click)
func _handle_movement_command(piece, target_hex: Vector2i) -> void:
	piece.clear_attack_target()
	var mv_cmp = piece.movement_comp
	var extending: bool = Input.is_key_pressed(KEY_SHIFT) and (mv_cmp.destination != null or mv_cmp.path.size() > 0)

	# Auto pathing
	if not extending:
		var probe = grid.get_map_path(piece.get_hex(), target_hex)
		if probe.size() < 2 and piece.get_hex() != target_hex:
			return
		mv_cmp.set_destination(target_hex)
		intent_arrows.refresh()
		return

	# Manual pathing: Shift+click extends the manual path
	var manual_start: Vector2i = mv_cmp.destination if mv_cmp.destination != null else mv_cmp.path.back()
	var next_leg = grid.get_map_path(manual_start, target_hex)
	if next_leg.size() < 2 and manual_start != target_hex:
		return

	# Convert existing auto destination into the start of the manual path
	if mv_cmp.destination != null:
		var initial_leg = grid.get_map_path(piece.get_hex(), mv_cmp.destination)
		for step in initial_leg.slice(1):
			mv_cmp.path.append(step)
		# Clear auto destination when switching to manual pathing
		mv_cmp.destination = null

	for step in next_leg.slice(1):
		mv_cmp.path.append(step)
	intent_arrows.refresh()

# Draws the path preview line: red (attack), orange (manual), green (auto)
func _update_path_preview(target_hex: Vector2i) -> void:
	preview_hex = target_hex
	if hex_to_move == null or not grid.Grid.has(target_hex):
		path_line.clear_points()
		return

	var piece = grid.get_piece(hex_to_move)
	if piece == null or not piece.can_move():
		path_line.clear_points()
		return

	# Attack preview (uses unit's attack_range)
	if attack_mode and piece.is_combatant:
		var in_range: bool = piece.can_attack_hex(target_hex, grid)
		path_line.default_color = ATTACK_COLOUR if in_range else OOR_COLOUR
		path_line.points = PackedVector2Array([grid.get_hex_pos(hex_to_move), grid.get_hex_pos(target_hex)])
		return

	var mv_cmp = piece.movement_comp
	var shift_held := Input.is_key_pressed(KEY_SHIFT)

	# Build the unit's current queued path (if any)
	var points := PackedVector2Array()
	var tail: Vector2i = hex_to_move
	if mv_cmp.path.size() > 0:
		points.append(grid.get_hex_pos(hex_to_move))
		for step in mv_cmp.path:
			points.append(grid.get_hex_pos(step))
		tail = mv_cmp.path.back()
	elif mv_cmp.destination != null:
		points.append_array(grid.get_hex_path(hex_to_move, mv_cmp.destination))
		tail = mv_cmp.destination

	# Manual preview extends from the tail; auto preview only previews hover when idle
	path_line.default_color = MANUAL_COLOUR if shift_held else AUTO_COLOUR
	if shift_held or points.is_empty():
		var leg: PackedVector2Array = grid.get_hex_path(tail, target_hex)
		if points.is_empty():
			points = leg
		elif leg.size() > 1:
			points.append_array(leg.slice(1))
	path_line.points = points

func _play_selected(hex, from_hex):
	var selected = grid.get_piece(hex)
	var previous_selected = grid.get_piece(from_hex)
	if not (previous_selected and selected):
		return

	var dist: int = HexUtils.utils.axial_distance(from_hex, hex)
	var same_team = previous_selected.is_allied == selected.is_allied

	# Queue an attack target for End Turn if enemy is in range (no instant spam-clicking)
	if not same_team:
		if previous_selected.can_attack_hex(hex, grid):
			previous_selected.movement_comp.clear_movement()
			previous_selected.set_attack_target(selected)
			intent_arrows.refresh()
	# Resupply if allied and adjacent
	elif dist == 1:
		board.supply(previous_selected, selected)

func _is_mouse_over_ui() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return hovered != null and hovered.mouse_filter != Control.MOUSE_FILTER_IGNORE

func _hovered_hex() -> Vector2i:
	return HexUtils.utils.oddr_to_axial(grid.local_to_map(get_global_mouse_position()))

# Returns the piece on hex, hiding enemy units that are currently in fog
func _get_visible_piece(hex: Vector2i):
	var piece = grid.get_piece(hex)
	if piece == null or piece.is_allied or piece is City:
		return piece
	if fog_of_war != null and not fog_of_war.is_hex_visible(hex):
		return null
	return piece

func _input(event):	
	if event is InputEventMouse and _is_mouse_over_ui():
		return
	if event.is_action_pressed("select"):
		var hex := _hovered_hex()
		
		# Checks the hex exists
		if grid.Grid.has(hex):
			var selected = _get_visible_piece(hex)

			# Clicking the already selected unit cancels its orders
			if hex_to_move != null and hex == hex_to_move:
				var active_piece = grid.get_piece(hex_to_move)
				if active_piece and active_piece.is_allied and active_piece.can_move():
					active_piece.movement_comp.clear_movement()
					active_piece.clear_attack_target()
					intent_arrows.refresh()
					_update_path_preview(hex)
				return

			# Attack mode: queue ranged/melee attack target or blind-fire hex for End Turn
			if attack_mode and hex_to_move != null:
				var active_piece = grid.get_piece(hex_to_move)
				if active_piece and active_piece.is_allied and active_piece.is_combatant:
					if active_piece.can_attack_hex(hex, grid):
						active_piece.movement_comp.clear_movement()
						if selected and selected.is_allied != active_piece.is_allied:
							active_piece.set_attack_target(selected)
						else:
							active_piece.set_attack_hex(hex)
						intent_arrows.refresh()
				attack_mode = false
				_deselect_piece()
				return

			# If a piece exists in the selected hex
			if selected:
				if hex_to_move != null:
					var active_piece = grid.get_piece(hex_to_move)
					var shift_held := Input.is_key_pressed(KEY_SHIFT)
					var has_orders: bool = active_piece and active_piece.is_allied and active_piece.can_move() and (active_piece.movement_comp.destination != null or active_piece.movement_comp.path.size() > 0)
					# If viewing an existing green path (no Shift), clicking another piece switches to it
					if has_orders and not shift_held:
						_select_piece(selected, hex)
					# Otherwise clicking a friendly unit's hex orders a move/convoy/swap into that hex
					elif active_piece and active_piece.can_move() and selected.can_move() and active_piece.is_allied == selected.is_allied:
						_handle_movement_command(active_piece, hex)
						if shift_held:
							_update_path_preview(hex)
						else:
							_deselect_piece()
					else:
						_play_selected(hex, hex_to_move)
						_deselect_piece()
				else:
					_select_piece(selected, hex)
			elif hex_to_move != null:
				var active_piece = grid.get_piece(hex_to_move)
				if active_piece and active_piece.is_allied and active_piece.can_move():
					_handle_movement_command(active_piece, hex)
					if Input.is_key_pressed(KEY_SHIFT):
						_update_path_preview(hex)
					else:
						_deselect_piece()
				
	elif event.is_action_pressed("deselect"):
		var hover_hex := _hovered_hex()
		if attack_mode:
			attack_mode = false
			_update_path_preview(hover_hex)
		else:
			var hovered_piece = _get_visible_piece(hover_hex)
			# Selecting another piece 
			if hovered_piece and hover_hex != hex_to_move:
				_select_piece(hovered_piece, hover_hex)
			else:
				_deselect_piece()

	elif event is InputEventKey and not event.echo:
		# Holding Shift enables manual pathing mode
		if event.keycode == KEY_SHIFT and hex_to_move != null:
			if event.pressed:
				_update_path_preview(_hovered_hex())
			else:
				_deselect_piece()
		# Key 1 toggles Attack Mode for a selected combatant
		elif event.pressed and event.keycode == KEY_1 and hex_to_move != null:
			var active_piece = grid.get_piece(hex_to_move)
			if active_piece and active_piece.is_combatant:
				attack_mode = not attack_mode
				_update_path_preview(_hovered_hex())
		elif event.pressed and event.keycode == KEY_ESCAPE:
			_deselect_piece()
		
	elif event is InputEventMouseMotion:
		if hex_to_move != null:
			var target_hex := _hovered_hex()
			if target_hex != preview_hex:
				_update_path_preview(target_hex)

# Functionality for a single game turn
func _clock_increment():
	_deselect_piece()
	week += 1
	weekcounter.text = "WEEK "+str(week)
	
	# Resolve combat
	board.unfreeze_all()
	board.resolve_all_combat()

	# Resolve movement
	board.resolve_all_movement()
	board.check_city_captures()

	# Auto-resupply between adjacent allied pieces (iterate pieces, not every hex)
	for piece in board.cities + board.units:
		if not is_instance_valid(piece) or not piece.can_supply() or piece.get_hex() == null:
			continue
		if piece is City and piece.is_neutral:
			continue
		for adjacent in HexUtils.utils.axial_neighbours(piece.get_hex()):
			var adj_piece = grid.get_piece(adjacent)
			if adj_piece and is_instance_valid(adj_piece) and piece.is_allied == adj_piece.is_allied:
				board.supply(piece, adj_piece)

	# Replenish cities unless neutral or besieged
	for city in board.cities:
		if not city.is_neutral and not city.is_sieged(grid):
			city.resource_comp.clock_cycle()

	# Deplete units and remove starved
	board.deplete_units()
	for unit in board.units:
		if is_instance_valid(unit):
			unit.weeks += 1
	board.unfreeze_all()
	
	territory_map.update_territory()

	# Plan enemy's moves
	enemy_ai.take_turn()

	# Draw card for the week that just passed
	_draw_card()

func _show_stats(piece):
	lbl_name.text = piece.unit_name if piece.unit_name != "" else str(piece.name)
	var show_details: bool = piece.is_allied and not (piece is City and piece.is_neutral)
	if show_details:
		lbl_res.text = "Resources: %d / %d" % [piece.get_resources(), piece.get_max_resources()]
		lbl_act.text = "Spent: %s" % str(piece.is_frozen)
		lbl_res.show()
		lbl_act.show()
	else:
		lbl_res.hide()
		lbl_act.hide()
	panel.show()

func _next_week_button():
	_clock_increment()
