class_name CinemaTimeline
extends Control
## The shot editor's timeline (cinema_editor.gd), drawn after Unreal's
## Sequencer: a track list on the left (each with a + key button), a time
## ruler, a row of keys per track, a playhead.
##   ruler: click / drag to scrub          key: click selects, drag moves it
##   Shift-click: add / remove a key       drag on empty rows: box select
##   right-click a key: delete it (or the selection it is in)
##   double-click a row: key it there
##   + in the track list: key that track at the playhead (Events: a menu)
##   wheel: zoom round the mouse           middle drag: pan
##   wheel over the track list (or Shift+wheel): scroll the tracks

const GUTTER := 200.0
const RULER := 24.0
const ROW := 19.0
const SNAP := 0.05

## id, name, director properties, colour. "shot" is the shot's own bar.
## The add-on's own rows; the editor adds its director's extra_rows() before
## Fade (CinemaEditor.rows, which ROWS reads).
const CORE_ROWS := [
	{"id": "shot", "name": "Shot", "props": [], "color": Color(0.36, 0.42, 0.78)},
	{"id": "cam", "name": "Camera", "props": ["cam_pos", "cam_rot"], "color": Color(0.30, 0.62, 0.36)},
	{"id": "fov", "name": "Field of view", "props": ["cam_fov"], "color": Color(0.72, 0.66, 0.30)},
	{"id": "focus", "name": "Focus distance", "props": ["cam_focus"], "color": Color(0.72, 0.66, 0.30)},
	{"id": "look", "name": "Look at", "props": ["look_target", "look_point"], "color": Color(0.80, 0.40, 0.75)},
	{"id": "lookw", "name": "Look-at weight", "props": ["look_weight"], "color": Color(0.80, 0.40, 0.75)},
	{"id": "mode", "name": "Camera mode", "props": ["cam_mode"], "color": Color(0.30, 0.62, 0.36)},
	{"id": "oyaw", "name": "Orbit angle", "props": ["orbit_yaw"], "color": Color(0.30, 0.62, 0.36)},
	{"id": "opitch", "name": "Orbit height angle", "props": ["orbit_pitch"], "color": Color(0.30, 0.62, 0.36)},
	{"id": "odist", "name": "Orbit distance", "props": ["orbit_dist"], "color": Color(0.30, 0.62, 0.36)},
	{"id": "dolly", "name": "Dolly zoom width", "props": ["dolly_width"], "color": Color(0.72, 0.66, 0.30)},
	{"id": "shake", "name": "Handheld shake", "props": ["cam_shake"], "color": Color(0.62, 0.50, 0.40)},
	{"id": "fade", "name": "Fade", "props": ["fade"], "color": Color(0.55, 0.55, 0.55)},
	{"id": "events", "name": "Events", "props": [], "color": Color(0.30, 0.75, 0.70)},
]
## The editor's rows (core + the director's).
var ROWS: Array:
	get: return editor.rows if editor else CORE_ROWS

const BG := Color(0.086, 0.086, 0.086)
const GUTTER_BG := Color(0.12, 0.12, 0.12)
const ROW_A := Color(0.15, 0.15, 0.15)
const ROW_B := Color(0.135, 0.135, 0.135)
const LINE := Color(0.06, 0.06, 0.06)
const TEXT := Color(0.80, 0.80, 0.80)
const DIM := Color(0.55, 0.55, 0.55)
const PLAYHEAD := Color(0.95, 0.33, 0.15)
const SELECT := Color(1.0, 0.62, 0.12)
## Rows shown at once (the rest scroll).
const VISIBLE_ROWS := 10

var editor # CinemaEditor
var view_start := -0.2
var view_end := 6.0
## The selection: [row, time] pairs. sel_row / sel_time is the key clicked
## last (shown in the details); sel_row = -1 clears the selection.
var selected: Array = []
var sel_row := -1:
	set(v):
		sel_row = v
		if v < 0:
			selected.clear()
var sel_time := -1.0
## First row shown.
var scroll := 0

