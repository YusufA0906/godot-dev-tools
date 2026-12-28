@tool
extends EditorPlugin
## Turning the add-on on adds the PhotoMode autoload and its project settings.

const SETTINGS := {
	"photo_mode/hooks_script": "",
	"photo_mode/save_dir": "user://photos",
	"photo_mode/max_distance": 30.0,
	"photo_mode/collision_mask": 1,
	"photo_mode/key": KEY_F12,
}


func _enable_plugin() -> void:
	add_autoload_singleton("PhotoMode", "res://addons/photo_mode/photo_mode.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("PhotoMode")
