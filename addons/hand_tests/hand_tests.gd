extends CanvasLayer
## HandTests (autoload): Ctrl+F11 (hand_tests/key + hand_tests/ctrl) in a
## running game opens the project's list of tests to try by hand
## (hand_tests/list_file, a ConfigFile: one section per test). This scene's
## tests come first, then the rest by area, each marked with its last result.
##   Go     loads the test's scene, restores its Dev State file (if any),
##          runs its setup lines through the hooks, closes the panel and shows
##          the test's steps in a strip at the top while you try it
##   Pass / Fail / Skip   with the note: a screenshot (without this UI) and a
##          line in <results_dir>/<YYYY-MM-DD>.md, the picture beside it in
##          <results_dir>/<YYYY-MM-DD>/ (res://hand_tests/results by default
##          when run from the editor, user://hand_tests/results otherwise)
## Ctrl+F11 again or Esc closes. Code: tests(), latest(), await go(id),
## await mark(id, result, note). Runs only in the editor or with
## hand_tests/launch_flag (default --dev-console). See addons/hand_tests/README.md.

signal marked(id: String, result: String)

const RESULTS := ["PASS", "FAIL", "SKIP"]
const ACCENT := Color(1.0, 0.72, 0.3)
const DIM := Color(0.62, 0.64, 0.68)
const TEXT := Color(0.92, 0.92, 0.92)
const BG := Color(0.06, 0.07, 0.08, 0.95)
const COLORS := {"PASS": Color(0.45, 0.85, 0.5), "FAIL": Color(1.0, 0.42, 0.38), "SKIP": Color(0.62, 0.64, 0.68)}
const FIELDS := {"title": "", "area": "other", "doc": "", "scene": "", "state": "", "setup": [], "steps": "", "expect": "", "added": ""}

var hooks: HandTestHooks
var enabled := false
var is_open := false
## The test you went to with Go and haven't marked yet ("" for none).
var active := ""

var _tests: Array[Dictionary] = []
var _latest := {}
var _latest_dirty := true
var _ids: PackedStringArray = [] # list row -> test id ("" for a header)
var _mouse_before := Input.MOUSE_MODE_VISIBLE
var _root: Control
var _list: ItemList
var _title: Label
var _meta: Label
var _steps: Label
var _expect: Label
var _last: Label
var _note: LineEdit
var _go: Button
var _hint: Label
var _strip: PanelContainer
var _strip_text: Label
var _strip_warn: Label


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("hand_tests/" + key, default)


static func allowed() -> bool:
	if OS.has_feature("editor"):
		return true
	var flag := str(setting("launch_flag", "--dev-console"))
	return flag != "" and (flag in OS.get_cmdline_user_args() or flag in OS.get_cmdline_args())


## Where results go: the setting in runs from the editor, user:// otherwise
## (res:// can't be written in an exported game).
func results_dir() -> String:
	var d := str(setting("results_dir", "res://hand_tests/results")).trim_suffix("/")
	if d.begins_with("res://") and not OS.has_feature("editor"):
		d = "user://hand_tests/results"
	return d


func _ready() -> void:
	layer = 100 # over the dev console (99), under the bug report (101)
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = allowed()
	set_process_input(enabled)
	if enabled:
		hooks = _make_hooks()


func _make_hooks() -> HandTestHooks:
	var path := str(setting("hooks_script", ""))
	var h: HandTestHooks = null
	if path != "" and ResourceLoader.exists(path):
		var s := load(path) as Script
		if s:
			h = s.new() as HandTestHooks
	if h == null:
		h = HandTestHooks.new()
	h.ht = self
	return h


# ------------------------------------------------------------------ data

## Every test in the list file, in its order: {id, title, area, doc, scene,
## state, setup (PackedStringArray), steps, expect, added}.
func tests(reload := false) -> Array[Dictionary]:
	if not _tests.is_empty() and not reload:
		return _tests
	_tests.clear()
	var cfg := ConfigFile.new()
	var path := str(setting("list_file", "res://hand_tests/hand_tests.cfg"))
	if cfg.load(path) != OK:
		push_warning("HandTests: no list at %s" % path)
		return _tests
	for id in cfg.get_sections():
		var t := {"id": id}
		for k in FIELDS:
			t[k] = cfg.get_value(id, k, FIELDS[k])
		var setup: Variant = t["setup"]
		t["setup"] = PackedStringArray(setup) if setup is Array else (str(setup).split("\n", false) if str(setup) != "" else PackedStringArray())
		if str(t["title"]) == "":
			t["title"] = id
		_tests.append(t)
	return _tests


