class_name PlayHere
extends RefCounted
## Play from here: builds the Dev State to start at from the editor camera
## and writes Dev State's start-up file (user://dev_state_start.json), which
## the DevState autoload restores when the game starts. The editor plugin
## (plugin.gd) calls these and then plays the scene; tests call them directly.

const START_FILE := "user://dev_state_start.json" # DevState.START_FILE
const OPTIONS := {"clock": "editor", "mode": "auto"}


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("play_here/" + key, default)


static func make_hooks() -> PlayHereHooks:
	var path := str(setting("hooks_script", ""))
	if path != "" and ResourceLoader.exists(path):
		var s := load(path) as Script
		if s:
			var h := s.new() as PlayHereHooks
			if h:
				return h
	return PlayHereHooks.new()


## The whole Dev State (as DevState.capture() makes it) to start at.
static func build_state(cam: Transform3D, edited_root: Node, options: Dictionary = {}, hooks: PlayHereHooks = null) -> Dictionary:
	if hooks == null:
		hooks = make_hooks()
	var opts := OPTIONS.duplicate()
	opts.merge(options, true)
	return {"dev_state": 1, "time": Time.get_datetime_string_from_system(), "scene": hooks.scene_for(edited_root),
		"game": hooks.state_from_camera(cam, edited_root, opts), "from": "play_here"}


## Writes the start-up file. Returns its path ("" if it couldn't).
static func write_start(state: Dictionary) -> String:
	var f := FileAccess.open(START_FILE, FileAccess.WRITE)
	if f == null:
		push_warning("PlayHere: couldn't write %s" % START_FILE)
		return ""
	f.store_string(JSON.stringify(state, "\t"))
	f.close()
	return START_FILE
