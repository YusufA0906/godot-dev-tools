class_name CinemaCurves
extends Control
## The sequencer's curve editor (cinema_editor.gd, "Curves" in the toolbar),
## after Unreal's Curve Editor: one float track of the shot as a value-over-time
## graph. Shares the timeline's time range (zoom / pan carry over).
##   track list (left): pick the curve        ruler: click / drag to scrub
##   key: click selects, drag moves it in time and value (Ctrl: value only)
##   handles of the selected key: drag to shape (Alt: break the tangent)
##   double-click: a new key there            right-click a key: delete it
##   wheel: zoom time   Ctrl+wheel: zoom values   middle drag: pan   F: fit
## Handles you drag are kept (the shot's "manual_handles" meta); others stay
## smooth (CinemaDirector.smooth_bezier) as keys move.

const GUTTER := CinemaTimeline.GUTTER
const RULER := CinemaTimeline.RULER
const PAD := 10.0
const HANDLE_R := 4.0

var editor # CinemaEditor
var tl: CinemaTimeline
var prop := "cam_fov"
var v_min := 0.0
var v_max := 1.0
## The selected key's time (-1: none).
var sel_t := -1.0
## First curve shown in the track list (wheel over it scrolls).
var list_scroll := 0

enum Drag { NONE, SCRUB, KEY, IN, OUT, PAN }
var _drag := Drag.NONE
var _pan_from := Vector2.ZERO
var _pan_view := Vector4.ZERO
var _grab_dt := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE


## The float tracks (timeline rows with one float property).
func float_rows() -> Array:
	var out := []
	for r in editor.rows:
		var props: Array = r["props"]
		if props.size() == 1 and editor.director.get(props[0]) is float:
			out.append(r)
	return out


func show_prop(p: String) -> void:
	prop = p
	sel_t = -1.0
	fit_values()


func _track(a: Animation) -> int:
	return CinemaDirector.track_of(a, prop, false) if a else -1


func fit_values() -> void:
	var a: Animation = editor._shot()
	var i := _track(a)
	var lo := INF
	var hi := -INF
	if i != -1:
		for k in a.track_get_key_count(i):
			var v := a.bezier_track_get_key_value(i, k)
			lo = minf(lo, v)
			hi = maxf(hi, v)
		var n := 60
		for s in n + 1:
			var v := a.bezier_track_interpolate(i, a.length * s / n)
			lo = minf(lo, v)
			hi = maxf(hi, v)
	if lo == INF:
		lo = 0.0
		hi = 1.0
	var span := maxf(hi - lo, float(editor.director.prop_info(prop).get("span", 0.1)))
	var mid := (lo + hi) * 0.5
	v_min = mid - span * 0.6
	v_max = mid + span * 0.6
	queue_redraw()


func t_to_x(t: float) -> float:
	return GUTTER + (t - tl.view_start) / (tl.view_end - tl.view_start) * (size.x - GUTTER)


func x_to_t(x: float) -> float:
	return tl.view_start + (x - GUTTER) / maxf(size.x - GUTTER, 1.0) * (tl.view_end - tl.view_start)


func v_to_y(v: float) -> float:
	return RULER + PAD + (v_max - v) / maxf(v_max - v_min, 1e-6) * (size.y - RULER - PAD * 2.0)


func y_to_v(y: float) -> float:
	return v_max - (y - RULER - PAD) / maxf(size.y - RULER - PAD * 2.0, 1.0) * (v_max - v_min)


func _key_at(a: Animation, p: Vector2) -> int:
	var i := _track(a)
	if i == -1:
		return -1
	for k in a.track_get_key_count(i):
		var kp := Vector2(t_to_x(a.track_get_key_time(i, k)), v_to_y(a.bezier_track_get_key_value(i, k)))
		if kp.distance_to(p) < 7.0:
			return k
	return -1


func _sel_key(a: Animation) -> int:
	var i := _track(a)
	if i == -1 or sel_t < 0.0:
		return -1
	return a.track_find_key(i, sel_t, Animation.FIND_MODE_APPROX)


