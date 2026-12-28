class_name CinemaEditor
extends CanvasLayer
## The Cinema add-on's shot editor, laid out like Unreal's Sequencer (F8;
## addons/cinema/README.md). Works in any scene with a CinemaDirector; a game's
## director adds its own rows, events, keys and take sources (its hooks). A
## panel along the bottom of the screen:
##   toolbar    sequence list, transport (start, previous key, play shot,
##              play sequence, next key, end), Key (camera), the time, close
##   shot tabs  every shot of the sequence; + adds one from the view, x deletes
##   timeline   tracks with their + key buttons, ruler, keys, playhead
##              (cinema_timeline.gd: click / drag, wheel zoom, middle-drag pan)
##   details    the selected key: time, value, curve; delete
## Above it the 3D view: hold the right mouse button to fly (mouse look + WASD,
## Space / Ctrl, Shift fast), let go to get the cursor back.
## Every change is saved to the sequence file at once (the sequences folder).
## Finer curve work: Godot's Animation panel (cinema_director.tscn).
## Keys (as before, still there):
##   K camera key · (a game's own keys, e.g. P ship, T clock) · R focus on the
##   middle of the screen (again: off) · - / = field of view · , / . (and the
##   arrows) scrub, Shift finer · Home / End · Delete keys at the playhead ·
##   Space or Enter play the shot (Shift: the sequence) · PgUp / PgDn shots ·
##   Insert new shot · F8 close
## Round 2 (2026-12-09): Ctrl+Z / Ctrl+Y undo / redo (100 steps, this session),
##   Shift-click / box select keys, Ctrl+C / Ctrl+V copy / paste at the playhead
##   (any shot), Ctrl+A every key; "Curves" swaps the rows for the curve editor
##   (cinema_curves.gd); the details' Ease sets how a key's track leaves it;
##   the Look-at track aims the camera at a point or a game's target; Record
##   makes a take (cinema_takes.gd): a camera take from here, a game's own
##   takes (e.g. a vehicle take from a cockpit seat, where F8 opens only
##   the take bar).
## Phase 2: Camera mode (free / orbit round the look-at target), orbit angle,
##   height and distance, dolly zoom width, handheld shake rows;
##   the View menu's letterbox / thirds / safe frames (cinema_guides.gd) and
##   the camera path in 3D; each shot's Blend in (cut, crossfade, dip to black
##   or white) next to the shot tabs.

const STEP := 0.5
const FINE := 0.1
const MODE_ITEMS := ["Free (the keyed camera)", "Orbit round the look-at target"]
const BLEND_ITEMS := [["Cut", "cut"], ["Crossfade", "crossfade"], ["Dip to black", "black"], ["Dip to white", "white"]]
const VIEW_ITEMS := ["Letterbox 2.39:1", "Rule of thirds", "Safe frames", "Camera path in 3D"]
const UNDO_MAX := 100

## Copied keys (kept across shots and sequences): [{row, dt, keys: [...]}].
static var clipboard: Array = []

const PANEL_BG := Color(0.11, 0.11, 0.11, 0.97)
const BAR_BG := Color(0.16, 0.16, 0.16)
const ACCENT := Color(0.95, 0.33, 0.15)

var director: CinemaDirector
## The timeline's rows: the add-on's own and the director's extra_rows()
## (before Fade).
var rows: Array = []
var shot_i := 0
var playhead := 0.0
var status := ""
## Focus for the next camera key (0 = off).
var focus := 0.0

var _root: PanelContainer
var timeline: CinemaTimeline
var _seq_list: OptionButton
var _shot_tabs: HBoxContainer
var _time_label: Label
var _status_label: Label
var _play_btn: Button
var _play_all_btn: Button
var _sel_label: Label
var _sel_time: SpinBox
var _sel_value: SpinBox
var _sel_curve: OptionButton
var _sel_delete: Button
var _event_menu: PopupMenu
var _syncing := false
var _saved := {}
var _flying := false
var curves: CinemaCurves
var takes: CinemaTakes
var _undo: Array = []
var _redo: Array = []
var _sel_ease: OptionButton
var _sel_ease_label: Label
var _curves_btn: Button
var _takes_list: OptionButton
var _look_menu: PopupMenu
var _take_menu: PopupMenu
var _rec_bar: PanelContainer
var _rec_label: Label
## The take bar's buttons for the director's compact take sources.
var _rec_sources: Array[Button] = []
var _rec_stop: Button
## Opened compact (director.edit_compact(), e.g. from a cockpit seat): only
## the take bar.
var _compact := false
var guides: CinemaGuides
var _view_menu: MenuButton
var render_panel: CinemaRender
var _mode_menu: PopupMenu
## The camera path (and the director's path_props, key marks, look-at points) in 3D.
var show_path := true
var _path: MeshInstance3D
var _imesh: ImmediateMesh


func _ready() -> void:
	layer = 98
	visible = false
	rows = CinemaTimeline.CORE_ROWS.duplicate()
	var fade_at := rows.size() - 2
	for r in director.extra_rows():
		rows.insert(fade_at, r)
		fade_at += 1
	takes = CinemaTakes.new()
	takes.name = "Takes"
	takes.editor = self
	takes.changed.connect(func(): _refresh_tabs())
	add_child(takes)
	_build()


func is_open() -> bool:
	return visible


func toggle() -> String:
	return close() if visible else open()


func open() -> String:
	if director.library == null:
		var files := CinemaDirector.sequence_files()
		if files.is_empty():
			new_sequence()
		else:
			director.load_sequence(files[0])
	_undo.clear()
	_redo.clear()
	if director.edit_compact():
		return _open_compact()
	_compact = false
	_root.visible = true
	_rec_bar.visible = false
	director.edit_begin()
	visible = true
	shot_i = clampi(shot_i, 0, maxi(director.shots.size() - 1, 0))
	playhead = 0.0
	_saved = {"mouse": Input.mouse_mode}
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_all()
	_say("Editing %s. Hold the right mouse button over the view to fly." % director.library_path.get_file())
	return status


## Compact: the take bar only (the view stays the game's).
func _open_compact() -> String:
	_compact = true
	visible = true
	_root.visible = false
	_rec_bar.visible = true
	shot_i = clampi(shot_i, 0, maxi(director.shots.size() - 1, 0))
	director.compact_begin()
	_say("Take bar: %s, shot %s from %.2f s. Fly as usual." % [director.library_path.get_file(),
		director.shots[shot_i] if not director.shots.is_empty() else "(new)", playhead])
	return status


func close() -> String:
	if takes.busy():
		takes.finish(true)
	if director.playing:
		director.stop()
	visible = false
	if _path:
		_path.visible = false
	if not _compact:
		director.end_pose()
		director.edit_end()
	else:
		director.compact_end()
	_compact = false
	_flying = false
	_rec_bar.visible = false
	_root.visible = true
	return "Shot editor closed"


## A new, empty sequence file (res://cinematics/sequence_N.tres).
func new_sequence() -> String:
	DirAccess.make_dir_recursive_absolute(CinemaDirector.SEQ_DIR)
	var n := 1
	while FileAccess.file_exists(CinemaDirector.SEQ_DIR.path_join("sequence_%d.tres" % n)):
		n += 1
	var path := CinemaDirector.SEQ_DIR.path_join("sequence_%d.tres" % n)
	var lib := AnimationLibrary.new()
	ResourceSaver.save(lib, path)
	director.use_library(load(path) as AnimationLibrary, path)
	shot_i = 0
	playhead = 0.0
	_undo.clear()
	_redo.clear()
	_refresh_all()
	return "New sequence %s" % path.get_file()


func _shot() -> Animation:
	return director.shot(shot_i)


func _say(s: String) -> void:
	status = s
	if _status_label:
		_status_label.text = s


func _save(what: String) -> void:
	director.save()
	_say(what)
	_refresh_details()
	timeline.queue_redraw()
	rebuild_path()


