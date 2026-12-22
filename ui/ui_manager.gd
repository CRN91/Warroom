extends CanvasLayer
class_name UIManager

## Coordinates the HUD scenes in ui.tscn (TopBar, StatsPanel, CardUI, StockBar,
## Toasts, RenameDialog, CityPicker, GameOverScreen, DebugLabel).
## Layout and styling live in ui.tscn and ui/warroom_theme.tres — this script
## only updates text/state and forwards user actions via signals.

signal next_week_requested
signal card_choice_made(card_data: Dictionary, choice: String)
signal fire_mode_toggled(active: bool)

@onready var top_bar_lbl: Label = $HUD/TopBar/TopBarLabel
@onready var menu_button: Button = $HUD/MenuButton
@onready var stats_panel: StatsPanel = $HUD/StatsPanel
@onready var card_ui: CardUI = $HUD/CardUI
@onready var stock_lbl: Label = $HUD/StockBar/StockLabel
@onready var fire_mode_banner: PanelContainer = $HUD/FireModeBanner
@onready var end_turn_button: Button = $HUD/EndTurnButton
@onready var toast_box: VBoxContainer = $HUD/ToastBox
@onready var version_lbl: Label = $HUD/VersionLabel
@onready var debug_lbl: Label = $HUD/DebugLabel
@onready var rename_dialog: RenameDialog = $HUD/RenameDialog
@onready var city_picker: CityPickerDialog = $HUD/CityPicker
@onready var game_over_screen: GameOverScreen = $HUD/GameOverScreen

var s: GameServices
var decision_pending: bool = false

func setup(services: GameServices) -> void:
	s = services
	version_lbl.text = Events.VERSION

	stats_panel.hide()
	card_ui.hide()
	fire_mode_banner.hide()

	card_ui.card_chosen.connect(_on_card_chosen)
	stats_panel.rename_requested.connect(rename_dialog.open)
	stats_panel.fire_mode_toggled.connect(func(active: bool) -> void: fire_mode_toggled.emit(active))
	rename_dialog.piece_renamed.connect(func(_p: Node2D) -> void: refresh_stats())
	city_picker.closed.connect(func() -> void: set_decision_pending(false))

	Events.week_advanced.connect(func(_d: int) -> void: refresh_top_bar())
	Events.weather_changed.connect(func(_w: String) -> void: refresh_top_bar())
	Events.toast.connect(show_toast)
	Events.decision_pending.connect(set_decision_pending)

	refresh_top_bar()
	refresh_stock()

func _process(_delta: float) -> void:
	# Stock can change from cards, rail planning, or building — cheap to keep fresh.
	refresh_stock()

# ── Top bar & stock ───────────────────────────────────────────────────────────

func refresh_top_bar() -> void:
	if s == null:
		return
	var w_name: String = s.weather.weather_name
	var weather_part: String = "" if w_name == "clear" else "   •   %s" % w_name.capitalize()
	var held_pct: int = int(round(s.control.territory_share(1) * 100.0)) if s.control != null else 0
	top_bar_lbl.text = "Week %d   •   %s (%s)%s   •   %d%% held" % [
		s.turn.week, s.weather.date_string(), s.weather.current_season().capitalize(), weather_part, held_pct
	]

func refresh_stock() -> void:
	if s == null:
		return
	stock_lbl.text = "Stock — rail: %d   trains: %d   tunnels: %d" % [
		s.rail_network.player_rail_stock,
		s.rail_network.player_train_stock,
		s.terrain.tunnel_stock,
	]

# ── Stats panel & Fire Mode ───────────────────────────────────────────────────

func show_stats(piece: Node2D) -> void:
	var fire_active: bool = s != null and s.input != null and s.input.attack_mode
	stats_panel.show_piece(piece, fire_active)

func refresh_stats() -> void:
	var p: Node2D = stats_panel.current_piece
	if p != null and is_instance_valid(p):
		show_stats(p)
	else:
		hide_panels()

func hide_panels() -> void:
	stats_panel.clear_piece()

func set_fire_mode_ui(active: bool) -> void:
	fire_mode_banner.visible = active
	stats_panel.set_fire_mode_pressed(active)

# ── Cards, decisions & dialogs ────────────────────────────────────────────────

func set_decision_pending(pending: bool) -> void:
	decision_pending = pending
	end_turn_button.disabled = pending
	end_turn_button.text = "Decision required" if pending else "End Turn"

func show_city_picker(eligible_cities: Array, cost: int, on_pick: Callable) -> void:
	set_decision_pending(true)
	city_picker.open(eligible_cities, cost, on_pick)

func show_game_over(player_lost: bool, week: int, headline: String = "") -> void:
	var held: int = 0
	for c: Node in s.board.cities:
		if is_instance_valid(c) and (c as Unit).team == 1:
			held += 1
	var territory: int = int(round(s.control.territory_share(1) * 100.0)) if s.control != null else 0
	game_over_screen.open(player_lost, week, headline, held, territory)

func on_week_finished() -> void:
	if stats_panel.visible:
		refresh_stats()
	_refresh_debug()

# ── Toasts ────────────────────────────────────────────────────────────────────

func show_toast(message: String) -> void:
	var toast := PanelContainer.new()
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var lbl := Label.new()
	lbl.text = message
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_child(lbl)
	toast_box.add_child(toast)

	while toast_box.get_child_count() > 4:
		var oldest: Node = toast_box.get_child(0)
		toast_box.remove_child(oldest)
		oldest.queue_free()

	var tween := toast.create_tween()
	tween.tween_interval(2.6)
	tween.tween_property(toast, "modulate:a", 0.0, 0.6)
	tween.tween_callback(toast.queue_free)

# ── Debug overlay (F3) ────────────────────────────────────────────────────────

func toggle_debug() -> void:
	debug_lbl.visible = not debug_lbl.visible
	_refresh_debug()

func _refresh_debug() -> void:
	if not debug_lbl.visible or s == null:
		return
	var debug_lines: Array[String] = ["WEATHER: %s" % s.weather.weather_name, "── active modifiers ──"]
	var desc: Array[String] = s.modifiers.describe()
	if desc.is_empty():
		debug_lines.append("(none)")
	else:
		debug_lines.append_array(desc)
	debug_lines.append("── deck: %d cards ──" % s.card_manager.deck.size())
	debug_lbl.text = "\n".join(debug_lines)

# ── Mouse shield ──────────────────────────────────────────────────────────────

func is_mouse_over_ui() -> bool:
	var hovered: Control = get_viewport().gui_get_hovered_control()
	return hovered != null and hovered.mouse_filter != Control.MOUSE_FILTER_IGNORE

# ── Signal handlers (wired in ui.tscn) ────────────────────────────────────────

func _on_end_turn_pressed() -> void:
	next_week_requested.emit()

func _on_card_chosen(card_data: Dictionary, choice: String) -> void:
	set_decision_pending(false)
	card_choice_made.emit(card_data, choice)

func _on_menu_button_pressed() -> void:
	# Two-click confirm so one stray click doesn't abandon a run
	if menu_button.text == "Menu":
		menu_button.text = "Abandon run?"
		get_tree().create_timer(2.5).timeout.connect(func() -> void:
			if is_instance_valid(menu_button):
				menu_button.text = "Menu"
		)
	else:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://ui/main_menu/main_menu.tscn")