func _handle_pos(a: Animation, k: int, out: bool) -> Vector2:
	var i := _track(a)
	var t := a.track_get_key_time(i, k)
	var v := a.bezier_track_get_key_value(i, k)
	var h := a.bezier_track_get_key_out_handle(i, k) if out else a.bezier_track_get_key_in_handle(i, k)
	return Vector2(t_to_x(t + h.x), v_to_y(v + h.y))


func _select(t: float) -> void:
	sel_t = t
	# the timeline's selection follows, so the details bar shows this key
	var r := -1
	for j in editor.rows.size():
		if editor.rows[j]["props"] == [prop]:
			r = j
	if t >= 0.0 and r != -1:
		tl.select_only(r, t)
	else:
		tl.sel_row = -1
	editor.selection_changed()


# ---------------------------------------------------------------- input

func _gui_input(ev: InputEvent) -> void:
	var a: Animation = editor._shot()
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		var p := mb.position
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if mb.pressed and p.x <= GUTTER:
				var vis := int((size.y - RULER - 16.0) / CinemaTimeline.ROW)
				list_scroll = clampi(list_scroll + (-1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1), 0,
					maxi(float_rows().size() - vis, 0))
				queue_redraw()
			elif mb.pressed and p.x > GUTTER:
				var k := 0.85 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.85
				if mb.ctrl_pressed:
					var at := y_to_v(p.y)
					v_min = at - (at - v_min) * k
					v_max = at + (v_max - at) * k
				else:
					var at := x_to_t(p.x)
					tl.view_start = at - (at - tl.view_start) * k
					tl.view_end = at + (tl.view_end - at) * k
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = Drag.PAN if mb.pressed else Drag.NONE
			_pan_from = p
			_pan_view = Vector4(tl.view_start, tl.view_end, v_min, v_max)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var k := _key_at(a, p) if a else -1
			if k != -1:
				var i := _track(a)
				editor.delete_curve_key(prop, a.track_get_key_time(i, k))
				sel_t = -1.0
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			if _drag in [Drag.KEY, Drag.IN, Drag.OUT]:
				editor.curve_edited()
			_drag = Drag.NONE
			queue_redraw()
			accept_event()
			return
		if p.x < GUTTER:
			var rows := float_rows()
			var idx := int((p.y - RULER) / CinemaTimeline.ROW) + list_scroll
			if p.y > RULER and idx < rows.size():
				show_prop(rows[idx]["props"][0])
				editor.selection_changed()
			accept_event()
			return
		if p.y < RULER:
			_drag = Drag.SCRUB
			editor.scrub(x_to_t(p.x))
			accept_event()
			return
		if a == null:
			return
		var i := _track(a)
		var sk := _sel_key(a)
		if sk != -1:
			for out in [false, true]:
				if _handle_pos(a, sk, out).distance_to(p) < 7.0:
					editor._undo_push("Curve handle")
					_drag = Drag.OUT if out else Drag.IN
					accept_event()
					return
		var k := _key_at(a, p)
		if k != -1:
			_select(a.track_get_key_time(i, k))
			editor._undo_push("Move curve key")
			_drag = Drag.KEY
			_grab_dt = 0.0
		elif mb.double_click:
			var t := maxf(0.0, snappedf(x_to_t(p.x), CinemaTimeline.SNAP))
			editor.add_curve_key(prop, t, y_to_v(p.y))
			_select(t)
		else:
			_select(-1.0)
		queue_redraw()
		accept_event()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		match _drag:
			Drag.SCRUB:
				editor.scrub(x_to_t(mm.position.x))
			Drag.PAN:
				var d := mm.position - _pan_from
				var span_t := _pan_view.y - _pan_view.x
				var span_v := _pan_view.w - _pan_view.z
				var dt := d.x / maxf(size.x - GUTTER, 1.0) * span_t
				var dv := d.y / maxf(size.y - RULER - PAD * 2.0, 1.0) * span_v
				tl.view_start = _pan_view.x - dt
				tl.view_end = _pan_view.y - dt
				v_min = _pan_view.z + dv
				v_max = _pan_view.w + dv
				queue_redraw()
			Drag.KEY:
				_drag_key(editor._shot(), mm.position, mm.ctrl_pressed)
			Drag.IN, Drag.OUT:
				_drag_handle(editor._shot(), mm.position, _drag == Drag.OUT, mm.alt_pressed)