func _process(_delta: float) -> void:
	if not visible:
		return
	_update_rec_bar()
	_update_path()
	if _flying and director.flies_camera() and not director.playing:
		director.fly(_delta)
	guides.visible = _root.visible and not _compact
	if _compact or not _root.visible:
		return
	if director.playing:
		playhead = director.shot_time
		if shot_i != director.shot_index:
			shot_i = director.shot_index
			_refresh_tabs()
	_time_label.text = "%05.2f / %05.2f s" % [playhead, _shot().length if _shot() else 0.0]
	_play_btn.queue_redraw()
	_play_all_btn.queue_redraw()
	if curves.visible:
		curves.queue_redraw()
	else:
		timeline.queue_redraw()


# --------------------------------------------------------------------- input

func _over_panel(p: Vector2) -> bool:
	return _root.get_global_rect().has_point(p) or (_event_menu.visible)


func _input(ev: InputEvent) -> void:
	if not visible or director.input_blocked():
		return
	if _flying and director.flies_camera() and ev is InputEventMouseMotion:
		director.fly_input(ev)
		get_viewport().set_input_as_handled()
		return
	if takes.busy() or _compact:
		# Recording (or the seat's take bar): the flight keys are yours; F8,
		# Escape and Enter stop the take (F8 again closes the bar).
		if ev is InputEventKey and ev.pressed and not ev.echo:
			var kc := (ev as InputEventKey).keycode
			if takes.busy() and kc in [KEY_F8, KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
				stop_take(kc == KEY_ESCAPE and takes.state == "countdown")
				get_viewport().set_input_as_handled()
		return
	# Unreal's viewport flight: hold the right button over the view.
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and not _over_panel(mb.position) and not director.playing:
				_flying = true
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				get_viewport().set_input_as_handled()
			elif not mb.pressed and _flying:
				_flying = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not _over_panel(mb.position):
			get_viewport().set_input_as_handled() # the view doesn't grab the mouse while editing
		return
	if not (ev is InputEventKey and ev.pressed):
		return
	var k := ev as InputEventKey
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return # typing a number in the details
	if director.playing:
		if k.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F8, KEY_ESCAPE]:
			stop()
			get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and not _flying:
		if _ctrl_key(k):
			get_viewport().set_input_as_handled()
		return
	if _key(k):
		get_viewport().set_input_as_handled()


func _ctrl_key(k: InputEventKey) -> bool:
	match k.keycode:
		KEY_Z:
			if k.shift_pressed:
				redo()
			else:
				undo()
		KEY_Y: redo()
		KEY_C: copy_selection()
		KEY_V: paste()
		KEY_X:
			copy_selection()
			delete_selection()
		KEY_A: select_all()
		_:
			return false
	return true


## The editor's keys; false = not ours (the flight keys pass through).
func _key(k: InputEventKey) -> bool:
	var step := FINE if k.shift_pressed else STEP
	if k.keycode == KEY_F and curves.visible and not _flying:
		curves.fit_values()
		return true
	match k.keycode:
		KEY_K: key_camera()
		KEY_R: focus_centre()
		KEY_MINUS: _fov(-5.0)
		KEY_EQUAL: _fov(5.0)
		KEY_COMMA: seek(playhead - step)
		KEY_PERIOD: seek(playhead + step)
		KEY_LEFT:
			if _flying:
				return false
			seek(playhead - FINE)
		KEY_RIGHT:
			if _flying:
				return false
			seek(playhead + FINE)
		KEY_HOME: seek(0.0)
		KEY_END: seek(_shot().length if _shot() else 0.0)
		KEY_DELETE:
			if timeline.selected.size() > 1:
				delete_selection()
			elif timeline.sel_row > 0:
				delete_row_keys(rows[timeline.sel_row]["id"], timeline.sel_time)
			else:
				delete_keys()
		KEY_SPACE:
			if _flying:
				return false # flying up
			preview(k.shift_pressed)
		KEY_ENTER, KEY_KP_ENTER: preview(k.shift_pressed)
		KEY_PAGEUP: pick_shot(shot_i - 1)
		KEY_PAGEDOWN: pick_shot(shot_i + 1)
		KEY_INSERT: new_shot()
		KEY_F8: close()
		_:
			for x in director.extra_keys():
				if x["key"] == k.keycode:
					(x["call"] as Callable).call(self)
					return true
			return false
	return true


# ------------------------------------------------------------------- editing

## Body-frame pose of the camera now.
func _cam_local(b: Node3D) -> Transform3D:
	return b.global_transform.affine_inverse() * director.camera().global_transform


## A new shot after the current one; `with_cam`: its first camera key from the view.
func new_shot(with_cam := true) -> String:
	var b := director.new_shot_frame()
	_undo_push("New shot")
	var a := Animation.new()
	a.set_meta("body", director.frame_name_of(b))
	var nm := _shot_name(shot_i + 1 if not director.shots.is_empty() else 0)
	director.library.add_animation(nm, a)
	director.refresh_shots()
	shot_i = director.shots.find(nm)
	playhead = 0.0
	if with_cam:
		_key_cam(a)
	_refresh_all()
	_save("New shot %s on %s" % [nm, b.name if director.frame_name_of(b) != "" else "the world"])
	return status


## A name that sorts at `index` (after the shot before it): "NNN_shot".
func _shot_name(index: int) -> StringName:
	# Numbered in steps of 10 so a new shot fits between two.
	var names := director.shots.duplicate()
	var lo := 0
	if index > 0 and index - 1 < names.size():
		lo = String(names[index - 1]).get_slice("_", 0).to_int()
	var hi := lo + 20
	if index < names.size():
		hi = String(names[index]).get_slice("_", 0).to_int()
	var n := (lo + hi) / 2
	if n == lo or n == hi:
		_renumber()
		return _shot_name(index)
	return StringName("%03d_shot" % n)


func _renumber() -> void:
	var lib := director.library
	var i := 1
	for nm in director.shots:
		var s := String(nm)
		var rest := s.substr(s.find("_") + 1) if s.contains("_") else s
		var nn := StringName("%03d_%s" % [i * 10, rest])
		if nn != nm:
			lib.rename_animation(nm, nn)
		i += 1
	director.refresh_shots()


func key_camera() -> void:
	var a := _shot()
	if a == null:
		new_shot()
		return
	_undo_push("Key camera")
	_key_cam(a)
	_select("cam", playhead)
	_save("Camera keyed at %.2f s" % playhead)


func _key_cam(a: Animation) -> void:
	var b := director.shot_body(a)
	var xf := _cam_local(b)
	CinemaDirector.set_key(a, "cam_pos", playhead, xf.origin)
	CinemaDirector.set_key(a, "cam_rot", playhead, xf.basis.orthonormalized().get_rotation_quaternion())
	CinemaDirector.set_key(a, "cam_fov", playhead, director.camera().fov)
	if focus > 0.0 or CinemaDirector.track_of(a, "cam_focus", false) != -1:
		CinemaDirector.set_key(a, "cam_focus", playhead, focus)


## The + of a track (or a double-click on its row): a key at the playhead from
## what the view shows now. `at`: where to open the Events menu (screen).
func key_row(id: String, at := Vector2.ZERO) -> void:
	var a := _shot()
	if a == null:
		if id == "cam":
			new_shot()
		return
	if id == "events":
		_event_menu.position = Vector2i(at)
		_event_menu.popup()
		return
	if id == "look":
		_look_menu.position = Vector2i(at)
		_look_menu.popup()
		return
	if id == "mode":
		_mode_menu.position = Vector2i(at)
		_mode_menu.popup()
		return
	if id in ["oyaw", "opitch", "odist", "dolly"] and director.aim_local(director.shot_body(a)) == Vector3.INF:
		_say("Orbit and dolly zoom need a target: key the Look at track first (a point or a target)")
		return
	_undo_push("Key " + rows[_row_index(id)]["name"])
	match id:
		"cam":
			var xf := _cam_local(director.shot_body(a))
			CinemaDirector.set_key(a, "cam_pos", playhead, xf.origin)
			CinemaDirector.set_key(a, "cam_rot", playhead, xf.basis.orthonormalized().get_rotation_quaternion())
		"fov":
			CinemaDirector.set_key(a, "cam_fov", playhead, director.camera().fov)
		"focus":
			CinemaDirector.set_key(a, "cam_focus", playhead, focus)
		"oyaw", "opitch", "odist":
			_key_orbit(a, [rows[_row_index(id)]["props"][0]])
		"dolly":
			var b := director.shot_body(a)
			var cam := director.camera()
			var d: float = cam.global_position.distance_to(b.to_global(director.aim_local(b)))
			CinemaDirector.set_key(a, "dolly_width", playhead, CinemaDirector.view_width(cam.fov, d, director._aspect()))
		_:
			if not director.key_row(self, a, id):
				# A float row: its value now (or its default) at the playhead.
				var prop: String = rows[_row_index(id)]["props"][0]
				var v: float = director.get(prop) if director.has_track(a, prop) else director.key_defaults().get(prop, 0.0)
				CinemaDirector.set_key(a, prop, playhead, v)
	_select(id, playhead)
	_save("%s keyed at %.2f s" % [rows[_row_index(id)]["name"], playhead])


