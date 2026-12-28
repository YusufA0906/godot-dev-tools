extends CanvasLayer
## BugReport (autoload): Ctrl+F12 (bug_report/key + bug_report/ctrl) in a
## running game takes the screenshot, then asks for a note: Enter saves a
## folder, Esc cancels, Tab shows the past reports (Restore, Open folder).
##   <save_dir>/<YYYYMMDD_HHMMSS>/
##     shot.png        the frame before the box showed (none when headless)
##     state.json      where you are, from the Dev State add-on (if it's on)
##     log.txt         the last log lines (Dev State's DevLog)
##     perf.json       fps, frame / physics / GPU ms, draw calls, memory, VRAM,
##                     the machine; "game": the hooks' extra()
##     settings.json   the hooks' settings()
##     note.txt        the note
## Code: await BugReport.report(note) -> folder; BugReport.list();
## await BugReport.restore(id); BugReport.open() / close() / is_open.
## Runs only in the editor or with bug_report/launch_flag (default
## --dev-console). Nothing is uploaded. See addons/bug_report/README.md.

signal saved(dir: String)

const ACCENT := Color(1.0, 0.72, 0.3)
const DIM := Color(0.62, 0.64, 0.68)
const BG := Color(0.06, 0.07, 0.08, 0.94)

var hooks: BugReportHooks
var enabled := false
var is_open := false
var list_open := false
## The last report's folder ("" before one).
var last_dir := ""

var _shot: Image
var _mouse_before := Input.MOUSE_MODE_VISIBLE
var _root: Control
var _panel: PanelContainer
var _note: LineEdit
var _hint: Label
var _list_box: VBoxContainer
var _list: ItemList
var _empty: Label
var _toast: PanelContainer
var _toast_text: Label
var _toast_tween: Tween
var _ids: PackedStringArray = []


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("bug_report/" + key, default)


static func allowed() -> bool:
	if OS.has_feature("editor"):
		return true
	var flag := str(setting("launch_flag", "--dev-console"))
	return flag != "" and (flag in OS.get_cmdline_user_args() or flag in OS.get_cmdline_args())


func save_dir() -> String:
	return str(setting("save_dir", "user://bug_reports")).trim_suffix("/")


func _ready() -> void:
	layer = 101 # over the dev console (99)
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = allowed()
	set_process_input(enabled)
	if enabled:
		hooks = _make_hooks()


func _make_hooks() -> BugReportHooks:
	var path := str(setting("hooks_script", ""))
	var h: BugReportHooks = null
	if path != "" and ResourceLoader.exists(path):
		var s := load(path) as Script
		if s:
			h = s.new() as BugReportHooks
	if h == null:
		h = BugReportHooks.new()
	h.br = self
	return h


# ------------------------------------------------------------------ keys

func _is_key(k: InputEventKey) -> bool:
	var key := int(setting("key", KEY_F12))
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
	if not is_open:
		return
	match k.keycode:
		KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close()
		KEY_ENTER, KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			if list_open:
				_restore_picked()
			else:
				submit()
		KEY_TAB:
			get_viewport().set_input_as_handled()
			show_list(not list_open)


# ----------------------------------------------------------- open / close

## Takes the screenshot, then shows the note box.
func open() -> void:
	if not enabled or is_open:
		return
	is_open = true # before the await: a second press doesn't open twice
	Engine.set_meta(&"bug_report_open", true)
	_shot = await _grab()
	if not is_open:
		return
	_build()
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = true
	_note.text = ""
	show_list(false)


func close() -> void:
	if not is_open:
		return
	is_open = false
	Engine.set_meta(&"bug_report_open", false)
	if _root:
		_root.visible = false
		_note.release_focus()
	Input.mouse_mode = _mouse_before


## Saves the open box's report (its screenshot and note) and closes it.
func submit() -> void:
	if not is_open:
		return
	var note := _note.text.strip_edges()
	var shot := _shot
	close()
	var dir := await report(note, shot)
	toast("Bug report saved: %s   (Ctrl+F12, Tab: past reports)" % dir.get_file() if dir != "" else "Couldn't save the bug report")