func _drag_key(a: Animation, p: Vector2, value_only: bool) -> void:
	var i := _track(a)
	var k := _sel_key(a)
	if k == -1:
		return
	var v := y_to_v(p.y)
	var t := sel_t
	if not value_only:
		t = maxf(0.0, snappedf(x_to_t(p.x), CinemaTimeline.SNAP))
		var other := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
		if other != -1 and other != k:
			t = sel_t # another key is there: time stays
	if absf(t - sel_t) > 0.0001:
		CinemaDirector.move_manual(a, prop, sel_t, t)
		a.track_set_key_time(i, k, t)
		k = a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
		sel_t = t
		tl.select_only(tl.sel_row, t)
	a.bezier_track_set_key_value(i, k, v)
	CinemaDirector.smooth_bezier(a, i)
	editor.curve_live()
	queue_redraw()


func _drag_handle(a: Animation, p: Vector2, out: bool, broken: bool) -> void:
	var i := _track(a)
	var k := _sel_key(a)
	if k == -1:
		return
	var t := a.track_get_key_time(i, k)
	var v := a.bezier_track_get_key_value(i, k)
	var h := Vector2(x_to_t(p.x) - t, y_to_v(p.y) - v)
	# a handle never crosses its key in time
	h.x = maxf(h.x, 0.001) if out else minf(h.x, -0.001)
	if out:
		a.bezier_track_set_key_out_handle(i, k, h)
	else:
		a.bezier_track_set_key_in_handle(i, k, h)
	if not broken:
		# the other handle mirrors the slope, keeping its own length in time
		var other := a.bezier_track_get_key_in_handle(i, k) if out else a.bezier_track_get_key_out_handle(i, k)
		var slope := h.y / h.x
		var ox := other.x
		var m := Vector2(ox, slope * ox)
		if out:
			a.bezier_track_set_key_in_handle(i, k, m)
		else:
			a.bezier_track_set_key_out_handle(i, k, m)
	CinemaDirector.manual_handles(a)[CinemaDirector.handle_key(prop, t)] = true
	editor.curve_live()
	queue_redraw()


# ----------------------------------------------------------------- drawing

