@tool
extends EditorPlugin
## Turning the add-on on adds the DevState autoload and its project settings.

const SETTINGS := {
	"dev_state/hooks_script": "",
	"dev_state/launch_flag": "--dev-console",
	"dev_state/log_lines": 500,
}


func _enable_plugin() -> void:
	add_autoload_singleton("DevState", "res://addons/dev_state/dev_state.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("DevState")