func show_list(on: bool) -> void:
	list_open = on
	if _root == null:
		return
	_list_box.visible = on
	_note.editable = not on
	_hint.text = "Enter restores  ·  Tab back to the note  ·  Esc closes" if on \
		else "Enter saves  ·  Tab past reports  ·  Esc cancels"
	if on:
		_fill_list()
		_list.grab_focus()
	else:
		_note.grab_focus()


# ---------------------------------------------------------------- report

## Writes a report folder and returns it ("" if it couldn't). Without a
## screenshot, takes one now (none when headless).
func report(note := "", shot: Image = null) -> String:
	if shot == null:
		shot = await _grab()
	var dir := "%s/%s" % [save_dir(), _stamp()]
	var n := 2
	while DirAccess.dir_exists_absolute(dir):
		dir = "%s/%s_%d" % [save_dir(), _stamp(), n]
		n += 1
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir)) != OK:
		push_warning("BugReport: couldn't make %s" % dir)
		return ""
	if shot and not shot.is_empty():
		shot.save_png(dir + "/shot.png")
	var ds := get_node_or_null("/root/DevState")
	if ds and ds.get("enabled"):
		ds.save(dir + "/state.json")
	var log_text := _log_text()
	if log_text != "":
		_write(dir + "/log.txt", log_text + "\n")
	# GPU time is measured only while asked for (nothing per frame otherwise).
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for i in 3:
		await get_tree().process_frame
	var perf := perf_info()
	RenderingServer.viewport_set_measure_render_time(vp, false)
	perf["game"] = hooks.extra()
	_write(dir + "/perf.json", JSON.stringify(perf, "\t"))
	_write(dir + "/settings.json", JSON.stringify(hooks.settings(), "\t"))
	_write(dir + "/note.txt", note + "\n")
	last_dir = dir
	print("BUG REPORT saved %s" % ProjectSettings.globalize_path(dir))
	saved.emit(dir)
	return dir


## What the frame costs now, and the machine.
func perf_info() -> Dictionary:
	var vp := get_viewport().get_viewport_rid()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp)
	var info := Engine.get_version_info()
	return {
		"fps": Engine.get_frames_per_second(),
		"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		"physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01),
		"gpu_ms": snappedf(gpu, 0.01) if gpu > 0.0 else null,
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"memory_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"vram_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"physics_frames": Engine.get_physics_frames(),
		"time": Time.get_datetime_string_from_system(),
		"scene": get_tree().current_scene.scene_file_path if get_tree().current_scene else "",
		"system": {
			"os": OS.get_name() + " " + OS.get_version(),
			"cpu": OS.get_processor_name(),
			"cores": OS.get_processor_count(),
			"gpu": RenderingServer.get_video_adapter_name(),
			"driver": RenderingServer.get_video_adapter_api_version(),
			"godot": str(info.get("string", "")),
			"screen": [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y],
		},
	}


## The past reports, newest first: {id, dir, note, shot, state}.
func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := DirAccess.open(save_dir())
	if d == null:
		return out
	var names := d.get_directories()
	names.sort()
	names.reverse()
	for id in names:
		var dir := "%s/%s" % [save_dir(), id]
		var note := FileAccess.get_file_as_string(dir + "/note.txt").strip_edges() if FileAccess.file_exists(dir + "/note.txt") else ""
		out.append({"id": id, "dir": dir, "note": note.get_slice("\n", 0),
			"shot": FileAccess.file_exists(dir + "/shot.png"), "state": FileAccess.file_exists(dir + "/state.json")})
	return out


## Puts the game back where report `id` was taken (Dev State). False if it
## has no state or Dev State isn't on.
func restore(id: String) -> bool:
	var ds := get_node_or_null("/root/DevState")
	var path := "%s/%s/state.json" % [save_dir(), id]
	if ds == null or not ds.get("enabled") or not FileAccess.file_exists(path):
		return false
	return await ds.restore_file(path)


func open_folder(id: String) -> void:
	OS.shell_open(ProjectSettings.globalize_path("%s/%s" % [save_dir(), id]))