## Orbit keys from the view: where the camera is now round the target.
func _key_orbit(a: Animation, props: Array) -> void:
	var b := director.shot_body(a)
	var target := director.aim_local(b)
	var o := CinemaDirector.orbit_from(target, _cam_local(b).origin, director.local_up(target))
	# The angle carries on from the key before (no jump at +-180 degrees).
	var prev: Variant = CinemaDirector.sample(a, "orbit_yaw", maxf(playhead - 0.001, 0.0)) if director.has_track(a, "orbit_yaw") else null
	if prev != null:
		o.x += 360.0 * roundf((float(prev) - o.x) / 360.0)
	var vals := {"orbit_yaw": o.x, "orbit_pitch": o.y, "orbit_dist": o.z}
	for p in props:
		CinemaDirector.set_key(a, p, playhead, vals[p])


## The Camera mode track's +: free, or orbit (its angle, height and distance
## keyed from the view).
func key_mode(item: int) -> String:
	var a := _shot()
	if a == null:
		return "No shot"
	var b := director.shot_body(a)
	if item == CinemaDirector.CAM_ORBIT and director.aim_local(b) == Vector3.INF:
		_say("Orbit needs a target: key the Look at track first (a point or a target)")
		return status
	_undo_push("Key camera mode")
	CinemaDirector.set_key(a, "cam_mode", playhead, item)
	if item == CinemaDirector.CAM_ORBIT:
		_key_orbit(a, ["orbit_yaw", "orbit_pitch", "orbit_dist"])
	_select("mode", playhead)
	_save("Camera %s from %.2f s" % ["free" if item == 0 else "orbiting", playhead])
	seek(playhead)
	return status


## The shot's blend in (from the shot before; the first shot: a dip from black
## or white at the start).
func set_blend(kind: String, time: float) -> String:
	var a := _shot()
	if a == null:
		return "No shot"
	_undo_push("Blend")
	if kind == "cut":
		a.remove_meta("blend_in")
	else:
		a.set_meta("blend_in", {"kind": kind, "time": time})
	_save("Blend into %s: %s%s" % [director.shots[shot_i], kind, "" if kind == "cut" else " %.1f s" % time])
	return status


func _row_index(id: String) -> int:
	for r in rows.size():
		if rows[r]["id"] == id:
			return r
	return -1


func _row_props(id: String) -> Array:
	return rows[_row_index(id)]["props"]


func add_event(method: String, args: Array = []) -> String:
	var a := _shot()
	if a == null:
		return "No shot"
	_undo_push("Event")
	CinemaDirector.add_event(a, playhead, method, args)
	_select("events", playhead)
	_save("Event %s at %.2f s" % [method, playhead])
	return status


func _on_event_picked(id: int) -> void:
	var ev := director.events()
	if id < ev.size():
		add_event(ev[id][1], ev[id][2])


## The Look at track's +: where the camera looks from the playhead on.
func key_look(item: int) -> String:
	var a := _shot()
	if a == null:
		return "No shot"
	var b := director.shot_body(a)
	var items := director.look_items()
	if item < 0 or item >= items.size():
		return "No such look-at"
	var target: int = items[item][1]
	var point: Vector3 = director.look_point if director.has_track(a, "look_point") else Vector3.ZERO
	if target == CinemaDirector.LOOK_POINT:
		var hit := director.focus_hit()
		if hit == Vector3.INF:
			_say("Nothing in the middle of the screen to look at")
			return status
		point = b.to_local(hit)
	_undo_push("Key look-at")
	CinemaDirector.set_key(a, "look_target", playhead, target)
	CinemaDirector.set_key(a, "look_point", playhead, point)
	_select("look", playhead)
	_save("Look at %s from %.2f s" % ["the point %s" % _v3(point) if target == CinemaDirector.LOOK_POINT else director.target_name(target), playhead])
	seek(playhead)
	return status


static func _v3(v: Vector3) -> String:
	return "(%.0f, %.0f, %.0f)" % [v.x, v.y, v.z]


## Every key at the playhead, every track.
func delete_keys() -> void:
	var a := _shot()
	if a == null:
		return
	_undo_push("Delete keys")
	var n := CinemaDirector.remove_keys_at(a, playhead)
	timeline.sel_row = -1
	_save("Removed %d keys at %.2f s" % [n, playhead])


## One track's keys at `t` (a timeline row: e.g. both camera tracks).
func delete_row_keys(id: String, t: float) -> void:
	var a := _shot()
	if a == null:
		return
	_undo_push("Delete key")
	_remove_row_keys(a, id, t)
	_tidy(a)
	timeline.sel_row = -1
	_save("Deleted %s key at %.2f s" % [rows[_row_index(id)]["name"], t])
	seek(playhead)


func _remove_row_keys(a: Animation, id: String, t: float) -> void:
	for i in _row_tracks(a, id):
		var k := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
		if k != -1:
			if CinemaDirector.is_bezier(a, i):
				CinemaDirector.manual_handles(a).erase(CinemaDirector.handle_key(CinemaDirector.prop_of(a, i), t))
			a.track_remove_key(i, k)


## Empty tracks go, bezier tangents follow their keys, the length fits.
func _tidy(a: Animation) -> void:
	for i in range(a.get_track_count() - 1, -1, -1):
		if a.track_get_key_count(i) == 0:
			a.remove_track(i)
		elif CinemaDirector.is_bezier(a, i):
			CinemaDirector.smooth_bezier(a, i)
	CinemaDirector.fit_length(a)


## Every selected key (all rows).
func delete_selection() -> void:
	var a := _shot()
	if a == null or timeline.selected.is_empty():
		return
	_undo_push("Delete keys")
	var n := timeline.selected.size()
	for sk in timeline.selected:
		_remove_row_keys(a, rows[sk[0]]["id"], sk[1])
	_tidy(a)
	timeline.sel_row = -1
	_save("Deleted %d keys" % n)
	seek(playhead)


## Moves one track's keys from `from` to `to`.
func move_row_keys(id: String, from: float, to: float) -> void:
	move_keys([[_row_index(id), from]], to - from)


## Moves keys ([row, time] pairs) by `delta` seconds; a key dropped on an
## unselected one replaces it.
func move_keys(sel: Array, delta: float) -> void:
	var a := _shot()
	if a == null or sel.is_empty() or absf(delta) < 0.0001:
		return
	_undo_push("Move keys")
	var order := sel.duplicate(true)
	order.sort_custom(func(x, y): return x[1] > y[1] if delta > 0.0 else x[1] < y[1])
	var moved := []
	for sk in order:
		var r: int = sk[0]
		var from: float = sk[1]
		var to := maxf(0.0, from + delta)
		for i in _row_tracks(a, rows[r]["id"]):
			var k := a.track_find_key(i, from, Animation.FIND_MODE_APPROX)
			if k == -1:
				continue
			var other := a.track_find_key(i, to, Animation.FIND_MODE_APPROX)
			if other != -1 and other != k:
				a.track_remove_key(i, other) # dropped on another key: it replaces it
				k = a.track_find_key(i, from, Animation.FIND_MODE_APPROX)
			if CinemaDirector.is_bezier(a, i):
				CinemaDirector.move_manual(a, CinemaDirector.prop_of(a, i), from, to)
			a.track_set_key_time(i, k, to)
		moved.append([r, to])
	_tidy(a)
	timeline.selected = moved
	timeline.sel_row = moved[-1][0]
	timeline.sel_time = moved[-1][1]
	_save("Moved %d key%s by %+.2f s" % [moved.size(), "" if moved.size() == 1 else "s", delta])
	seek(playhead)