func test(id: String) -> Dictionary:
	for t in tests():
		if t["id"] == id:
			return t
	return {}


## The last result of each test from the results files:
## id -> {result, note, time ("YYYY-MM-DD HH:MM"), shot (path or "")}.
func latest() -> Dictionary:
	if not _latest_dirty:
		return _latest
	_latest = {}
	var dir := results_dir()
	var files := DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray()
	files.sort()
	for f in files:
		if not f.ends_with(".md"):
			continue
		var day := f.get_basename()
		for line in FileAccess.get_file_as_string(dir + "/" + f).split("\n"):
			var c := line.split("|")
			if c.size() < 7:
				continue
			var res := c[3].strip_edges()
			if not res in RESULTS:
				continue
			var shot := c[5].strip_edges()
			var m := shot.find("](")
			shot = dir + "/" + shot.substr(m + 2).trim_suffix(")") if m >= 0 else ""
			_latest[c[2].strip_edges().trim_prefix("`").trim_suffix("`")] = {"result": res, "note": c[4].strip_edges(),
				"time": "%s %s" % [day, c[1].strip_edges()], "shot": shot}
	_latest_dirty = false
	return _latest


# ------------------------------------------------------------------ go / mark

## Takes you to test `id` set up: its scene, its saved spot, its setup lines.
## Returns what went wrong (empty when all is well).
func go(id: String) -> PackedStringArray:
	var t := test(id)
	var problems := PackedStringArray()
	if t.is_empty():
		problems.append("no test %s" % id)
		return problems
	close()
	var tree := get_tree()
	var ds := get_node_or_null("/root/DevState")
	var state := str(t["state"])
	if state != "":
		if ds == null or not ds.get("enabled"):
			problems.append("state %s: the Dev State add-on isn't on" % state)
		elif not await ds.restore_file(state):
			problems.append("state %s: couldn't restore it" % state)
	elif str(t["scene"]) != "":
		var now := tree.current_scene.scene_file_path if tree.current_scene else ""
		if now != t["scene"]:
			if tree.change_scene_to_file(t["scene"]) != OK:
				problems.append("couldn't load %s" % t["scene"])
			else:
				for i in 600:
					await tree.process_frame
					if tree.current_scene and tree.current_scene.scene_file_path == t["scene"]:
						break
	for i in 600:
		if hooks.scene_ready():
			break
		await tree.process_frame
	problems.append_array(await hooks.run_setup(t["setup"]))
	active = id
	_show_strip(t, problems)
	for p in problems:
		push_warning("HandTests %s: %s" % [id, p])
	return problems


## Records a result ("PASS", "FAIL" or "SKIP") with a note and a screenshot
## (none when headless). Returns the results file's path.
func mark(id: String, result: String, note := "") -> String:
	result = result.to_upper()
	if not result in RESULTS:
		push_warning("HandTests: result must be one of %s" % [RESULTS])
		return ""
	var was_open := is_open
	if was_open:
		close()
	var shot := await _grab()
	var dir := results_dir()
	var day := Time.get_date_string_from_system()
	var t := Time.get_time_dict_from_system()
	var hhmm := "%02d:%02d" % [t.hour, t.minute]
	var md := "%s/%s.md" % [dir, day]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var shot_cell := ""
	if shot and not shot.is_empty():
		var name := "%s_%02d%02d%02d.png" % [id, t.hour, t.minute, t.second]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("%s/%s" % [dir, day]))
		shot.save_png("%s/%s/%s" % [dir, day, name])
		shot_cell = "[shot](%s/%s)" % [day, name]
	var f: FileAccess
	if FileAccess.file_exists(md):
		f = FileAccess.open(md, FileAccess.READ_WRITE)
		f.seek_end()
	else:
		f = FileAccess.open(md, FileAccess.WRITE)
		if f:
			f.store_string("# Hand test results %s\n\nWritten by the Hand Tests add-on (Ctrl+F11). Newest last.\n\n| Time | Test | Result | Note | Screenshot |\n|---|---|---|---|---|\n" % day)
	if f == null:
		push_warning("HandTests: couldn't write %s" % md)
		return ""
	var clean := note.strip_edges().replace("|", "/").replace("\n", " ")
	f.store_string("| %s | `%s` | %s | %s | %s |\n" % [hhmm, id, result, clean, shot_cell])
	f.close()
	_latest_dirty = true
	if active == id:
		active = ""
		_strip.visible = false
	print("HAND TEST %s %s%s" % [id, result, (": " + clean) if clean != "" else ""])
	marked.emit(id, result)
	if was_open:
		open(id)
	return md


