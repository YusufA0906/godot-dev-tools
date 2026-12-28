extends CanvasLayer
## Input Replay (autoload "InputReplay"): records input from a saved Dev State
## and plays it back.
## Ctrl+F9 starts / stops a recording; Ctrl+Shift+F9 replays the last one.
## A recording: DevState.capture() first, then per physics tick the input
## events the window got (mouse motion summed), the strength of every
## InputMap action that changed (so actions set by code, e.g. Steam Input,
## replay too) and, every checkpoint_every ticks, where the player is
## (ReplayHooks.probe()). Saved as user://replays/<name>.replay (JSON lines).
## Replay restores the Dev State, then feeds the events back with
## Input.parse_input_event() and the actions with action_press / release,
## tick by tick, and reports how far each checkpoint drifted (snap = put the
## player back at each one). Same inputs, not a full determinism: physics
## and frame times can drift; run replays with --fixed-fps 60 to keep the
## frame steps the same. Dev only (editor, or the launch flag).

signal recorded(path: String)
signal finished(report: Dictionary)

const FORMAT := 1

var enabled := false
var hooks: ReplayHooks
var mode := "" # "", "rec" or "play"
var last_path := ""
var report := {}

var _tick := 0
var _lines: Array = [] # rec: {t, e, a, c}; play: the file's
var _by_tick := {}
var _header := {}
var _events: Array = [] # rec: events seen since the last tick
var _actions := {} # rec: action -> strength last tick
var _drifts: Array = []
var _snap := false
var _label: Label


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("input_replay/" + key, default)


func _ready() -> void:
	layer = 99
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 1000 # last in each tick
	var flag := str(setting("launch_flag", "--dev-console"))
	enabled = OS.has_feature("editor") or flag in OS.get_cmdline_args() or flag in OS.get_cmdline_user_args()
	if not enabled:
		set_physics_process(false)
		set_process_input(false)
		return
	var path := str(setting("hooks_script", ""))
	var s: Script = load(path) if path != "" and ResourceLoader.exists(path) else null
	hooks = s.new() if s else ReplayHooks.new()
	hooks.replay = self
	get_window().window_input.connect(_on_window_input)
	_label = Label.new()
	_label.position = Vector2(16, 110)
	_label.add_theme_font_size_override("font_size", 14)
	_label.visible = false
	add_child(_label)


func _input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo or mode == "play":
		return
	var key := int(setting("key", KEY_F9))
	if (k.keycode == key or k.physical_keycode == key) and k.ctrl_pressed and not k.alt_pressed:
		get_viewport().set_input_as_handled()
		if k.shift_pressed:
			if last_path != "" and mode == "":
				play(last_path)
		elif mode == "rec":
			stop()
		elif mode == "":
			record()


func _dev_state() -> Node:
	return get_node_or_null("/root/DevState")


# ------------------------------------------------------------------ record

## Starts recording (name "" = the date and time).
func record(name := "") -> void:
	if not enabled or mode != "":
		return
	if name == "":
		name = Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var ds := _dev_state()
	_header = {"input_replay": FORMAT, "name": name.validate_filename(), "date": Time.get_datetime_string_from_system(),
		"physics_hz": Engine.physics_ticks_per_second, "state": ds.capture() if ds else {},
		"every": int(setting("checkpoint_every", 60))}
	_lines = []
	_events = []
	_actions = {}
	for a in InputMap.get_actions():
		if not str(a).begins_with("ui_"):
			_actions[a] = Input.get_action_raw_strength(a)
	_header["actions"] = _actions.duplicate()
	_tick = 0
	mode = "rec"
	_lines.append({"t": 0, "c": hooks.probe()})
	_show("● REC input  (Ctrl+F9 stops)")
	print("INPUT REPLAY recording %s" % _header["name"])


## Stops recording and saves; returns the path ("" if nothing).
func stop() -> String:
	if mode == "play":
		_finish(true)
		return ""
	if mode != "rec":
		return ""
	mode = ""
	_lines.append({"t": _tick, "c": hooks.probe(), "end": true})
	_header["ticks"] = _tick
	var dir := str(setting("dir", "user://replays"))
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(_header["name"] + ".replay")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_show("")
		return ""
	f.store_line(JSON.stringify(_header))
	for l in _lines:
		f.store_line(JSON.stringify(l))
	f.close()
	last_path = path
	_show("")
	print("INPUT REPLAY saved %s (%d ticks, %.1f s)" % [ProjectSettings.globalize_path(path), _tick, _tick / float(_header["physics_hz"])])
	recorded.emit(path)
	return path


