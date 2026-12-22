extends Node2D
class_name Game

## Composition root: builds GameServices, wires every subsystem together,
## generates mountains + towns, and spawns the starting forces.

const HEXGRID = preload("res://addons/Hexgrid/hex.gd")

const PLAYER_CAPITAL_HEX := Vector2i(0, 3)
const ENEMY_CAPITAL_HEX := Vector2i(0, -3)
const ENEMY_STARTING_UNITS := {
	"infantry_a": Vector2i(1, -3),
	"infantry_b": Vector2i(-1, -2),
	"artillery":  Vector2i(0, -2),
}
const TOWN_NAMES := ["Brennfeld", "Kaltenmoor", "Severin", "Ostbruck", "Witmark", "Lindenhal"]

@onready var grid: HexGrid = %Grid
@onready var ui: UIManager = $UI
@onready var path_preview_line: Line2D = $PathLine
@onready var card_manager: CardManager = $CardManager
@onready var enemy_ai: EnemyAI = $EnemyAI
@onready var rail_network: RailNetwork = $RailNetwork
@onready var fow_manager: FOWManager = $FowManager
@onready var modifiers: ModifierManager = $ModifierManager
@onready var terrain_manager: TerrainManager = $TerrainManager
@onready var weather: WeatherManager = $WeatherManager
@onready var board: Board = $Board
@onready var turn_manager: TurnManager = $TurnManager
@onready var input_controller: InputController = $InputController
@onready var control_map: ControlMap = $ControlMap

var HEX = HEXGRID.new()
var town_hexes: Array[Vector2i] = []

func _ready() -> void:
	var s := GameServices.new()
	s.grid = grid
	s.board = board
	s.turn = turn_manager
	s.modifiers = modifiers
	s.weather = weather
	s.terrain = terrain_manager
	s.rail_network = rail_network
	s.fow = fow_manager
	s.card_manager = card_manager
	s.enemy_ai = enemy_ai
	s.ui = ui
	s.control = control_map
	s.input = input_controller

	# World generation
	terrain_manager.setup(grid)
	grid.terrain = terrain_manager
	town_hexes = _pick_town_hexes(randi_range(1, 3))
	terrain_manager.generate({
		"capital_hexes": [PLAYER_CAPITAL_HEX, ENEMY_CAPITAL_HEX],
		"city_hexes": town_hexes,
		"occupied": ENEMY_STARTING_UNITS.values(),
	})
	rail_network.setup(grid, terrain_manager)

	# Systems setup
	weather.setup(modifiers)
	control_map.setup(s)
	board.setup(s)
	card_manager.setup(s)
	enemy_ai.setup(s)
	fow_manager.setup(grid, rail_network, board)
	ui.setup(s)
	turn_manager.setup(s)
	input_controller.setup(s, path_preview_line)

	# UI -> gameplay signals
	ui.next_week_requested.connect(turn_manager.advance_week)
	ui.card_choice_made.connect(card_manager.resolve_choice)
	ui.fire_mode_toggled.connect(input_controller.set_attack_mode)

	_spawn_starting_forces()
	fow_manager.update_fow()
	turn_manager.prepare_first_turn()

func _pick_town_hexes(count: int) -> Array[Vector2i]:
	var capitals: Array[Vector2i] = [PLAYER_CAPITAL_HEX, ENEMY_CAPITAL_HEX]
	var blocked: Array = ENEMY_STARTING_UNITS.values()

	var candidates: Array[Vector2i] = []
	for hex: Vector2i in grid.Grid.keys():
		if hex in blocked:
			continue
		var ok: bool = true
		for cap: Vector2i in capitals:
			if int(HEX.axial_distance(hex, cap)) < 3:
				ok = false
				break
		if ok:
			candidates.append(hex)
	candidates.shuffle()

	var picked: Array[Vector2i] = []
	for hex: Vector2i in candidates:
		if picked.size() >= count:
			break
		var clear: bool = true
		for p: Vector2i in picked:
			if int(HEX.axial_distance(hex, p)) < 3:
				clear = false
				break
		if clear:
			picked.append(hex)
	return picked

func _spawn_starting_forces() -> void:
	board.add_city("Aldermark", PLAYER_CAPITAL_HEX, 1, true)
	board.add_city("Veslograd", ENEMY_CAPITAL_HEX, 2, true)

	# Split towns fairly by proximity to each capital (equidistant starts neutral).
	var names: Array = TOWN_NAMES.duplicate()
	names.shuffle()
	for i: int in range(town_hexes.size()):
		var hex: Vector2i = town_hexes[i]
		var d_player: int = int(HEX.axial_distance(hex, PLAYER_CAPITAL_HEX))
		var d_enemy: int = int(HEX.axial_distance(hex, ENEMY_CAPITAL_HEX))
		var team: int = 1 if d_player < d_enemy else (2 if d_enemy < d_player else 0)
		board.add_city(str(names[i]), hex, team)

	# Player forces arrive via the opening Doctrine choice card.
	board.add_unit("infantry", ENEMY_STARTING_UNITS["infantry_a"], 2)
	board.add_unit("infantry", ENEMY_STARTING_UNITS["infantry_b"], 2)
	board.add_unit("artillery", ENEMY_STARTING_UNITS["artillery"], 2)
