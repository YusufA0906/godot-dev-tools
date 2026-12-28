class_name HandTestHooks
extends RefCounted
## How hand tests fit a game. This base works for any project: setup lines
## are not run (it says so). A game extends it and names its script in the
## project setting hand_tests/hooks_script, e.g. to run setup lines as dev
## console commands. See addons/hand_tests/README.md.

## The HandTests autoload.
var ht: Node


## Runs a test's setup lines (after its scene is loaded and its state
## restored). Returns the lines that failed, with why ("line: why"). May
## await (e.g. for a landing to finish before the next line).
func run_setup(lines: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for l in lines:
		if l.strip_edges() != "":
			out.append("%s: no hooks to run setup lines" % l)
	return out


## Whether the scene is ready for the setup (e.g. done loading). Waited for,
## 10 s at most.
func scene_ready() -> bool:
	return ht.get_tree().current_scene != null


## Canvas items to hide for a result's screenshot besides the add-on's own.
func hide_for_shot() -> Array:
	return []