func select_all() -> void:
	var a := _shot()
	if a == null:
		return
	timeline.selected.clear()
	for r in range(1, rows.size()):
		for t in timeline.row_times(a, r):
			timeline.selected.append([r, t])
	if timeline.selected.is_empty():
		timeline.sel_row = -1
	else:
		timeline.sel_row = timeline.selected[-1][0]
		timeline.sel_time = timeline.selected[-1][1]
	selection_changed()
	_say("%d keys selected" % timeline.selected.size())


# ------------------------------------------------------------ copy and paste

func copy_selection() -> String:
	var a := _shot()
	if a == null or timeline.selected.is_empty():
		_say("Nothing selected to copy")
		return status
	var t0 := INF
	for sk in timeline.selected:
		t0 = minf(t0, sk[1])
	clipboard = []
	for sk in timeline.selected:
		var r: int = sk[0]
		var t: float = sk[1]
		var keys := []
		for i in _row_tracks(a, rows[r]["id"]):
			var k := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
			if k == -1:
				continue
			var e := {"path": String(a.track_get_path(i)), "type": a.track_get_type(i),
				"value": CinemaDirector.key_value(a, i, k)}
			if a.track_get_type(i) == Animation.TYPE_METHOD:
				e["value"] = (e["value"] as Dictionary).duplicate(true)
			elif CinemaDirector.is_bezier(a, i):
				e["in"] = a.bezier_track_get_key_in_handle(i, k)
				e["out"] = a.bezier_track_get_key_out_handle(i, k)
				e["manual"] = CinemaDirector.manual_handles(a).has(CinemaDirector.handle_key(CinemaDirector.prop_of(a, i), t))
			else:
				e["trans"] = a.track_get_key_transition(i, k)
			keys.append(e)
		clipboard.append({"row": r, "dt": t - t0, "keys": keys})
	_say("Copied %d keys (Ctrl+V pastes them at the playhead, any shot)" % clipboard.size())
	return status


## The copied keys at the playhead, same tracks, same spacing.
func paste() -> String:
	var a := _shot()
	if a == null or clipboard.is_empty():
		_say("Nothing to paste")
		return status
	_undo_push("Paste")
	var pasted := []
	for c in clipboard:
		var t: float = playhead + c["dt"]
		for e in c["keys"]:
			if e["type"] == Animation.TYPE_METHOD:
				CinemaDirector.add_event(a, t, String(e["value"]["method"]), e["value"].get("args", []))
				continue
			var prop := String(e["path"]).trim_prefix(".:")
			CinemaDirector.set_key(a, prop, t, e["value"])
			var i := CinemaDirector.track_of(a, prop, false)
			var k := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
			if CinemaDirector.is_bezier(a, i):
				if e.get("manual", false):
					a.bezier_track_set_key_in_handle(i, k, e["in"])
					a.bezier_track_set_key_out_handle(i, k, e["out"])
					CinemaDirector.manual_handles(a)[CinemaDirector.handle_key(prop, t)] = true
			elif e.has("trans"):
				a.track_set_key_transition(i, k, e["trans"])
		pasted.append([c["row"], t])
	_tidy(a)
	timeline.selected = pasted
	timeline.sel_row = pasted[-1][0]
	timeline.sel_time = pasted[-1][1]
	_save("Pasted %d keys at %.2f s" % [pasted.size(), playhead])
	seek(playhead)
	return status


# --------------------------------------------------------------- undo / redo

## A copy of a shot with its own takes / handle lists.
static func _clone(a: Animation) -> Animation:
	var c := a.duplicate(true) as Animation
	for m in a.get_meta_list():
		var v: Variant = a.get_meta(m)
		c.set_meta(m, v.duplicate(true) if v is Array or v is Dictionary else v)
	return c


func _snapshot(label: String) -> Dictionary:
	var shots := {}
	for n in director.library.get_animation_list():
		shots[n] = _clone(director.library.get_animation(n))
	return {"label": label, "shots": shots, "shot_i": shot_i, "path": director.library_path}


## Call before every change (100 steps back, this session).
func _undo_push(label: String) -> void:
	if director.library == null:
		return
	_undo.append(_snapshot(label))
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()


func undo() -> String:
	return _step(_undo, _redo, "Undid")


func redo() -> String:
	return _step(_redo, _undo, "Redid")


func _step(from: Array, to: Array, verb: String) -> String:
	if from.is_empty() or from[-1]["path"] != director.library_path:
		_say("Nothing to " + ("undo" if verb == "Undid" else "redo"))
		return status
	var snap: Dictionary = from.pop_back()
	to.append(_snapshot(snap["label"]))
	var lib := director.library
	director.player.stop()
	for n in lib.get_animation_list():
		lib.remove_animation(n)
	for n in snap["shots"]:
		lib.add_animation(n, snap["shots"][n])
	director.refresh_shots()
	shot_i = clampi(snap["shot_i"], 0, maxi(director.shots.size() - 1, 0))
	director.save()
	_refresh_all()
	if _shot():
		seek(playhead)
	_say("%s: %s" % [verb, snap["label"]])
	return status


# ----------------------------------------------------------- curve editor

func toggle_curves() -> void:
	var on := not curves.visible
	if on:
		var r := timeline.sel_row
		var p := ""
		if r > 0:
			var props: Array = rows[r]["props"]
			if props.size() == 1 and director.get(props[0]) is float:
				p = props[0]
		if p == "":
			var a := _shot()
			for fr in curves.float_rows():
				if a and CinemaDirector.track_of(a, fr["props"][0], false) != -1:
					p = fr["props"][0]
					break
		curves.custom_minimum_size = Vector2(400, timeline.size.y)
		curves.show_prop(p if p != "" else "cam_fov")
		if r > 0 and p != "":
			curves.sel_t = timeline.sel_time
	curves.visible = on
	timeline.visible = not on
	_curves_btn.set_pressed_no_signal(on)
	_say("Curve editor: drag keys and handles; double-click adds; F fits" if on else "Track view")


func delete_curve_key(prop: String, t: float) -> void:
	var a := _shot()
	var i := CinemaDirector.track_of(a, prop, false)
	var k := a.track_find_key(i, t, Animation.FIND_MODE_APPROX) if i != -1 else -1
	if k == -1:
		return
	_undo_push("Delete curve key")
	CinemaDirector.manual_handles(a).erase(CinemaDirector.handle_key(prop, t))
	a.track_remove_key(i, k)
	_tidy(a)
	timeline.sel_row = -1
	_save("Deleted key at %.2f s" % t)
	seek(playhead)


func add_curve_key(prop: String, t: float, v: float) -> void:
	var a := _shot()
	if a == null:
		return
	_undo_push("Add curve key")
	CinemaDirector.set_key(a, prop, t, v)
	_save("Key at %.2f s: %.2f" % [t, v])
	seek(playhead)


## While a curve key or handle is dragged: the view follows (no save yet).
func curve_live() -> void:
	var a := _shot()
	if a:
		CinemaDirector.fit_length(a)
		director.pose(shot_i, minf(playhead, a.length))
	_refresh_details()
	rebuild_path()


## A curve drag ended: saved.
func curve_edited() -> void:
	director.save()
	_refresh_details()
	seek(playhead)


# --------------------------------------------------------------------- takes

func start_take(src: String) -> String:
	if src == "":
		_say("No such take")
		return status
	if director.playing:
		director.stop()
	var msg := takes.begin(src)
	_say(msg)
	if takes.busy():
		if src == "camera":
			_root.visible = false
			_flying = true
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_rec_bar.visible = true
	return status


func stop_take(cancel := false) -> String:
	var msg := takes.finish(cancel)
	_flying = false
	if not _compact:
		_rec_bar.visible = false
		_root.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_refresh_all()
		seek(takes.start)
	else:
		playhead = takes.start
	_say(msg)
	return status