func _on_window_input(ev: InputEvent) -> void:
	if mode != "rec":
		return
	var k := ev as InputEventKey
	if k and (k.keycode == int(setting("key", KEY_F9)) or k.physical_keycode == int(setting("key", KEY_F9))):
		return
	var e := encode(ev)
	if e.is_empty():
		return
	if e["k"] == "mm" and not _events.is_empty() and _events[-1]["k"] == "mm":
		var m: Dictionary = _events[-1] # sum motion within a tick
		m["rel"] = [m["rel"][0] + e["rel"][0], m["rel"][1] + e["rel"][1]]
		m["pos"] = e["pos"]
		m["mask"] = e["mask"]
		return
	_events.append(e)


func _physics_process(_d: float) -> void:
	if mode == "rec":
		_tick += 1
		var line := {"t": _tick}
		if not _events.is_empty():
			line["e"] = _events
			_events = []
		var changed := {}
		for a in _actions:
			var v := snappedf(Input.get_action_raw_strength(a), 0.001)
			if v != _actions[a]:
				_actions[a] = v
				changed[a] = v
		if not changed.is_empty():
			line["a"] = changed
		if _tick % int(_header["every"]) == 0:
			line["c"] = hooks.probe()
		if line.size() > 1:
			_lines.append(line)
		if _label.visible:
			_label.text = "● REC input  %.1f s  (Ctrl+F9 stops)" % (_tick / float(Engine.physics_ticks_per_second))
	elif mode == "play":
		_tick += 1
		var l: Dictionary = _by_tick.get(_tick, {})
		if l.has("c"):
			var d: float = hooks.drift(l["c"], hooks.probe())
			_drifts.append([_tick, d])
			if _snap:
				hooks.snap(l["c"])
		if l.has("end") or _tick >= int(_header.get("ticks", 0)):
			_finish(false)
			return
		_feed(_tick + 1)
		if _label.visible:
			_label.text = "▶ REPLAY  %.1f / %.1f s" % [_tick / float(Engine.physics_ticks_per_second), int(_header["ticks"]) / float(Engine.physics_ticks_per_second)]


# ------------------------------------------------------------------ play

## Plays a recording: restores its Dev State (awaits it), then its input.
## opts: snap (put the player back at each checkpoint). Returns false if it
## couldn't start. finished(report) comes at the end.
func play(path: String, opts := {}) -> bool:
	if not enabled or mode != "":
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	_header = JSON.parse_string(f.get_line())
	_by_tick = {}
	while not f.eof_reached():
		var s := f.get_line()
		if s.strip_edges() == "":
			continue
		var l: Dictionary = JSON.parse_string(s)
		_by_tick[int(l["t"])] = l
	_snap = bool(opts.get("snap", false))
	mode = "play"
	set_physics_process(false)
	var ds := _dev_state()
	if ds and not _header.get("state", {}).is_empty():
		var ok: bool = await ds.restore(_header["state"])
		if not ok:
			push_warning("InputReplay: couldn't restore the recording's Dev State")
	var t0 := Time.get_ticks_msec()
	while not hooks.ready() and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().physics_frame
	for a in _header.get("actions", {}):
		if InputMap.has_action(a):
			_set_action(a, float(_header["actions"][a]))
	_drifts = []
	_tick = 0
	last_path = path
	var c0: Dictionary = _by_tick.get(0, {}).get("c", {})
	if not c0.is_empty():
		_drifts.append([0, hooks.drift(c0, hooks.probe())])
	_show("▶ REPLAY")
	print("INPUT REPLAY playing %s (%d ticks)" % [path, int(_header.get("ticks", 0))])
	_feed(1)
	set_physics_process(true)
	return true


func _feed(t: int) -> void:
	var l: Dictionary = _by_tick.get(t, {})
	for e in l.get("e", []):
		var ev := decode(e)
		if ev:
			Input.parse_input_event(ev)
	var acts: Dictionary = l.get("a", {})
	for a in acts:
		if InputMap.has_action(a):
			_set_action(a, float(acts[a]))


func _set_action(a: StringName, v: float) -> void:
	if v > 0.0:
		Input.action_press(a, v)
	else:
		Input.action_release(a)


