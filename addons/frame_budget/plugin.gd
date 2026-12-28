@tool
extends EditorPlugin
## Turning the add-on on adds the BudgetOverlay autoload and its settings,
## and the editor gets a Traces bottom panel (trace_view.gd)
## (the markers, FrameBudget, are a static class: no autoload needed).

const SETTINGS := {
	"frame_budget/hooks_script": "",
	"frame_budget/budget_file": "res://frame_budget.cfg",
	"frame_budget/key": KEY_F10,
	"frame_budget/ctrl": true,
	"frame_budget/launch_flag": "--dev-console",
	"frame_budget/window": 60,
	"frame_budget/trace_seconds": 10.0,
	"frame_budget/trace_max_frames": 7200,
}


func _enable_plugin() -> void:
	add_autoload_singleton("BudgetOverlay", "res://addons/frame_budget/frame_budget.gd")
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _disable_plugin() -> void:
	remove_autoload_singleton("BudgetOverlay")


var _dock: Control


func _enter_tree() -> void:
	_dock = preload("res://addons/frame_budget/trace_view.gd").new()
	_dock.name = "Traces"
	add_control_to_bottom_panel(_dock, "Traces")


func _exit_tree() -> void:
	if _dock:
		remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null