func _draw() -> void:
	var font := get_theme_default_font()
	var w := size.x
	var a: Animation = editor._shot()
	draw_rect(Rect2(Vector2.ZERO, size), CinemaTimeline.BG)
	# Past the shot's end: darker.
	if a:
		var xe := t_to_x(a.length)
		if xe < w:
			draw_rect(Rect2(maxf(xe, GUTTER), RULER, w - maxf(xe, GUTTER), size.y - RULER), Color(0, 0, 0, 0.35))
	# Value grid.
	var vstep := _nice_step((v_max - v_min) / maxf((size.y - RULER) / 28.0, 1.0))
	var v := ceilf(v_min / vstep) * vstep
	while v <= v_max:
		var y := v_to_y(v)
		if y > RULER:
			draw_line(Vector2(GUTTER, y), Vector2(w, y), Color(1, 1, 1, 0.05))
			draw_string(font, Vector2(GUTTER + 4, y - 2), _fmt_v(v, vstep), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CinemaTimeline.DIM)
		v += vstep
	# Time ruler.
	draw_rect(Rect2(GUTTER, 0, w - GUTTER, RULER), Color(0.07, 0.07, 0.07))
	var step := _time_step()
	var t := ceilf(tl.view_start / step) * step
	while t <= tl.view_end:
		var x := t_to_x(t)
		if x >= GUTTER:
			draw_line(Vector2(x, RULER - 7.0), Vector2(x, RULER), CinemaTimeline.DIM)
			draw_line(Vector2(x, RULER), Vector2(x, size.y), Color(1, 1, 1, 0.035))
			draw_string(font, Vector2(x + 3, 12), "%.2f" % t if step < 0.1 else ("%.1f" % t if step < 1.0 else "%ds" % roundi(t)),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, CinemaTimeline.DIM)
		t += step
	# The curve.
	var col := Color(0.9, 0.8, 0.3)
	for r in float_rows():
		if r["props"][0] == prop:
			col = (r["color"] as Color).lightened(0.25)
	var i := _track(a)
	if i != -1:
		var pts := PackedVector2Array()
		var x := GUTTER
		while x <= w:
			var tt := x_to_t(x)
			var cv := a.bezier_track_interpolate(i, clampf(tt, 0.0, maxf(a.length, a.track_get_key_time(i, a.track_get_key_count(i) - 1))))
			pts.append(Vector2(x, v_to_y(cv)))
			x += 2.0
		if pts.size() > 1:
			draw_polyline(pts, col, 2.0, true)
		var sk := _sel_key(a)
		for k in a.track_get_key_count(i):
			var kp := Vector2(t_to_x(a.track_get_key_time(i, k)), v_to_y(a.bezier_track_get_key_value(i, k)))
			if k == sk:
				var manual := CinemaDirector.manual_handles(a).has(CinemaDirector.handle_key(prop, a.track_get_key_time(i, k)))
				var hc := Color(1.0, 0.62, 0.12) if manual else Color(0.75, 0.75, 0.75)
				for out in [false, true]:
					var hp := _handle_pos(a, k, out)
					draw_line(kp, hp, hc, 1.0, true)
					draw_circle(hp, HANDLE_R, hc)
			var dc := CinemaTimeline.SELECT if k == sk else Color(0.95, 0.95, 0.95)
			var pts2 := PackedVector2Array([kp + Vector2(0, -5), kp + Vector2(5, 0), kp + Vector2(0, 5), kp + Vector2(-5, 0)])
			draw_colored_polygon(pts2, dc)
	else:
		draw_string(font, Vector2(GUTTER + 20, RULER + 40), "No keys on this track in this shot: double-click to add one",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CinemaTimeline.DIM)
	# Track list.
	draw_rect(Rect2(0, 0, GUTTER, size.y), CinemaTimeline.GUTTER_BG)
	draw_line(Vector2(GUTTER, 0), Vector2(GUTTER, size.y), CinemaTimeline.LINE, 2.0)
	draw_string(font, Vector2(10, 16), "Curves", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, CinemaTimeline.DIM)
	var y := RULER
	var rows := float_rows()
	for ri in range(list_scroll, rows.size()):
		var r: Dictionary = rows[ri]
		if y + CinemaTimeline.ROW > size.y - 14.0:
			break
		var p: String = r["props"][0]
		var on := p == prop
		if on:
			draw_rect(Rect2(0, y, GUTTER, CinemaTimeline.ROW), Color(0.30, 0.35, 0.62, 0.6))
		draw_rect(Rect2(0, y + 1, 3, CinemaTimeline.ROW - 2), r["color"])
		var has := a != null and CinemaDirector.track_of(a, p, false) != -1
		draw_string(font, Vector2(12, y + 14), r["name"], HORIZONTAL_ALIGNMENT_LEFT, GUTTER - 20, 12,
			CinemaTimeline.TEXT if has or on else CinemaTimeline.DIM)
		y += CinemaTimeline.ROW
	draw_string(font, Vector2(10, size.y - 8), "F fit · Ctrl+wheel values", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CinemaTimeline.DIM)
	# Playhead.
	var px := t_to_x(editor.playhead)
	if px >= GUTTER:
		draw_line(Vector2(px, RULER), Vector2(px, size.y), CinemaTimeline.PLAYHEAD, 1.5)


func _time_step() -> float:
	var px_per_s := (size.x - GUTTER) / maxf(tl.view_end - tl.view_start, 0.001)
	for s in [0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]:
		if s * px_per_s >= 70.0:
			return s
	return 120.0


static func _nice_step(raw: float) -> float:
	var e := pow(10.0, floorf(log(maxf(raw, 1e-9)) / log(10.0)))
	for m in [1.0, 2.0, 5.0, 10.0]:
		if m * e >= raw:
			return m * e
	return 10.0 * e


static func _fmt_v(v: float, step: float) -> String:
	if step >= 1.0:
		return "%d" % roundi(v)
	if step >= 0.1:
		return "%.1f" % v
	return "%.2f" % v