# ------------------------------------------------------------------ keys

func _is_key(k: InputEventKey) -> bool:
	var key := int(setting("key", KEY_F11))
	return (k.keycode == key or k.physical_keycode == key) and k.ctrl_pressed == bool(setting("ctrl", true)) \
		and not k.shift_pressed and not k.alt_pressed


func _input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if _is_key(k):
		get_viewport().set_input_as_handled()
		if is_open:
			close()
		else:
			open()
		return
	if is_open and k.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()


# ------------------------------------------------------------------ panel

## Opens the panel on test `id` (default: the one you went to, else the first
## of this scene).
func open(id := "") -> void:
	if not enabled:
		return
	_build()
	tests(true)
	is_open = true
	Engine.set_meta(&"hand_tests_open", true)
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = true
	_fill(id if id != "" else active)


func close() -> void:
	if not is_open:
		return
	is_open = false
	Engine.set_meta(&"hand_tests_open", false)
	_root.visible = false
	_note.release_focus()
	Input.mouse_mode = _mouse_before


func picked() -> String:
	var s := _list.get_selected_items() if _list else PackedInt32Array()
	return _ids[s[0]] if s.size() > 0 and s[0] < _ids.size() else ""


func _fill(select_id: String) -> void:
	_list.clear()
	_ids.clear()
	var scene := get_tree().current_scene.scene_file_path if get_tree().current_scene else ""
	var here: Array[Dictionary] = []
	var areas := {}
	for t in tests():
		if t["scene"] == scene and scene != "":
			here.append(t)
		else:
			if not areas.has(t["area"]):
				areas[t["area"]] = []
			areas[t["area"]].append(t)
	var lat := latest()
	var first := -1
	var groups: Array = []
	if not here.is_empty():
		groups.append(["This scene", here])
	for a in areas:
		groups.append([str(a).capitalize(), areas[a]])
	for g in groups:
		var hi := _list.add_item(g[0].to_upper())
		_list.set_item_selectable(hi, false)
		_list.set_item_custom_fg_color(hi, ACCENT)
		_ids.append("")
		for t in g[1]:
			var r: Dictionary = lat.get(t["id"], {})
			var tag := str(r.get("result", "    "))
			var i := _list.add_item("%s   %s" % [tag.rpad(4), t["title"]])
			_list.set_item_custom_fg_color(i, COLORS.get(tag, TEXT))
			_list.set_item_tooltip(i, t["id"])
			_ids.append(t["id"])
			if first < 0 and (select_id == "" or t["id"] == select_id):
				first = i
	if first < 0:
		first = _ids.find(_ids[1]) if _ids.size() > 1 else -1 # the first test
	if first >= 0:
		_list.select(first)
		_list.ensure_current_is_visible()
	_show(picked())


func _show(id: String) -> void:
	var t := test(id)
	_go.disabled = t.is_empty() or (str(t["scene"]) == "" and str(t["state"]) == "")
	if t.is_empty():
		_title.text = "No tests" if tests().is_empty() else "Pick a test"
		_meta.text = "List: %s" % setting("list_file", "") if tests().is_empty() else ""
		_steps.text = ""
		_expect.text = ""
		_last.text = ""
		return
	_title.text = t["title"]
	var where := str(t["scene"]).get_file() if str(t["scene"]) != "" else "no scene: the steps say where"
	_meta.text = "%s  ·  %s%s%s" % [t["area"], where, ("  ·  " + str(t["doc"])) if str(t["doc"]) != "" else "",
		("  ·  added " + str(t["added"])) if str(t["added"]) != "" else ""]
	_steps.text = str(t["steps"])
	_expect.text = str(t["expect"])
	var r: Dictionary = latest().get(id, {})
	_last.text = "Last: %s  %s%s" % [r["result"], r["time"], ("  —  " + str(r["note"])) if str(r["note"]) != "" else ""] \
		if not r.is_empty() else "Not tried yet"
	_last.add_theme_color_override("font_color", COLORS.get(r.get("result", ""), DIM))


