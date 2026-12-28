class_name BugReportHooks
extends RefCounted
## How the bug report fits a game. This base works for any project; a game
## extends it and names its script in the project setting
## bug_report/hooks_script. See addons/bug_report/README.md.

## The BugReport autoload.
var br: Node


## The game's settings, written to settings.json (anything JSON holds).
## Default: the window and rendering basics.
func settings() -> Dictionary:
	var w := br.get_window()
	return {"window_size": [w.size.x, w.size.y], "mode": w.mode, "vsync": DisplayServer.window_get_vsync_mode(),
		"msaa_3d": br.get_viewport().msaa_3d, "scaling_3d_scale": br.get_viewport().scaling_3d_scale}


## Anything else worth having, written to perf.json under "game" (e.g. debug
## readouts).
func extra() -> Dictionary:
	return {}


## Canvas items or layers to hide for the screenshot (e.g. a debug overlay).
## The report's own panel is never in it.
func hide_for_shot() -> Array:
	return []
