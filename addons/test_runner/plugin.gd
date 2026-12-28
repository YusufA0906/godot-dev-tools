@tool
extends EditorPlugin
## Adds the "Checks" bottom panel and the add-on's project settings.

var SETTINGS := { # a var: PackedStringArray() isn't a constant
	"test_runner/pattern": "res://tools/check_*.gd",
	"test_runner/parallel": 0,
	"test_runner/timeout_s": 900,
	"test_runner/fixed_fps": 60,
	"test_runner/variants": PackedStringArray(),
	"test_runner/fresh_file_env": "",
}

var _dock: Control


func _enable_plugin() -> void:
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _enter_tree() -> void:
	_dock = preload("res://addons/test_runner/test_runner_dock.gd").new()
	_dock.name = "Checks"
	add_control_to_bottom_panel(_dock, "Checks")


func _exit_tree() -> void:
	if _dock:
		_dock.runner.stop_all()
		remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null
