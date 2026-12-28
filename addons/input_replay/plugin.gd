@tool
extends EditorPlugin
## Adds the InputReplay autoload and the add-on's project settings (each only
## if missing).

const SETTINGS := {
	"input_replay/hooks_script": "",
	"input_replay/key": KEY_F9,
	"input_replay/dir": "user://replays",
	"input_replay/checkpoint_every": 60,
	"input_replay/launch_flag": "--dev-console",
}


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/InputReplay"):
		add_autoload_singleton("InputReplay", "res://addons/input_replay/input_replay.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("InputReplay")
