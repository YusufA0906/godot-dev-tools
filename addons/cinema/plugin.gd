@tool
extends EditorPlugin
## Turning the add-on on adds the Cinema autoload (F8 in any scene) and its
## project settings.

const SETTINGS := {
	"cinema/sequences_dir": "res://cinematics",
	"cinema/director_scene": "res://addons/cinema/cinema_director.tscn",
	"cinema/record_scene": "",
	"cinema/record_setup": "",
	"cinema/f8_anywhere": true,
}


func _enable_plugin() -> void:
	add_autoload_singleton("Cinema", "res://addons/cinema/cinema.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("Cinema")