## Picks take `i` of the shot: its keys go back on the tracks.
func use_take(i: int) -> void:
	var a := _shot()
	if a == null or i < 0 or i >= CinemaTakes.takes(a).size():
		return
	_undo_push("Use take")
	CinemaTakes.apply(a, i)
	_save("Using %s" % CinemaTakes.takes(a)[i]["name"])
	_refresh_tabs()
	seek(playhead)


func _update_rec_bar() -> void:
	if not _rec_bar.visible:
		return
	var busy := takes.busy()
	for b in _rec_sources:
		b.visible = _compact and not busy
	_rec_stop.visible = busy
	if takes.state == "countdown":
		_rec_label.text = "  Recording a %s take in %d…" % [takes.source, ceili(takes.countdown)]
		_rec_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
	elif takes.state == "recording":
		var blink := int(Time.get_ticks_msec() / 500) % 2 == 0
		_rec_label.text = "%s REC  %s  %05.2f s  (shot %.2f s)" % ["●" if blink else "  ", takes.source,
			takes.elapsed, takes.start + takes.elapsed]
		_rec_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.25))
	else:
		var nm := String(director.shots[shot_i]) if not director.shots.is_empty() else "a new shot"
		_rec_label.text = "TAKE RECORDER  %s from %.2f s   F8 closes" % [nm, playhead]
		_rec_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))


func _row_tracks(a: Animation, id: String) -> Array[int]:
	var out: Array[int] = []
	if id == "events":
		var i := a.find_track(NodePath("."), Animation.TYPE_METHOD)
		if i != -1:
			out.append(i)
		return out
	for prop: String in _row_props(id):
		var i := CinemaDirector.track_of(a, prop, false)
		if i != -1:
			out.append(i)
	return out


func delete_shot() -> String:
	var a := _shot()
	if a == null:
		return "No shot"
	var nm := director.shots[shot_i]
	director.library.remove_animation(nm)
	director.refresh_shots()
	shot_i = clampi(shot_i, 0, maxi(director.shots.size() - 1, 0))
	_refresh_all()
	_save("Deleted shot %s" % nm)
	return status


func pick_shot(i: int) -> void:
	if director.shots.is_empty() or takes.busy():
		return
	if director.playing:
		director.stop()
	shot_i = clampi(i, 0, director.shots.size() - 1)
	timeline.sel_row = -1
	_refresh_tabs()
	timeline.fit(_shot().length)
	seek(0.0)
	rebuild_path()


## Moves the playhead and shows that moment from the camera.
func seek(t: float) -> void:
	var a := _shot()
	if a == null:
		return
	if _compact:
		playhead = maxf(t, 0.0)
		return
	playhead = clampf(t, 0.0, a.length + 30.0)
	director.pose(shot_i, minf(playhead, a.length))
	focus = director.cam_focus
	timeline.queue_redraw()
	if curves.visible:
		curves.queue_redraw()


## The ruler: like seek(), and stops a preview first.
func scrub(t: float) -> void:
	if director.playing:
		director.stop()
	seek(maxf(t, 0.0))


func _fov(d: float) -> void:
	var cam := director.camera()
	cam.fov = clampf(cam.fov + d, 10.0, 120.0)
	_say("Field of view %.0f (K or the track's + to key it)" % cam.fov)


## Focus distance to the ground at the middle of the screen (the body's
## terrain, marched), or off when it was on.
func focus_centre() -> void:
	if focus > 0.0:
		focus = 0.0
		director._set_focus(0.0)
		_say("Focus off (key it on the Focus track)")
		return
	var p := director.focus_hit()
	if p == Vector3.INF:
		_say("Nothing in the middle of the screen")
		return
	var hit := p.distance_to(director.camera().global_position)
	focus = hit
	director._set_focus(focus)
	_say("Focus %.0f m (key it on the Focus track)" % focus)


func preview(whole: bool) -> void:
	if _shot() == null:
		return
	if director.playing:
		stop()
		return
	director.keep_editor = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var err := director.play(shot_i, not whole)
	_say(err if err != "" else ("Playing the sequence from here" if whole else "Playing the shot"))


func stop() -> void:
	var t := playhead
	director.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	seek(t)
	_say("Stopped")


func _key_step(dir: int) -> void:
	var a := _shot()
	if a == null:
		return
	var best := -1.0
	for r in range(1, rows.size()):
		for t in timeline.row_times(a, r):
			if dir > 0 and t > playhead + 0.001 and (best < 0.0 or t < best):
				best = t
			if dir < 0 and t < playhead - 0.001 and (best < 0.0 or t > best):
				best = t
	if best >= 0.0:
		seek(best)


# ---------------------------------------------------------------- selection

func _select(id: String, t: float) -> void:
	timeline.select_only(_row_index(id), t)
	timeline.show_row(_row_index(id))
	selection_changed()


func selection_changed() -> void:
	_refresh_details()
	timeline.queue_redraw()


func _refresh_details() -> void:
	_syncing = true
	var a := _shot()
	var r := timeline.sel_row
	var on := a != null and r > 0
	var id: String = rows[r]["id"] if on else ""
	_sel_time.editable = on
	_sel_delete.disabled = not on
	_sel_curve.disabled = not on or id == "events"
	_sel_value.visible = false
	_sel_ease.disabled = not on or id == "events"
	if not on:
		_sel_label.text = "No key selected: click a key on the timeline (Shift-click or drag a box for more)"
		_syncing = false
		return
	_sel_time.value = timeline.sel_time
	var props: Array = _row_props(id)
	var text: String = rows[r]["name"]
	if timeline.selected.size() > 1:
		text = "%d keys selected · last: %s" % [timeline.selected.size(), text]
	if id == "events":
		var i := a.find_track(NodePath("."), Animation.TYPE_METHOD)
		var names := []
		if i != -1:
			for k in a.track_get_key_count(i):
				if absf(a.track_get_key_time(i, k) - timeline.sel_time) < 0.001:
					var e: Dictionary = a.track_get_key_value(i, k)
					names.append("%s(%s)" % [e["method"], ", ".join(e.get("args", []).map(func(x): return str(x)))])
		text += ": " + ", ".join(names)
	elif id == "mode":
		var mv: Variant = CinemaDirector.sample(a, "cam_mode", timeline.sel_time)
		text += ": " + ("orbit round the look-at target" if mv != null and int(mv) == CinemaDirector.CAM_ORBIT else "free (the keyed camera)")
		text += "  (its + switches)"
	elif props.size() == 1:
		var i := CinemaDirector.track_of(a, props[0], false)
		var k := a.track_find_key(i, timeline.sel_time, Animation.FIND_MODE_APPROX) if i != -1 else -1
		if k != -1:
			_sel_value.visible = true
			var ranges := {"orbit_yaw": [-36000.0, 36000.0, 0.5], "orbit_pitch": [-89.0, 89.0, 0.5],
				"orbit_dist": [0.5, 50000.0, 0.5], "dolly_width": [0.0, 20000.0, 0.1]}
			var rg: Array = director.prop_info(props[0]).get("range", ranges.get(props[0], [0.0, 1.0, 0.01]))
			_sel_value.min_value = rg[0]
			_sel_value.max_value = rg[1]
			_sel_value.step = rg[2]
			_sel_value.value = CinemaDirector.key_value(a, i, k)
	elif id == "look":
		var v: Variant = CinemaDirector.sample(a, "look_target", timeline.sel_time)
		var target: int = int(v) if v != null else 0
		text += ": " + ("a point" if target == CinemaDirector.LOOK_POINT else "off (the keyed turn)" if target == CinemaDirector.LOOK_NONE else director.target_name(target))
		if target == CinemaDirector.LOOK_POINT:
			text += " " + _v3(CinemaDirector.sample(a, "look_point", timeline.sel_time))
		text += "  (its + sets it from the view)"
	else:
		text += "  (pose from the view: fly there and press its +)"
	var first := CinemaDirector.track_of(a, props[0], false) if not props.is_empty() else -1
	var bez := first != -1 and CinemaDirector.is_bezier(a, first)
	_sel_curve.visible = not bez
	if first != -1 and not bez:
		_sel_curve.select([Animation.INTERPOLATION_NEAREST, Animation.INTERPOLATION_LINEAR, Animation.INTERPOLATION_CUBIC].find(a.track_get_interpolation_type(first)))
	# Ease: how the track leaves this key.
	_sel_ease.clear()
	var names: Array = CinemaDirector.EASES_BEZIER if bez else CinemaDirector.EASES_VALUE.keys()
	for e in names:
		_sel_ease.add_item(e)
	if first != -1:
		var k := a.track_find_key(first, timeline.sel_time, Animation.FIND_MODE_APPROX)
		var now := CinemaDirector.ease_of(a, first, k) if k != -1 else ""
		if now == "":
			_sel_ease.add_item("(shaped)")
			_sel_ease.select(_sel_ease.item_count - 1)
		else:
			_sel_ease.select(names.find(now))
	_sel_label.text = text
	_syncing = false


