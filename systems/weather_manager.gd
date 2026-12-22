extends Node
class_name WeatherManager

## Owns the in-game calendar (1 turn = 1 week from a random spring start),
## seasons, and the active weather front (stored as "weather"-tagged modifiers).

const MONTHS := ["January", "February", "March", "April", "May", "June",
	"July", "August", "September", "October", "November", "December"]
const MONTH_weekS := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

var weather_name: String = "clear"
var start_doy: int = 60
var week: int = 0

var _modifiers: ModifierManager

func setup(modifiers: ModifierManager) -> void:
	_modifiers = modifiers
	start_doy = randi_range(60, 151)   # March 1 .. May 31
	Events.week_advanced.connect(func(d: int) -> void: week = d)

func current_doy() -> int:
	return (start_doy + week * 7) % 365

func current_season() -> String:
	var doy: int = current_doy()
	if doy < 60:  return "winter"
	if doy < 152: return "spring"
	if doy < 244: return "summer"
	if doy < 335: return "autumn"
	return "winter"

func date_string() -> String:
	var doy: int = current_doy()
	for m: int in range(12):
		if doy < MONTH_weekS[m]:
			return "%s %d" % [MONTHS[m], doy + 1]
		doy -= MONTH_weekS[m]
	return "December 31"

func set_weather(new_weather: String, modifier_bundles: Array = [], source: String = "") -> void:
	weather_name = new_weather
	_modifiers.remove_by_tag("weather")
	for m: Dictionary in modifier_bundles:
		var mm: Dictionary = m.duplicate(true)
		var tags: Array = mm.get("tags", [])
		if not ("weather" in tags):
			tags.append("weather")
		mm["tags"] = tags
		if source != "" and not mm.has("source"):
			mm["source"] = source
		_modifiers.add_modifier(mm)
	Events.weather_changed.emit(weather_name)

func clear_weather() -> void:
	set_weather("clear")

func on_week_tick() -> void:
	if weather_name == "clear":
		return
	for m: Dictionary in _modifiers.mods:
		if "weather" in (m.get("tags", []) as Array):
			return
	weather_name = "clear"
	Events.weather_changed.emit(weather_name)
