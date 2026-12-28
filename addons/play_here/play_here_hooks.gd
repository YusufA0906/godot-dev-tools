class_name PlayHereHooks
extends RefCounted
## How "play from here" fits a game. This base works for any project: it
## plays the edited scene with its camera put where the editor camera is. A
## game extends it and names its script in the project setting
## play_here/hooks_script (e.g. to start on a planet at that spot). The state
## it builds is restored in the game by the Dev State add-on's hooks.
## See addons/play_here/README.md.


## The game's part of the Dev State to start at, from the editor camera's
## transform (world space of the edited scene). `options`: "clock" ("editor"
## or "morning"), "mode" ("auto", "walk" or "fly").
func state_from_camera(cam: Transform3D, _edited_root: Node, _options: Dictionary) -> Dictionary:
	return {"camera": DevStateHooks.xform(cam)}


## The scene to play.
func scene_for(edited_root: Node) -> String:
	return edited_root.scene_file_path if edited_root else ""


## One line for the editor's output: where it will start.
func describe(game: Dictionary) -> String:
	return "camera at %s" % [DevStateHooks.to_xform(game.get("camera")).origin]