func _on_sel_time(v: float) -> void:
	if _syncing or timeline.sel_row <= 0:
		return
	move_row_keys(rows[timeline.sel_row]["id"], timeline.sel_time, maxf(v, 0.0))


func _on_sel_value(v: float) -> void:
	if _syncing or timeline.sel_row <= 0:
		return
	var a := _shot()
	var props := _row_props(rows[timeline.sel_row]["id"])
	_undo_push("Key value")
	CinemaDirector.set_key(a, props[0], timeline.sel_time, v)
	director.save()
	seek(playhead)


func _on_sel_curve(idx: int) -> void:
	if _syncing or timeline.sel_row <= 0:
		return
	var a := _shot()
	var kind: int = [Animation.INTERPOLATION_NEAREST, Animation.INTERPOLATION_LINEAR, Animation.INTERPOLATION_CUBIC][idx]
	_undo_push("Track curve")
	for i in _row_tracks(a, rows[timeline.sel_row]["id"]):
		a.track_set_interpolation_type(i, kind)
	_save("Curve: %s" % _sel_curve.get_item_text(idx))
	seek(playhead)


## Ease preset on every selected key (all tracks of its row).
func set_ease(preset: String) -> String:
	var a := _shot()
	if a == null or timeline.selected.is_empty():
		return "No key selected"
	_undo_push("Ease")
	var n := 0
	for sk in timeline.selected:
		for i in _row_tracks(a, rows[sk[0]]["id"]):
			if a.track_get_type(i) == Animation.TYPE_METHOD:
				continue
			var bez := CinemaDirector.is_bezier(a, i)
			if bez != CinemaDirector.EASES_BEZIER.has(preset):
				continue # a preset of the other kind (value vs curve tracks)
			var k := a.track_find_key(i, sk[1], Animation.FIND_MODE_APPROX)
			if k != -1:
				CinemaDirector.set_ease(a, i, k, preset)
				n += 1
	_save("Ease %s on %d keys" % [preset, n])
	seek(playhead)
	return status


func _on_sel_ease(idx: int) -> void:
	if _syncing or timeline.sel_row <= 0:
		return
	var preset := _sel_ease.get_item_text(idx)
	if preset.begins_with("("):
		return
	set_ease(preset)


# ------------------------------------------------------- guides and the path

func _on_view_item(id: int) -> void:
	var vp := _view_menu.get_popup()
	var on := not vp.is_item_checked(id)
	vp.set_item_checked(id, on)
	set_view(id, on)


## View menu: 0 letterbox, 1 thirds, 2 safe frames, 3 camera path.
func set_view(id: int, on: bool) -> void:
	match id:
		0: guides.letterbox = on
		1: guides.thirds = on
		2: guides.safe = on
		3:
			show_path = on
			rebuild_path()
	_view_menu.get_popup().set_item_checked(id, on)
	guides.queue_redraw()


## The shot's camera path (a line, a cross per key), the director's path_props and the
## look-at points, in 3D in the shot's body frame; drawn over everything
## (no depth test). Made again after every change.
func rebuild_path() -> void:
	var a := _shot()
	if _path == null:
		_imesh = ImmediateMesh.new()
		_path = MeshInstance3D.new()
		_path.name = "CinemaPath"
		_path.mesh = _imesh
		_path.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		# (transparent: drawn after the opaque world, so nothing covers it)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.render_priority = 10
		_path.material_override = m
		_path.visible = false
		director.world_parent().add_child(_path)
	_imesh.clear_surfaces()
	if a == null or not show_path:
		return
	var b := director.shot_body(a)
	if b == null:
		return
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	var line := func(p: Vector3, q: Vector3, c: Color) -> void:
		pts.append(p)
		pts.append(q)
		cols.append(c)
		cols.append(c)
	var eye := _cam_local(b).origin
	var cross := func(p: Vector3, s: float, c: Color) -> void:
		for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			line.call(p - ax * s, p + ax * s, c)
	var size_at := func(p: Vector3) -> float:
		return clampf(p.distance_to(eye) * 0.012, 0.25, 60.0)
	var n := maxi(int(a.length * 15.0), 2)
	var prev := Vector3.INF
	var extra := director.path_props()
	var extra_prev := {}
	for i in n + 1:
		var t := a.length * i / n
		var p := director.path_point(a, t)
		if p != Vector3.INF and prev != Vector3.INF:
			line.call(prev, p, Color(0.35, 0.95, 0.45))
		prev = p
		for prop in extra:
			if not director.has_track(a, prop):
				continue
			var sp: Vector3 = CinemaDirector.sample(a, prop, t)
			if extra_prev.has(prop):
				line.call(extra_prev[prop], sp, extra[prop])
			extra_prev[prop] = sp
	for r in ["cam", "mode", "oyaw", "opitch", "odist"]:
		for t in timeline.row_times(a, _row_index(r)):
			var p := director.path_point(a, t)
			if p != Vector3.INF:
				cross.call(p, size_at.call(p), Color(1, 1, 1))
	for t in timeline.row_times(a, _row_index("look")):
		var lp: Variant = CinemaDirector.sample(a, "look_point", t)
		var lt: Variant = CinemaDirector.sample(a, "look_target", t)
		if lp != null and lt != null and int(lt) == CinemaDirector.LOOK_POINT:
			var s: float = size_at.call(lp) * 2.0
			cross.call(lp, s, Color(1.0, 0.4, 0.9))
			# a diamond round it, level with the ground
			var o := CinemaDirector.orbit_basis(lp)
			var ring := [o.x, o.z, -o.x, -o.z]
			for k in 4:
				line.call(lp + ring[k] * s, lp + ring[(k + 1) % 4] * s, Color(1.0, 0.4, 0.9))
	if pts.is_empty():
		return
	_imesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in pts.size():
		_imesh.surface_set_color(cols[i])
		_imesh.surface_add_vertex(pts[i])
	_imesh.surface_end()


func _update_path() -> void:
	if _path == null:
		return
	var a := _shot()
	var b := director.shot_body(a) if a else null
	_path.visible = visible and show_path and b != null and _root.visible and not director.playing and not takes.busy()
	if _path.visible:
		_path.global_transform = b.global_transform


# --------------------------------------------------------------------- panel

func _refresh_all() -> void:
	_refresh_sequences()
	_refresh_tabs()
	rebuild_path()
	if _shot():
		timeline.fit(_shot().length)
	timeline.sel_row = -1
	if curves.visible:
		curves.fit_values()
	_refresh_details()


func _refresh_sequences() -> void:
	_seq_list.clear()
	var files := CinemaDirector.sequence_files()
	if director.library_path != "" and not files.has(director.library_path):
		files.append(director.library_path)
	for f in files:
		_seq_list.add_item(f.get_file().get_basename())
		_seq_list.set_item_metadata(_seq_list.item_count - 1, f)
		if f == director.library_path:
			_seq_list.select(_seq_list.item_count - 1)
	_seq_list.add_separator()
	_seq_list.add_item("New sequence…")
	_seq_list.set_item_metadata(_seq_list.item_count - 1, "")


func _on_sequence_picked(idx: int) -> void:
	var path: String = _seq_list.get_item_metadata(idx)
	if path == "":
		_say(new_sequence())
	else:
		director.load_sequence(path)
		shot_i = 0
		playhead = 0.0
		_undo.clear()
		_redo.clear()
		_refresh_all()
		seek(0.0)
		_say("%s: %d shots, %.1f s" % [path.get_file(), director.shots.size(), director.length()])