enum Drag { NONE, SCRUB, KEY, PAN, BOX }
var _drag := Drag.NONE
var _drag_row := -1
var _drag_from := 0.0
var _drag_to := 0.0
var _pan_x := 0.0
var _pan_start := 0.0
var _hover_plus := -1
var _box_from := Vector2.ZERO
var _box_to := Vector2.ZERO
var _box_add := false


func is_selected(r: int, t: float) -> bool:
	for s in selected:
		if s[0] == r and absf(s[1] - t) < 0.001:
			return true
	return false


func select_only(r: int, t: float) -> void:
	selected = [[r, t]]
	sel_row = r
	sel_time = t


func toggle_key(r: int, t: float) -> void:
	for i in selected.size():
		if selected[i][0] == r and absf(selected[i][1] - t) < 0.001:
			selected.remove_at(i)
			if selected.is_empty():
				sel_row = -1
			else:
				sel_row = selected[-1][0]
				sel_time = selected[-1][1]
			return
	selected.append([r, t])
	sel_row = r
	sel_time = t


## Every key of the shot inside a box (control coordinates).
func _box_select(a: Animation, box: Rect2, add: bool) -> void:
	if not add:
		selected.clear()
	for r in range(1, ROWS.size()):
		var y := row_y(r) + ROW * 0.5
		if y < box.position.y or y > box.end.y:
			continue
		for t in row_times(a, r):
			var x := t_to_x(t)
			if x >= box.position.x and x <= box.end.x and not is_selected(r, t):
				selected.append([r, t])
	if selected.is_empty():
		sel_row = -1
	else:
		sel_row = selected[-1][0]
		sel_time = selected[-1][1]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(400, RULER + VISIBLE_ROWS * ROW + 2)
	focus_mode = Control.FOCUS_NONE


## Fits the view to the shot (with room past its end to key further).
func fit(length: float) -> void:
	view_start = -0.2
	view_end = maxf(length + maxf(length * 0.15, 1.0), 4.0)
	queue_redraw()


func t_to_x(t: float) -> float:
	return GUTTER + (t - view_start) / (view_end - view_start) * (size.x - GUTTER)


func x_to_t(x: float) -> float:
	return view_start + (x - GUTTER) / maxf(size.x - GUTTER, 1.0) * (view_end - view_start)


func row_at(y: float) -> int:
	if y < RULER:
		return -1
	var r := int((y - RULER) / ROW) + scroll
	return r if r < ROWS.size() else -1


func row_y(r: int) -> float:
	return RULER + (r - scroll) * ROW


func row_shown(r: int) -> bool:
	return row_y(r) >= RULER - 0.5 and row_y(r) < size.y


func max_scroll() -> int:
	return maxi(ROWS.size() - int((size.y - RULER) / ROW), 0)


## Scrolls so row `r` shows.
func show_row(r: int) -> void:
	var vis := int((size.y - RULER) / ROW)
	if r < scroll:
		scroll = r
	elif r >= scroll + vis:
		scroll = r - vis + 1
	scroll = clampi(scroll, 0, max_scroll())
	queue_redraw()


