extends CenterContainer
class_name RenameDialog

## Simple modal popup to rename a player unit or city.

signal piece_renamed(piece: Node2D)

@onready var name_input: LineEdit = $Panel/VBox/NameInput

var _target_piece: Node2D = null

func open(piece: Node2D) -> void:
	_target_piece = piece
	name_input.text = str(piece.name)
	show()
	name_input.grab_focus()
	name_input.select_all()

func _apply() -> void:
	var cleaned: String = name_input.text.strip_edges()
	for bad: String in [".", "/", ":", "@", "\"", "%"]:
		cleaned = cleaned.replace(bad, "")
	if cleaned != "" and _target_piece != null and is_instance_valid(_target_piece):
		_target_piece.name = cleaned
		piece_renamed.emit(_target_piece)
	_close()

func _close() -> void:
	_target_piece = null
	hide()

func _on_ok_pressed() -> void:
	_apply()

func _on_cancel_pressed() -> void:
	_close()

func _on_name_input_submitted(_text: String) -> void:
	_apply()
