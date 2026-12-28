extends Node
## The Cinema add-on's autoload: in runs from the project (the editor, or the
## editor binary with --path), F8 opens the sequencer on the running scene
## when the game hasn't made one itself. It makes a director (project setting
## cinema/director_scene) and an editor in the current scene the first time.
## Off with cinema/f8_anywhere = false (a game that opens it its own way).

var director: CinemaDirector
var editor: CinemaEditor


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _unhandled_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey and ev.pressed and not ev.echo and (ev as InputEventKey).keycode == KEY_F8):
		return
	if not OS.has_feature("editor") or not ProjectSettings.get_setting("cinema/f8_anywhere", true):
		return
	print("CINEMA ", toggle())
	get_viewport().set_input_as_handled()


## Opens (or closes) the sequencer on the current scene.
func toggle() -> String:
	if editor and is_instance_valid(editor):
		return editor.toggle()
	var scene := get_tree().current_scene
	if scene == null:
		return "No scene"
	var ps := load(str(ProjectSettings.get_setting("cinema/director_scene", "res://addons/cinema/cinema_director.tscn"))) as PackedScene
	director = ps.instantiate() as CinemaDirector
	scene.add_child(director)
	editor = CinemaEditor.new()
	editor.name = "CinemaEditor"
	editor.director = director
	scene.add_child(editor)
	return editor.open()