## Key times of a row in the current shot.
func row_times(a: Animation, r: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if a == null:
		return out
	var id: String = ROWS[r]["id"]
	if id == "events":
		var i := a.find_track(NodePath("."), Animation.TYPE_METHOD)
		if i != -1:
			for k in a.track_get_key_count(i):
				out.append(a.track_get_key_time(i, k))
		return out
	for prop: String in ROWS[r]["props"]:
		var i := CinemaDirector.track_of(a, prop, false)
		if i == -1:
			continue
		for k in a.track_get_key_count(i):
			var t := a.track_get_key_time(i, k)
			var dup := false
			for o in out:
				if absf(o - t) < 0.001:
					dup = true
			if not dup:
				out.append(t)
	out.sort()
	return out


func _key_hit(a: Animation, r: int, x: float) -> float:
	var best := -1.0
	var best_d := 7.0
	for t in row_times(a, r):
		var d := absf(t_to_x(t) - x)
		if d < best_d:
			best_d = d
			best = t
	return best


func _plus_rect(r: int) -> Rect2:
	return Rect2(GUTTER - 22.0, row_y(r) + 2.0, 16.0, ROW - 4.0)


func _snap(t: float) -> float:
	return maxf(0.0, snappedf(t, SNAP))


# ---------------------------------------------------------------- input

func _gui_input(ev: InputEvent) -> void:
	var a: Animation = editor._shot()
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		var p := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed and (p.x <= GUTTER or mb.shift_pressed):
				scroll = clampi(scroll + (-1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1), 0, max_scroll())
				queue_redraw()
			elif mb.pressed and p.x > GUTTER:
				var k := 0.85 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.85
				var at := x_to_t(p.x)
				view_start = at - (at - view_start) * k
				view_end = at + (view_end - at) * k
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = Drag.PAN if mb.pressed else Drag.NONE
			_pan_x = p.x
			_pan_start = view_start
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var r := row_at(p.y)
			if r > 0 and p.x > GUTTER and a:
				var t := _key_hit(a, r, p.x)
				if t >= 0.0:
					if is_selected(r, t) and selected.size() > 1:
						editor.delete_selection()
					else:
						editor.delete_row_keys(ROWS[r]["id"], t)
					sel_row = -1
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			if _drag == Drag.KEY and absf(_drag_to - _drag_from) > 0.0001:
				editor.move_keys(selected.duplicate(true), _drag_to - _drag_from)
			elif _drag == Drag.KEY:
				select_only(_drag_row, _drag_from) # a click without a drag: just this key
			elif _drag == Drag.BOX and a:
				var box := Rect2(_box_from, _box_to - _box_from).abs()
				if box.size.x > 3.0 or box.size.y > 3.0:
					_box_select(a, box, _box_add)
				elif not _box_add:
					sel_row = -1
			_drag = Drag.NONE
			editor.selection_changed()
			queue_redraw()
			accept_event()
			return
		var r := row_at(p.y)
		if p.x < GUTTER:
			if r > 0 and _plus_rect(r).has_point(p):
				editor.key_row(ROWS[r]["id"], get_screen_transform() * (_plus_rect(r).end))
			accept_event()
			return
		if r == -1:
			_drag = Drag.SCRUB
			editor.scrub(x_to_t(p.x))
			accept_event()
			return
		if a == null:
			return
		var hit := _key_hit(a, r, p.x) if r > 0 else -1.0
		if hit >= 0.0:
			if mb.shift_pressed:
				toggle_key(r, hit)
			else:
				if not is_selected(r, hit):
					select_only(r, hit)
				sel_row = r
				sel_time = hit
				_drag = Drag.KEY
				_drag_row = r
				_drag_from = hit
				_drag_to = hit
			editor.selection_changed()
		elif mb.double_click and r > 0:
			var t := _snap(x_to_t(p.x))
			editor.scrub(t)
			editor.key_row(ROWS[r]["id"], get_screen_transform() * p)
		else:
			_drag = Drag.BOX
			_box_from = p
			_box_to = p
			_box_add = mb.shift_pressed
		queue_redraw()
		accept_event()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		var hp := -1
		for r in range(1, ROWS.size()):
			if row_shown(r) and _plus_rect(r).has_point(mm.position):
				hp = r
		if hp != _hover_plus:
			_hover_plus = hp
			queue_redraw()
		match _drag:
			Drag.SCRUB:
				editor.scrub(x_to_t(mm.position.x))
			Drag.KEY:
				_drag_to = _snap(x_to_t(mm.position.x))
				# the earliest selected key stops at 0
				var lo := _drag_from
				for sk in selected:
					lo = minf(lo, sk[1])
				_drag_to = maxf(_drag_to, _drag_from - lo)
				queue_redraw()
			Drag.BOX:
				_box_to = mm.position
				queue_redraw()
			Drag.PAN:
				var span := view_end - view_start
				view_start = _pan_start - (mm.position.x - _pan_x) / maxf(size.x - GUTTER, 1.0) * span
				view_end = view_start + span
				queue_redraw()


# ----------------------------------------------------------------- drawing

func _diamond(c: Vector2, r: float, col: Color, outline := Color(0, 0, 0, 0.8)) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	draw_colored_polygon(pts, col)
	pts.append(pts[0])
	draw_polyline(pts, outline, 1.0)


func _tick_step() -> float:
	var span := view_end - view_start
	var px_per_s := (size.x - GUTTER) / maxf(span, 0.001)
	for s in [0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]:
		if s * px_per_s >= 70.0:
			return s
	return 120.0


func _draw() -> void:
	var font := get_theme_default_font()
	var w := size.x
	var a: Animation = editor._shot()
	var length := a.length if a else 0.0
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	# Rows.
	for r in ROWS.size():
		if not row_shown(r):
			continue
		var y := row_y(r)
		draw_rect(Rect2(GUTTER, y, w - GUTTER, ROW), ROW_A if r % 2 == 0 else ROW_B)
		draw_line(Vector2(0, y + ROW), Vector2(w, y + ROW), LINE)
	# Past the shot's end: darker.
	if a:
		var xe := t_to_x(length)
		if xe < w:
			draw_rect(Rect2(maxf(xe, GUTTER), RULER, w - maxf(xe, GUTTER), size.y - RULER), Color(0, 0, 0, 0.35))
	# Grid and ruler.
	draw_rect(Rect2(GUTTER, 0, w - GUTTER, RULER), Color(0.07, 0.07, 0.07))
	var step := _tick_step()
	var t0 := ceilf(view_start / step) * step
	var t := t0
	while t <= view_end:
		var x := t_to_x(t)
		if x >= GUTTER:
			var major := is_zero_approx(fmod(t + 0.00001, step * 2.0)) or step >= 1.0
			draw_line(Vector2(x, RULER - (9.0 if major else 5.0)), Vector2(x, RULER), DIM)
			draw_line(Vector2(x, RULER), Vector2(x, size.y), Color(1, 1, 1, 0.035))
			draw_string(font, Vector2(x + 3, 12), _fmt(t, step), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, DIM)
		t += step
	if a:
		# The shot's bar.
		var x0 := maxf(t_to_x(0.0), GUTTER)
		var x1 := t_to_x(length)
		if x1 > GUTTER and row_shown(0):
			var col: Color = ROWS[0]["color"]
			draw_rect(Rect2(x0, row_y(0) + 2, x1 - x0, ROW - 4), col.darkened(0.25))
			draw_rect(Rect2(x0, row_y(0) + 2, x1 - x0, 2), col.lightened(0.2))
			# Its blend in: a ramp over the blend's time.
			var bl := CinemaDirector.blend_of(a)
			var bx := x0
			if bl["kind"] != "cut":
				bx = minf(t_to_x(bl["time"] if bl["kind"] == "crossfade" else bl["time"] * 0.5), x1)
				var shade: Color = {"crossfade": Color(0.75, 0.8, 1.0, 0.55), "black": Color(0, 0, 0, 0.8), "white": Color(1, 1, 1, 0.75)}[bl["kind"]]
				draw_colored_polygon(PackedVector2Array([Vector2(x0, row_y(0) + 2), Vector2(bx, row_y(0) + 2), Vector2(x0, row_y(0) + ROW - 2)]), shade)
			draw_string(font, Vector2(maxf(x0, bx) + 6, row_y(0) + 14), String(editor.director.shots[editor.shot_i]),
				HORIZONTAL_ALIGNMENT_LEFT, x1 - maxf(x0, bx) - 8, 12, Color(0.95, 0.95, 1.0))
			# The next shot's dip starts before this one ends.
			var nxt: Animation = editor.director.shot(editor.shot_i + 1)
			var bn := CinemaDirector.blend_of(nxt) if nxt else {"kind": "cut"}
			if bn["kind"] in ["black", "white"]:
				var ox := maxf(t_to_x(length - bn["time"] * 0.5), x0)
				var oc: Color = Color(0, 0, 0, 0.8) if bn["kind"] == "black" else Color(1, 1, 1, 0.75)
				draw_colored_polygon(PackedVector2Array([Vector2(ox, row_y(0) + 2), Vector2(x1, row_y(0) + 2), Vector2(x1, row_y(0) + ROW - 2)]), oc)
		# Each track: a section from its first to last key, then the keys.
		for r in range(1, ROWS.size()):
			if not row_shown(r):
				continue
			var times := row_times(a, r)
			if times.is_empty():
				continue
			var col: Color = ROWS[r]["color"]
			var y := row_y(r)
			var sx0 := maxf(t_to_x(times[0]), GUTTER)
			var sx1 := t_to_x(times[times.size() - 1])
			if sx1 > sx0:
				draw_rect(Rect2(sx0, y + 3, sx1 - sx0, ROW - 6), Color(col, 0.28))
			for kt in times:
				var shown := kt
				var sel := is_selected(r, kt)
				if _drag == Drag.KEY and sel:
					shown = kt + _drag_to - _drag_from
				var kx := t_to_x(shown)
				if kx < GUTTER - 6:
					continue
				_diamond(Vector2(kx, y + ROW * 0.5), 5.0, SELECT if sel else (Color(0.95, 0.95, 0.95) if ROWS[r]["id"] != "events" else col.lightened(0.3)))
	if _drag == Drag.BOX:
		var box := Rect2(_box_from, _box_to - _box_from).abs()
		draw_rect(box, Color(1.0, 0.62, 0.12, 0.12))
		draw_rect(box, Color(1.0, 0.62, 0.12, 0.7), false, 1.0)
	# Track list.
	draw_rect(Rect2(0, 0, GUTTER, size.y), GUTTER_BG)
	draw_line(Vector2(GUTTER, 0), Vector2(GUTTER, size.y), LINE, 2.0)
	draw_string(font, Vector2(10, 16), "Tracks", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
	if max_scroll() > 0:
		# A scroll bar at the track list's edge.
		var h := size.y - RULER
		var vis := float(int(h / ROW))
		var th := h * vis / ROWS.size()
		draw_rect(Rect2(GUTTER - 4, RULER + (h - th) * scroll / max_scroll(), 3, th), Color(1, 1, 1, 0.25))
		draw_string(font, Vector2(70, 16), "(wheel: more)", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, DIM)
	for r in ROWS.size():
		if not row_shown(r):
			continue
		var y := row_y(r)
		var col: Color = ROWS[r]["color"]
		draw_rect(Rect2(0, y + 1, 3, ROW - 2), col)
		var has := a != null and (r == 0 or not row_times(a, r).is_empty())
		draw_string(font, Vector2(12, y + 14), ROWS[r]["name"], HORIZONTAL_ALIGNMENT_LEFT, GUTTER - 40, 12, TEXT if has else DIM)
		if r > 0:
			var pr := _plus_rect(r)
			draw_rect(pr, Color(1, 1, 1, 0.16 if _hover_plus == r else 0.06))
			_diamond(pr.get_center() + Vector2(-2, 0), 3.5, TEXT)
			draw_line(pr.get_center() + Vector2(3, -3), pr.get_center() + Vector2(3, 3), TEXT)
			draw_line(pr.get_center() + Vector2(0, 0), pr.get_center() + Vector2(6, 0), TEXT)
		draw_line(Vector2(0, y + ROW), Vector2(GUTTER, y + ROW), LINE)
	# Playhead.
	var px := t_to_x(editor.playhead)
	if px >= GUTTER:
		draw_line(Vector2(px, RULER), Vector2(px, size.y), PLAYHEAD, 1.5)
		var label := "%.2f" % editor.playhead
		var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10
		draw_rect(Rect2(px - lw * 0.5, 2, lw, RULER - 6), PLAYHEAD)
		draw_string(font, Vector2(px - lw * 0.5 + 5, 15), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1))
		draw_colored_polygon(PackedVector2Array([Vector2(px - 4, RULER - 4), Vector2(px + 4, RULER - 4), Vector2(px, RULER)]), PLAYHEAD)


func _fmt(t: float, step: float) -> String:
	if step >= 1.0:
		return "%ds" % roundi(t)
	return "%.2f" % t if step < 0.1 else "%.1f" % t
