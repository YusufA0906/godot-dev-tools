extends Node
## The DevTools autoload (added by turning the add-on on): starts the live
## inspector (F11) and the audio mixer (Shift+F11) in runs from the project
## (OS.has_feature("editor")). Exported games never make them.
## See README.md for how a game plugs in (input blocking, its sound bank).


func _ready() -> void:
	DevToolsHooks.start()