# ------------------------------------------------------------------ UI

func _build() -> void:
	if _root:
		return
	_root = Control.new()
	_root.name = "BugReportUI"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _box(BG, ACCENT))
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.custom_minimum_size = Vector2(620, 0)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_bottom = -48
	_root.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("BUG REPORT", ACCENT, 15))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_label("screenshot, place, log, settings", DIM, 13))
	_note = LineEdit.new()
	_note.placeholder_text = "What's wrong? (optional)"
	_note.custom_minimum_size = Vector2(0, 36)
	_note.add_theme_stylebox_override("normal", _box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.15), 6))
	_note.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0.5), ACCENT, 6))
	_note.text_submitted.connect(func(_t): submit())
	v.add_child(_note)
	_list_box = VBoxContainer.new()
	_list_box.visible = false
	v.add_child(_list_box)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(0, 240)
	_list.add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.15), 6))
	_list.item_activated.connect(func(_i): _restore_picked())
	_list_box.add_child(_list)
	_empty = _label("No reports yet", DIM, 13)
	_list_box.add_child(_empty)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_list_box.add_child(row)
	var b_restore := Button.new()
	b_restore.text = "Restore"
	b_restore.pressed.connect(_restore_picked)
	row.add_child(b_restore)
	var b_open := Button.new()
	b_open.text = "Open folder"
	b_open.pressed.connect(func():
		var i := _picked()
		open_folder(_ids[i] if i >= 0 else ""))
	row.add_child(b_open)
	_hint = _label("", DIM, 13)
	v.add_child(_hint)
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", _box(BG, ACCENT, 6))
	_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM) # where the box was (HUDs sit in the corners)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_bottom = -48
	_toast.visible = false
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_text = _label("", Color(0.92, 0.92, 0.92), 13)
	_toast.add_child(_toast_text)
	add_child(_toast) # outside _root: shows after the box closes


func _fill_list() -> void:
	_list.clear()
	_ids.clear()
	for r in list():
		var t: String = r["id"]
		var when := "%s-%s-%s %s:%s" % [t.substr(0, 4), t.substr(4, 2), t.substr(6, 2), t.substr(9, 2), t.substr(11, 2)] if t.length() >= 13 else t
		var tags := ("" if r["state"] else "  (no place)")
		_list.add_item("%s   %s%s" % [when, r["note"] if r["note"] != "" else "—", tags])
		_ids.append(t)
	_empty.visible = _ids.is_empty()
	if not _ids.is_empty():
		_list.select(0)


func _picked() -> int:
	var s := _list.get_selected_items() if _list else PackedInt32Array()
	return s[0] if s.size() > 0 else -1


func _restore_picked() -> void:
	var i := _picked()
	if i < 0:
		return
	var id := _ids[i]
	close()
	var ok := await restore(id)
	toast("Restored %s" % id if ok else "Couldn't restore %s (no place saved, or Dev State is off)" % id)


## A short message at the bottom middle that fades after 4 s.
func toast(text: String) -> void:
	_build()
	_toast_text.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(4.0)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)
	_toast_tween.tween_callback(func(): _toast.visible = false)


func _label(text: String, color: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	return l


func _box(bg: Color, border: Color, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(pad)
	return s


# ------------------------------------------------------------------ helpers

func _grab() -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var hidden: Array = []
	for n in hooks.hide_for_shot() + ([_toast] if _toast else []):
		if is_instance_valid(n) and n.visible:
			n.visible = false
			hidden.append(n)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for n in hidden:
		if is_instance_valid(n):
			n.visible = true
	return img


## The Dev State add-on's DevLog, found by class name (this add-on works
## without it).
func _log_text() -> String:
	for c in ProjectSettings.get_global_class_list():
		if c["class"] == &"DevLog":
			var s := load(c["path"]) as Script
			return str(s.call("text")) if s else ""
	return ""


func _stamp() -> String:
	var t := Time.get_datetime_dict_from_system()
	return "%04d%02d%02d_%02d%02d%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()
