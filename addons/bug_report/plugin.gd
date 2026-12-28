@tool
extends EditorPlugin
## Turning the add-on on adds the BugReport autoload and its project settings.

const SETTINGS := {
	"bug_report/hooks_script": "",
	"bug_report/save_dir": "user://bug_reports",
	"bug_report/key": KEY_F12,
	"bug_report/ctrl": true,
	"bug_report/launch_flag": "--dev-console",
}


func _enable_plugin() -> void:
	add_autoload_singleton("BugReport", "res://addons/bug_report/bug_report.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("BugReport")