func _finish(stopped: bool) -> void:
	mode = ""
	for a in InputMap.get_actions():
		Input.action_release(a)
	var worst := 0.0
	for d in _drifts:
		if d[1] != INF:
			worst = maxf(worst, d[1])
	report = {"path": last_path, "ticks": _tick, "stopped": stopped, "checkpoints": _drifts,
		"max_drift": worst, "end_drift": _drifts[-1][1] if not _drifts.is_empty() else INF}
	_show("")
	print("INPUT REPLAY done %s: %d ticks, drift at the end %.3f m, worst %.3f m%s" % [last_path.get_file(), _tick, report["end_drift"], worst, " (stopped)" if stopped else ""])
	finished.emit(report)


func _show(t: String) -> void:
	if _label:
		_label.text = t
		_label.visible = t != ""
		_label.modulate = Color(1, 0.4, 0.35) if mode == "rec" else Color(0.5, 0.85, 1.0)


# ------------------------------------------------------------------ events

## An input event as JSON-friendly data ({} for kinds not recorded).
static func encode(ev: InputEvent) -> Dictionary:
	var mods := 0
	if ev is InputEventWithModifiers:
		var m := ev as InputEventWithModifiers
		mods = int(m.shift_pressed) | int(m.ctrl_pressed) << 1 | int(m.alt_pressed) << 2 | int(m.meta_pressed) << 3
	if ev is InputEventKey:
		var k := ev as InputEventKey
		return {"k": "key", "code": k.keycode, "phys": k.physical_keycode, "uni": k.unicode, "down": k.pressed, "echo": k.echo, "mods": mods}
	if ev is InputEventMouseButton:
		var b := ev as InputEventMouseButton
		return {"k": "mb", "btn": b.button_index, "down": b.pressed, "dbl": b.double_click, "pos": [b.position.x, b.position.y], "f": b.factor, "mask": b.button_mask, "mods": mods}
	if ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		return {"k": "mm", "rel": [mm.relative.x, mm.relative.y], "pos": [mm.position.x, mm.position.y], "mask": mm.button_mask, "mods": mods}
	if ev is InputEventJoypadButton:
		var j := ev as InputEventJoypadButton
		return {"k": "jb", "dev": j.device, "btn": j.button_index, "down": j.pressed, "p": j.pressure}
	if ev is InputEventJoypadMotion:
		var jm := ev as InputEventJoypadMotion
		return {"k": "jm", "dev": jm.device, "axis": jm.axis, "v": jm.axis_value}
	if ev is InputEventAction:
		var ac := ev as InputEventAction
		return {"k": "act", "a": ac.action, "down": ac.pressed, "s": ac.strength}
	return {}


static func decode(e: Dictionary) -> InputEvent:
	var mods := int(e.get("mods", 0))
	var out: InputEvent = null
	match str(e.get("k", "")):
		"key":
			var k := InputEventKey.new()
			k.keycode = int(e["code"]) as Key
			k.physical_keycode = int(e["phys"]) as Key
			k.unicode = int(e["uni"])
			k.pressed = bool(e["down"])
			k.echo = bool(e["echo"])
			out = k
		"mb":
			var b := InputEventMouseButton.new()
			b.button_index = int(e["btn"]) as MouseButton
			b.pressed = bool(e["down"])
			b.double_click = bool(e["dbl"])
			b.position = Vector2(e["pos"][0], e["pos"][1])
			b.global_position = b.position
			b.factor = float(e["f"])
			b.button_mask = int(e["mask"])
			out = b
		"mm":
			var m := InputEventMouseMotion.new()
			m.relative = Vector2(e["rel"][0], e["rel"][1])
			m.screen_relative = m.relative
			m.position = Vector2(e["pos"][0], e["pos"][1])
			m.global_position = m.position
			m.button_mask = int(e["mask"])
			out = m
		"jb":
			var j := InputEventJoypadButton.new()
			j.device = int(e["dev"])
			j.button_index = int(e["btn"]) as JoyButton
			j.pressed = bool(e["down"])
			j.pressure = float(e["p"])
			out = j
		"jm":
			var jm := InputEventJoypadMotion.new()
			jm.device = int(e["dev"])
			jm.axis = int(e["axis"]) as JoyAxis
			jm.axis_value = float(e["v"])
			out = jm
		"act":
			var ac := InputEventAction.new()
			ac.action = StringName(e["a"])
			ac.pressed = bool(e["down"])
			ac.strength = float(e["s"])
			out = ac
	if out is InputEventWithModifiers:
		var w := out as InputEventWithModifiers
		w.shift_pressed = mods & 1 != 0
		w.ctrl_pressed = mods & 2 != 0
		w.alt_pressed = mods & 4 != 0
		w.meta_pressed = mods & 8 != 0
	return out
