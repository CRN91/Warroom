class_name GameServices
extends RefCounted

## Single typed bundle built once by Game._ready() and passed to each system
## via setup(s). Keeps references explicit without every manager reaching into Game.

var grid: HexGrid
var board: Board
var turn: TurnManager
var control: ControlMap
var input: InputController
var modifiers: ModifierManager
var weather: WeatherManager
var terrain: TerrainManager
var rail_network: RailNetwork
var fow: FOWManager
var card_manager: CardManager
var enemy_ai: EnemyAI
var ui: UIManager
