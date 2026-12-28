@tool
extends EditorPlugin
## Adds the "Assets" bottom panel and the add-on's project settings. No
## autoload: nothing of it runs in the game.

var SETTINGS := { # a var: PackedStringArray() isn't a constant
	"asset_audit/skip": PackedStringArray([".godot", ".git"]),
	"asset_audit/roots": PackedStringArray(),
	"asset_audit/dev_roots": PackedStringArray(),
	"asset_audit/max_texture": 2048,
	"asset_audit/rules_file": "res://asset_rules.cfg",
	"asset_audit/licences_file": "res://asset_licences.cfg",
	"asset_audit/credits_file": "res://CREDITS.txt",
}

var _dock: Control


func _enable_plugin() -> void:
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _enter_tree() -> void:
	_dock = preload("res://addons/asset_audit/audit_dock.gd").new()
	_dock.name = "Assets"
	_dock.selected_path = func() -> String: return EditorInterface.get_current_path()
	_dock.show_in_files = func(p: String) -> void: EditorInterface.get_file_system_dock().navigate_to_path(p)
	add_control_to_bottom_panel(_dock, "Assets")


func _exit_tree() -> void:
	if _dock:
		remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null
