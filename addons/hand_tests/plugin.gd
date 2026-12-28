@tool
extends EditorPlugin
## Turning the add-on on adds the HandTests autoload and its project settings.

const SETTINGS := {
	"hand_tests/hooks_script": "",
	"hand_tests/list_file": "res://hand_tests/hand_tests.cfg",
	"hand_tests/results_dir": "res://hand_tests/results",
	"hand_tests/key": KEY_F11,
	"hand_tests/ctrl": true,
	"hand_tests/launch_flag": "--dev-console",
}


func _enable_plugin() -> void:
	add_autoload_singleton("HandTests", "res://addons/hand_tests/hand_tests.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("HandTests")
