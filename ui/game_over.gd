extends ColorRect
class_name GameOverScreen

# Full-screen Victory / Defeat overlay (process_mode = ALWAYS so buttons work while paused)

@onready var title_label: Label = $Center/VBox/TitleLabel
@onready var summary_label: Label = $Center/VBox/SummaryLabel

func open(player_lost: bool, weeks: int, headline: String, cities_held: int, territory_percent: int) -> void:
	title_label.text = "Defeat" if player_lost else "Victory!"
	summary_label.text = "%s\nThe campaign lasted %d weeks. Cities held: %d. Territory: %d%%." % [
		headline, weeks, cities_held, territory_percent
	]
	show()

func _on_play_again_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()

func _on_main_menu_pressed() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://ui/main_menu.tscn")
