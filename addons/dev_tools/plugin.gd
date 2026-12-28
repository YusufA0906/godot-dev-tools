@tool
extends EditorPlugin
## Turning the add-on on adds the DevTools autoload (it starts the tools in
## runs from the project); turning it off removes it.

const AUTOLOAD := "DevTools"


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD, "res://addons/dev_tools/dev_tools.gd")


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)
