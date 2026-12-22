extends ColorRect
class_name GameOverScreen

## Full-screen Victory / Defeat overlay (runs even while the game tree is paused).

@onready var title_label: Label = $Center/VBox/TitleLabel
@onready var summary_label: Label = $Center/VBox/SummaryLabel

func open(player_lost: bool, week: int, headline: String, cities_held: int, territory_pct: int) -> void:
	title_label.text = "Defeat" if player_lost else "Victory!"
	summary_label.text = "%s\nThe campaign lasted %d weeks. Cities held: %d. Territory: %d%%." % [
		headline, week, cities_held, territory_pct
	]
	show()

func _on_play_again_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()

func _on_main_menu_pressed() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://ui/main_menu/main_menu.tscn")