func _press(result: String) -> void:
	var id := picked()
	if id == "":
		return
	var note := _note.text
	_note.text = ""
	await mark(id, result, note)


func _show_strip(t: Dictionary, problems: PackedStringArray) -> void:
	_build()
	_strip_text.text = "HAND TEST  %s\n%s\nExpect: %s\nCtrl+F11: mark it" % [t["title"], t["steps"], t["expect"]]
	_strip_warn.text = "Setup: " + "; ".join(problems) if not problems.is_empty() else ""
	_strip_warn.visible = not problems.is_empty()
	_strip.visible = true


func _build() -> void:
	if _root:
		return
	_root = Control.new()
	_root.name = "HandTestsUI"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(BG, ACCENT))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(1040, 560)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("HAND TESTS", ACCENT, 15))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_label("results: %s" % results_dir(), DIM, 13))
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(420, 0)
	_list.add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.15), 6))
	_list.item_selected.connect(func(i): _show(_ids[i]))
	_list.item_activated.connect(func(_i): _go_picked())
	h.add_child(_list)
	var r := VBoxContainer.new()
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_constant_override("separation", 8)
	h.add_child(r)
	_title = _label("", TEXT, 18)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_child(_title)
	_meta = _label("", DIM, 13)
	_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_child(_meta)
	r.add_child(_label("STEPS", ACCENT, 12))
	_steps = _label("", TEXT, 14)
	_steps.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_child(_steps)
	r.add_child(_label("EXPECT", ACCENT, 12))
	_expect = _label("", TEXT, 14)
	_expect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_child(_expect)
	var sp2 := Control.new()
	sp2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.add_child(sp2)
	_last = _label("", DIM, 13)
	r.add_child(_last)
	_note = LineEdit.new()
	_note.placeholder_text = "Note (optional): what you saw"
	_note.custom_minimum_size = Vector2(0, 34)
	_note.add_theme_stylebox_override("normal", _box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.15), 6))
	_note.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0.5), ACCENT, 6))
	r.add_child(_note)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	r.add_child(row)
	_go = _button("Go", _go_picked)
	row.add_child(_go)
	var sp3 := Control.new()
	sp3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp3)
	for res in RESULTS:
		var b := _button(res.capitalize(), _press.bind(res))
		b.add_theme_color_override("font_color", COLORS[res])
		row.add_child(b)
	_hint = _label("Go: there, set up  ·  Pass / Fail / Skip: saved with the note and a screenshot  ·  Esc or Ctrl+F11 closes", DIM, 12)
	v.add_child(_hint)
	_strip = PanelContainer.new()
	_strip.add_theme_stylebox_override("panel", _box(BG, ACCENT, 10))
	_strip.set_anchors_preset(Control.PRESET_TOP_RIGHT) # clear of a top-centre compass
	_strip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_strip.offset_top = 150 # below the compass bar too
	_strip.offset_right = -16
	_strip.custom_minimum_size = Vector2(440, 0)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.visible = false
	var sv := VBoxContainer.new()
	_strip.add_child(sv)
	_strip_text = _label("", TEXT, 13)
	_strip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_strip_text.custom_minimum_size = Vector2(420, 0)
	sv.add_child(_strip_text)
	_strip_warn = _label("", COLORS["FAIL"], 13)
	_strip_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(_strip_warn)
	add_child(_strip) # outside _root: shows while you play


func _go_picked() -> void:
	var id := picked()
	if id != "" and not _go.disabled:
		await go(id)


func _label(text: String, color: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(84, 32)
	b.pressed.connect(action)
	return b


func _box(bg: Color, border: Color, pad := 16) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(pad)
	return s


func _grab() -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var hidden: Array = []
	for n in hooks.hide_for_shot() + [_root, _strip]:
		if is_instance_valid(n) and n.visible:
			n.visible = false
			hidden.append(n)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for n in hidden:
		if is_instance_valid(n):
			n.visible = true
	return img
