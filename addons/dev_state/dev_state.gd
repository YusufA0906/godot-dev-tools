extends Node
## DevState (autoload): saves and restores "where I am" in a running game.
##   DevState.capture()               -> Dictionary (the scene + the game's part)
##   await DevState.restore(state)    -> bool (changes scene if needed, waits
##                                       until it's ready, then the hooks restore)
##   DevState.save(path[, state])     -> the path written ("" on failure)
##   DevState.load_file(path)         -> Dictionary ({} if unreadable)
##   await DevState.restore_file(path)
## Start-up file: if user://dev_state_start.json exists when the game starts,
## it is restored and deleted (play from here, hand tests).
## Also keeps the last log lines (DevLog). Runs only in the editor or with the
## launch flag (dev_state/launch_flag, default --dev-console); otherwise it
## does nothing. The game's part comes from a DevStateHooks script
## (dev_state/hooks_script). See addons/dev_state/README.md.

signal restored(ok: bool)

const FORMAT := 1
const START_FILE := "user://dev_state_start.json"
const STATE_DIR := "user://dev_states"

var hooks: DevStateHooks
var busy := false
var enabled := false


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("dev_state/" + key, default)


static func allowed() -> bool:
	if OS.has_feature("editor"):
		return true
	var flag := str(setting("launch_flag", "--dev-console"))
	return flag != "" and (flag in OS.get_cmdline_user_args() or flag in OS.get_cmdline_args())


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	enabled = allowed()
	if not enabled:
		return
	DevLog.install(int(setting("log_lines", 500)))
	hooks = _make_hooks()
	if FileAccess.file_exists(START_FILE):
		_start.call_deferred()


func _exit_tree() -> void:
	DevLog.uninstall()


func _make_hooks() -> DevStateHooks:
	var path := str(setting("hooks_script", ""))
	var h: DevStateHooks = null
	if path != "" and ResourceLoader.exists(path):
		var s := load(path) as Script
		if s:
			h = s.new() as DevStateHooks
	if h == null:
		h = DevStateHooks.new()
	h.ds = self
	return h


## The state now: {"dev_state": 1, "time", "scene", "game": the hooks' part}.
func capture() -> Dictionary:
	var scene := get_tree().current_scene
	return {"dev_state": FORMAT, "time": Time.get_datetime_string_from_system(),
		"scene": scene.scene_file_path if scene else "", "game": hooks.capture() if hooks else {}}


## Puts the game back as `state` says: loads its scene if another is running,
## waits until the hooks say it's ready (10 s at most), then lets them restore.
func restore(state: Dictionary) -> bool:
	if not enabled or busy or state.is_empty():
		return false
	busy = true
	var ok := await _restore(state)
	busy = false
	restored.emit(ok)
	return ok


func _restore(state: Dictionary) -> bool:
	var tree := get_tree()
	var want := hooks.scene_for(state)
	var now := tree.current_scene.scene_file_path if tree.current_scene else ""
	if want != "" and want != now:
		if tree.change_scene_to_file(want) != OK:
			push_warning("DevState: couldn't load %s" % want)
			return false
		for i in 600:
			await tree.process_frame
			if tree.current_scene and tree.current_scene.scene_file_path == want:
				break
	for i in 600:
		if hooks.ready_to_restore():
			break
		await tree.process_frame
	if not hooks.ready_to_restore():
		push_warning("DevState: the scene never got ready to restore into")
		return false
	return await hooks.restore(state.get("game", {}))


## Writes `state` (default: the state now) as JSON. A bare name goes to
## user://dev_states/<name>.json. Returns the path, "" if it couldn't.
func save(path: String, state: Dictionary = {}) -> String:
	if state.is_empty():
		state = capture()
	path = _path(path)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("DevState: couldn't write %s" % path)
		return ""
	f.store_string(JSON.stringify(state, "\t"))
	f.close()
	return path


func load_file(path: String) -> Dictionary:
	path = _path(path)
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary and d.has("dev_state") else {}


func restore_file(path: String) -> bool:
	var d := load_file(path)
	if d.is_empty():
		push_warning("DevState: no state in %s" % _path(path))
		return false
	return await restore(d)


## Writes the start-up file: the next run of the game starts at `state`.
func set_start(state: Dictionary) -> String:
	return save(START_FILE, state)


func _path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p
	return "%s/%s%s" % [STATE_DIR, p, "" if p.ends_with(".json") else ".json"]


func _start() -> void:
	var d := load_file(START_FILE)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(START_FILE))
	if not d.is_empty():
		await restore(d)