func _refresh_tabs() -> void:
	for c in _shot_tabs.get_children():
		c.queue_free()
	var l := Label.new()
	l.text = "Shots"
	l.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_shot_tabs.add_child(l)
	var group := ButtonGroup.new()
	for i in director.shots.size():
		var b := Button.new()
		var a := director.shot(i)
		b.text = "%s  %.1fs" % [director.shots[i], a.length]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == shot_i
		b.focus_mode = Control.FOCUS_NONE
		var fname: String = a.get_meta("body", director.default_frame_name())
		b.tooltip_text = "Shot on %s" % (fname if fname != "" else "the world")
		_style_button(b, i == shot_i)
		b.pressed.connect(pick_shot.bind(i))
		_shot_tabs.add_child(b)
	_shot_tabs.add_child(_text_button("+ Shot from view", "New shot after this one, its first camera key from the view (Insert)", func(): new_shot()))
	_shot_tabs.add_child(_text_button("Delete shot", "Delete the selected shot", func(): delete_shot()))
	# The shot's takes: pick one to put its keys back on the tracks.
	var a := _shot()
	var list := CinemaTakes.takes(a)
	_takes_list = OptionButton.new()
	_takes_list.focus_mode = Control.FOCUS_NONE
	_takes_list.tooltip_text = "This shot's recorded takes: pick one to use its keys"
	_takes_list.add_theme_font_size_override("font_size", 13)
	if list.is_empty():
		_takes_list.add_item("No takes")
		_takes_list.disabled = true
	else:
		var active: int = a.get_meta("active_take", -1)
		for i in list.size():
			var tk: Dictionary = list[i]
			_takes_list.add_item("%s · %s · %.1f–%.1f s" % [tk["name"], tk["source"], tk["start"], tk["end"]])
		_takes_list.select(active if active >= 0 else list.size() - 1)
		_takes_list.item_selected.connect(use_take)
	_shot_tabs.add_child(_takes_list)
	# The shot's blend in.
	if a:
		var bl := CinemaDirector.blend_of(a)
		var bl_label := Label.new()
		bl_label.text = "  Blend in"
		bl_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		_shot_tabs.add_child(bl_label)
		var kinds := OptionButton.new()
		kinds.focus_mode = Control.FOCUS_NONE
		kinds.add_theme_font_size_override("font_size", 13)
		kinds.tooltip_text = "How this shot starts: a cut, a crossfade from the shot before (its last frame held), or a dip through black or white"
		for it in BLEND_ITEMS:
			kinds.add_item(it[0])
		kinds.select(BLEND_ITEMS.map(func(x): return x[1]).find(bl["kind"]))
		_shot_tabs.add_child(kinds)
		var secs := SpinBox.new()
		secs.min_value = 0.1
		secs.max_value = 5.0
		secs.step = 0.1
		secs.suffix = "s"
		secs.value = bl["time"]
		secs.editable = bl["kind"] != "cut"
		secs.custom_minimum_size.x = 70
		secs.tooltip_text = "The blend's length (a dip: half out of the shot before, half into this one)"
		_shot_tabs.add_child(secs)
		kinds.item_selected.connect(func(idx): set_blend(BLEND_ITEMS[idx][1], secs.value); _refresh_tabs())
		secs.value_changed.connect(func(v): set_blend(BLEND_ITEMS[kinds.selected][1], v))
	var total := Label.new()
	total.text = "   sequence %.1f s" % director.length()
	total.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_shot_tabs.add_child(total)


## The render queue panel for this sequence (cinema_render.gd).
func open_render() -> void:
	if render_panel == null:
		render_panel = CinemaRender.new()
		add_child(render_panel)
	render_panel.open_for(director.library_path, director.length())


func _style_button(b: Button, on := false) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.22, 0.22, 0.22) if not on else Color(0.30, 0.35, 0.62)
	n.set_corner_radius_all(3)
	n.content_margin_left = 8
	n.content_margin_right = 8
	n.content_margin_top = 3
	n.content_margin_bottom = 3
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = n.bg_color.lightened(0.12)
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = Color(0.30, 0.35, 0.62) if b.toggle_mode else n.bg_color.darkened(0.2)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("hover_pressed", p)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_font_size_override("font_size", 13)


func _text_button(text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	_style_button(b)
	b.pressed.connect(cb)
	return b


## A toolbar button with a drawn icon (no icon font needed).
func _icon_button(kind: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(30, 26)
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	_style_button(b)
	b.pressed.connect(cb)
	b.draw.connect(func(): _draw_icon(b, kind))
	return b


func _draw_icon(b: Button, kind: String) -> void:
	var c := b.size * 0.5
	var col := Color(0.88, 0.88, 0.88)
	if kind == "rec":
		b.draw_circle(c, 6.0, Color(0.92, 0.22, 0.2) if not takes.busy() else Color(1.0, 0.45, 0.35))
		return
	if kind == "undo" or kind == "redo":
		b.draw_arc(c + Vector2(0, 3), 6.0, PI * 1.05, PI * 1.95, 10, col, 2.0)
		var tip := c + Vector2(-6.0 if kind == "undo" else 6.0, 3)
		b.draw_colored_polygon(PackedVector2Array([tip + Vector2(-4, -1), tip + Vector2(4, -1), tip + Vector2(0, 4)]), col)
		return
	var tri := func(at: Vector2, right: bool, s: float, color: Color) -> void:
		var d := 1.0 if right else -1.0
		b.draw_colored_polygon(PackedVector2Array([at + Vector2(-d * s * 0.6, -s), at + Vector2(d * s * 0.8, 0), at + Vector2(-d * s * 0.6, s)]), color)
	var dia := func(at: Vector2, s: float, color: Color) -> void:
		b.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -s), at + Vector2(s, 0), at + Vector2(0, s), at + Vector2(-s, 0)]), color)
	match kind:
		"start":
			b.draw_rect(Rect2(c + Vector2(-7, -6), Vector2(2, 12)), col)
			tri.call(c + Vector2(1, 0), false, 6.0, col)
		"end":
			b.draw_rect(Rect2(c + Vector2(5, -6), Vector2(2, 12)), col)
			tri.call(c + Vector2(-1, 0), true, 6.0, col)
		"prev":
			tri.call(c + Vector2(-3, 0), false, 5.0, col)
			dia.call(c + Vector2(5, 0), 4.0, col)
		"next":
			dia.call(c + Vector2(-5, 0), 4.0, col)
			tri.call(c + Vector2(3, 0), true, 5.0, col)
		"play":
			if director.playing and director._single:
				b.draw_rect(Rect2(c - Vector2(5, 5), Vector2(10, 10)), ACCENT)
			else:
				tri.call(c + Vector2(1, 0), true, 7.0, Color(0.45, 0.85, 0.4))
		"play_all":
			if director.playing and not director._single:
				b.draw_rect(Rect2(c - Vector2(5, 5), Vector2(10, 10)), ACCENT)
			else:
				tri.call(c + Vector2(-3, 0), true, 6.0, Color(0.45, 0.85, 0.4))
				tri.call(c + Vector2(5, 0), true, 6.0, Color(0.45, 0.85, 0.4))
		"key":
			dia.call(c, 7.0, Color(0.95, 0.95, 0.95))
			dia.call(c, 4.0, ACCENT)


func _build() -> void:
	guides = CinemaGuides.new()
	add_child(guides)
	_root = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = PANEL_BG
	bg.border_width_top = 2
	bg.border_color = Color(0.05, 0.05, 0.05)
	bg.content_margin_left = 6
	bg.content_margin_right = 6
	bg.content_margin_top = 4
	bg.content_margin_bottom = 4
	_root.add_theme_stylebox_override("panel", bg)
	_root.anchor_left = 0.0
	_root.anchor_right = 1.0
	_root.anchor_top = 1.0
	_root.anchor_bottom = 1.0
	_root.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.offset_top = 0.0
	add_child(_root)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_root.add_child(vb)

	# Toolbar.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	vb.add_child(bar)
	var title := Label.new()
	title.text = "SEQUENCER"
	title.add_theme_color_override("font_color", ACCENT)
	title.add_theme_font_size_override("font_size", 13)
	bar.add_child(title)
	_seq_list = OptionButton.new()
	_seq_list.focus_mode = Control.FOCUS_NONE
	_seq_list.custom_minimum_size.x = 170
	_seq_list.tooltip_text = "Sequence (res://cinematics)"
	_seq_list.item_selected.connect(_on_sequence_picked)
	bar.add_child(_seq_list)
	bar.add_child(VSeparator.new())
	bar.add_child(_icon_button("start", "Go to start (Home)", func(): scrub(0.0)))
	bar.add_child(_icon_button("prev", "Previous key", func(): _key_step(-1)))
	_play_btn = _icon_button("play", "Play / stop the shot (Space)", func(): preview(false))
	bar.add_child(_play_btn)
	_play_all_btn = _icon_button("play_all", "Play the sequence from this shot (Shift+Space)", func(): preview(true))
	bar.add_child(_play_all_btn)
	bar.add_child(_icon_button("next", "Next key", func(): _key_step(1)))
	bar.add_child(_icon_button("end", "Go to end (End)", func(): scrub(_shot().length if _shot() else 0.0)))
	bar.add_child(VSeparator.new())
	var key_btn := _icon_button("key", "Key the camera from the view at the playhead (K)", func(): key_camera())
	bar.add_child(key_btn)
	for x in director.extra_keys():
		if x.get("button", false):
			var cb: Callable = x["call"]
			bar.add_child(_text_button(x["label"], x["tip"], func(): cb.call(self)))
	bar.add_child(_text_button("Focus", "Focus on the ground in the middle of the view; again: off (R)", func(): focus_centre()))
	var rec := _icon_button("rec", "Record a take: fly, and it becomes keys", func():
		_take_menu.position = Vector2i(get_viewport().get_mouse_position()) + Vector2i(0, 12)
		_take_menu.popup())
	bar.add_child(rec)
	bar.add_child(VSeparator.new())
	bar.add_child(_icon_button("undo", "Undo (Ctrl+Z)", func(): undo()))
	bar.add_child(_icon_button("redo", "Redo (Ctrl+Y)", func(): redo()))
	_curves_btn = _text_button("Curves", "Curve editor for the float tracks (field of view, focus, fade…)", func(): toggle_curves())
	_curves_btn.toggle_mode = true
	_style_button(_curves_btn)
	bar.add_child(_curves_btn)
	_view_menu = MenuButton.new()
	_view_menu.text = "View"
	_view_menu.focus_mode = Control.FOCUS_NONE
	_view_menu.tooltip_text = "Framing guides and the camera path (editing only, never in recordings)"
	_style_button(_view_menu)
	var vp := _view_menu.get_popup()
	for i in VIEW_ITEMS.size():
		vp.add_check_item(VIEW_ITEMS[i], i)
	vp.set_item_checked(3, show_path)
	vp.id_pressed.connect(_on_view_item)
	bar.add_child(_view_menu)
	bar.add_child(_text_button("Render", "Render queue: 4K / 1080p videos or PNG frames, with motion blur", func(): open_render()))
	bar.add_child(VSeparator.new())
	_time_label = Label.new()
	_time_label.add_theme_font_size_override("font_size", 15)
	_time_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.95))
	_time_label.custom_minimum_size.x = 130
	bar.add_child(_time_label)
	_status_label = Label.new()
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	_status_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	_status_label.add_theme_font_size_override("font_size", 12)
	bar.add_child(_status_label)
	var hint := Label.new()
	hint.text = "RMB: fly"
	hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
	hint.add_theme_font_size_override("font_size", 12)
	bar.add_child(hint)
	bar.add_child(_text_button("Close", "Close the sequencer (F8)", func(): close()))

	# Shot tabs.
	_shot_tabs = HBoxContainer.new()
	_shot_tabs.add_theme_constant_override("separation", 3)
	vb.add_child(_shot_tabs)

	# Timeline.
	timeline = CinemaTimeline.new()
	timeline.editor = self
	vb.add_child(timeline)
	curves = CinemaCurves.new()
	curves.editor = self
	curves.tl = timeline
	curves.visible = false
	vb.add_child(curves)

	# Details of the selected key.
	var det := HBoxContainer.new()
	det.add_theme_constant_override("separation", 6)
	vb.add_child(det)
	_sel_label = Label.new()
	_sel_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_label.clip_text = true
	_sel_label.add_theme_font_size_override("font_size", 12)
	det.add_child(_sel_label)
	var tl := Label.new()
	tl.text = "Time"
	det.add_child(tl)
	_sel_time = SpinBox.new()
	_sel_time.step = 0.05
	_sel_time.max_value = 600.0
	_sel_time.suffix = "s"
	_sel_time.custom_minimum_size.x = 90
	_sel_time.value_changed.connect(_on_sel_time)
	det.add_child(_sel_time)
	_sel_value = SpinBox.new()
	_sel_value.custom_minimum_size.x = 110
	_sel_value.prefix = "Value"
	_sel_value.value_changed.connect(_on_sel_value)
	det.add_child(_sel_value)
	_sel_curve = OptionButton.new()
	_sel_curve.focus_mode = Control.FOCUS_NONE
	for t in ["Constant", "Linear", "Cubic"]:
		_sel_curve.add_item(t)
	_sel_curve.tooltip_text = "How this track moves between its keys"
	_sel_curve.item_selected.connect(_on_sel_curve)
	det.add_child(_sel_curve)
	_sel_ease_label = Label.new()
	_sel_ease_label.text = "Ease"
	det.add_child(_sel_ease_label)
	_sel_ease = OptionButton.new()
	_sel_ease.focus_mode = Control.FOCUS_NONE
	_sel_ease.tooltip_text = "How the track leaves the selected keys (curve tracks: their handles)"
	_sel_ease.item_selected.connect(_on_sel_ease)
	det.add_child(_sel_ease)
	_sel_delete = _text_button("Delete key", "Delete the selected key (Delete)", func():
		if timeline.sel_row > 0:
			delete_row_keys(rows[timeline.sel_row]["id"], timeline.sel_time))
	det.add_child(_sel_delete)

	# The Events track's menu.
	_event_menu = PopupMenu.new()
	for e in director.events():
		_event_menu.add_item(e[0])
	_event_menu.id_pressed.connect(_on_event_picked)
	add_child(_event_menu)
	_mode_menu = PopupMenu.new()
	for t in MODE_ITEMS:
		_mode_menu.add_item(t)
	_mode_menu.id_pressed.connect(func(id): key_mode(id))
	add_child(_mode_menu)
	_look_menu = PopupMenu.new()
	for t in director.look_items():
		_look_menu.add_item(t[0])
	_look_menu.id_pressed.connect(func(id): key_look(id))
	add_child(_look_menu)
	_take_menu = PopupMenu.new()
	var srcs := director.take_sources()
	for t in srcs:
		_take_menu.add_item(t["label"])
	_take_menu.id_pressed.connect(func(id): start_take(srcs[id]["id"]))
	add_child(_take_menu)

	# The take bar (recording, or the pilot seat's compact mode).
	_rec_bar = PanelContainer.new()
	var rb := StyleBoxFlat.new()
	rb.bg_color = Color(0.08, 0.08, 0.08, 0.92)
	rb.set_corner_radius_all(4)
	rb.content_margin_left = 10
	rb.content_margin_right = 10
	rb.content_margin_top = 5
	rb.content_margin_bottom = 5
	_rec_bar.add_theme_stylebox_override("panel", rb)
	_rec_bar.anchor_left = 0.5
	_rec_bar.anchor_right = 0.5
	_rec_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_rec_bar.offset_top = 14
	_rec_bar.visible = false
	add_child(_rec_bar)
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 8)
	_rec_bar.add_child(rh)
	_rec_label = Label.new()
	_rec_label.add_theme_font_size_override("font_size", 15)
	rh.add_child(_rec_label)
	for t in director.take_sources():
		if t.get("compact", false):
			var sid: String = t["id"]
			var b := _text_button(t.get("button", "● " + sid), t.get("tip", t["label"]), func(): start_take(sid))
			rh.add_child(b)
			_rec_sources.append(b)
	_rec_stop = _text_button("■ Stop (F8)", "Stop recording; the take becomes keys", func(): stop_take())
	rh.add_child(_rec_stop)
