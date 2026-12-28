@tool
extends VBoxContainer
## The Traces dock (bottom panel): opens a trace (user://traces, recorded
## with Ctrl+Shift+F10 in the game), shows a timeline (a frame-time strip, then
## one lane per thread: every marker span), the slowest frames and the
## markers summed up; pick a second trace as B to compare (only meaningful
## for traces from one run). Wheel zooms, drag pans, click a span for its
## numbers. No editor API, so a plain scene can show it too.

const LANE_MAX := 22.0 # a lane's height, smaller when many threads must fit
const STRIP_H := 46.0
const TEXT := Color(0.9, 0.9, 0.9)
const DIM := Color(0.62, 0.64, 0.68)
const AMBER := Color(1.0, 0.72, 0.3)
const RED := Color(1.0, 0.42, 0.38)
const GREEN := Color(0.45, 0.85, 0.5)

var a := {} # the open trace (FrameTrace.load_file)
var b := {} # the one to compare with ({} for none)
var view_t0 := 0.0 # ms at the timeline's left edge
var view_ms := 100.0 # ms across the timeline
var picked := [] # the clicked span: [frame index, span]

var _files: Array = []
var _pick_a: OptionButton
var _pick_b: OptionButton
var _frames: ItemList
var _marks: Tree
var _line: Label
var _time: Control
var _drag := false


func _ready() -> void:
	custom_minimum_size = Vector2(0, 300)
	var bar := HBoxContainer.new()
	add_child(bar)
	bar.add_child(_label("Trace"))
	_pick_a = OptionButton.new()
	_pick_a.custom_minimum_size = Vector2(260, 0)
	_pick_a.item_selected.connect(func(i): open(_files[i]["path"]) if i < _files.size() else null)
	bar.add_child(_pick_a)
	bar.add_child(_label("  compare with"))
	_pick_b = OptionButton.new()
	_pick_b.custom_minimum_size = Vector2(260, 0)
	_pick_b.item_selected.connect(func(i): compare_with(_files[i - 1]["path"] if i > 0 and i - 1 < _files.size() else ""))
	bar.add_child(_pick_b)
	var r := Button.new()
	r.text = "Refresh"
	r.pressed.connect(refresh)
	bar.add_child(r)
	var all := Button.new()
	all.text = "Whole trace"
	all.pressed.connect(fit)
	bar.add_child(all)
	_line = _label("")
	_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_line.clip_text = true
	bar.add_child(_line)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	_frames = ItemList.new()
	_frames.custom_minimum_size = Vector2(170, 0)
	_frames.item_selected.connect(func(i): show_frame(int(_frames.get_item_metadata(i))))
	split.add_child(_frames)
	var right := VSplitContainer.new()
	split.add_child(right)
	_time = Control.new()
	_time.custom_minimum_size = Vector2(300, 140)
	_time.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_time.clip_contents = true
	_time.mouse_filter = Control.MOUSE_FILTER_STOP
	_time.draw.connect(_draw_time)
	_time.gui_input.connect(_time_input)
	right.add_child(_time)
	_marks = Tree.new()
	_marks.columns = 6
	_marks.column_titles_visible = true
	for c in 6:
		_marks.set_column_title(c, ["Marker / row", "avg ms a frame", "worst in a frame", "longest span", "B avg", "B − A"][c])
		_marks.set_column_expand(c, c == 0)
		if c > 0:
			_marks.set_column_custom_minimum_width(c, 100)
	_marks.hide_root = true
	_marks.custom_minimum_size = Vector2(0, 120)
	right.add_child(_marks)
	refresh()


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


## Lists the saved traces and opens the newest (or keeps the open one).
func refresh() -> void:
	_files = FrameTrace.list()
	_pick_a.clear()
	_pick_b.clear()
	_pick_b.add_item("—")
	for f in _files:
		var label := "%s  (%s)" % [f["name"], Time.get_datetime_string_from_unix_time(f["time"]).replace("T", " ")]
		_pick_a.add_item(label)
		_pick_b.add_item(label)
	if _files.is_empty():
		_line.text = "No traces yet: Ctrl+Shift+F10 in the running game records one (user://traces)."
		return
	var keep := 0
	for i in _files.size():
		if a.get("path", "") == _files[i]["path"]:
			keep = i
	_pick_a.select(keep)
	open(_files[keep]["path"])


func open(path: String) -> void:
	a = FrameTrace.load_file(path)
	b = {}
	if _pick_b:
		_pick_b.select(0)
	picked = []
	fit()
	_fill()


func compare_with(path: String) -> void:
	b = FrameTrace.load_file(path) if path != "" else {}
	_fill()


## The whole trace across the timeline.
func fit() -> void:
	var fr: Array = a.get("frames", [])
	if fr.is_empty():
		return
	view_t0 = float(fr[0]["t"])
	view_ms = maxf(float(fr[-1]["t"]) + float(fr[-1]["ms"]) - view_t0, 1.0)
	if _time:
		_time.queue_redraw()


## Zooms to frame i (with a frame either side).
func show_frame(i: int) -> void:
	var fr: Array = a.get("frames", [])
	if i < 0 or i >= fr.size():
		return
	var f0 := maxi(i - 1, 0)
	var f1 := mini(i + 1, fr.size() - 1)
	view_t0 = float(fr[f0]["t"])
	view_ms = maxf(float(fr[f1]["t"]) + float(fr[f1]["ms"]) - view_t0, 0.5)
	_time.queue_redraw()


func _fill() -> void:
	if _frames == null:
		return
	_frames.clear()
	_marks.clear()
	var h: Dictionary = a.get("header", {})
	var fr: Array = a.get("frames", [])
	if fr.is_empty():
		_line.text = "Can't read the trace."
		_time.queue_redraw()
		return
	var total := 0.0
	for f in fr:
		total += float(f["ms"])
	_line.text = "%s · %d frames · %.1f s · avg %.2f ms · %s%s" % [h.get("name", ""), fr.size(), total / 1000.0, total / fr.size(),
		h.get("scene", "").get_file(), ("   ·   B: %s (one run only: compare traces from the same run)" % b["header"].get("name", "")) if not b.is_empty() else ""]
	for i in FrameTrace.slowest_frames(a).slice(0, 200):
		var it := _frames.add_item("%7.2f ms   #%d" % [float(fr[i]["ms"]), i])
		_frames.set_item_metadata(it, i)
		_frames.set_item_custom_fg_color(it, RED if float(fr[i]["ms"]) > 33.0 else (AMBER if float(fr[i]["ms"]) > 16.7 else TEXT))
	var root := _marks.create_item()
	var sa := FrameTrace.summary(a)
	var sb := FrameTrace.summary(b) if not b.is_empty() else {}
	var names := sa.keys()
	for k in sb:
		if not k in names:
			names.append(k)
	names.sort_custom(func(p, q): return float(sa.get(p, {}).get("avg", 0.0)) > float(sa.get(q, {}).get("avg", 0.0)))
	for k in names:
		var x: Dictionary = sa.get(k, {})
		var it := _marks.create_item(root)
		it.set_text(0, k)
		if k.begins_with("row:"):
			it.set_custom_color(0, DIM)
		it.set_text(1, "%.3f" % x.get("avg", 0.0))
		it.set_text(2, "%.3f" % x.get("worst", 0.0))
		it.set_text(3, "%.3f" % x.get("longest", 0.0) if not k.begins_with("row:") else "")
		if not sb.is_empty():
			var y: Dictionary = sb.get(k, {})
			var d: float = y.get("avg", 0.0) - x.get("avg", 0.0)
			it.set_text(4, "%.3f" % y.get("avg", 0.0))
			it.set_text(5, "%+.3f" % d)
			it.set_custom_color(5, RED if d > 0.005 else (GREEN if d < -0.005 else DIM))
	_time.queue_redraw()


static func _color(name: String) -> Color:
	return Color.from_hsv(fposmod(hash(name) * 0.618034, 1.0), 0.45, 0.85)


func _lane_h() -> float:
	var n: int = a.get("header", {}).get("lanes", ["main"]).size() if not a.is_empty() else 1
	return clampf((_time.size.y - STRIP_H - 16.0) / maxf(n, 1), 6.0, LANE_MAX)


func _x(t: float) -> float:
	return (t - view_t0) / view_ms * _time.size.x


func _draw_time() -> void:
	var font := ThemeDB.fallback_font
	var w := _time.size.x
	_time.draw_rect(Rect2(Vector2.ZERO, _time.size), Color(0.08, 0.09, 0.11))
	var fr: Array = a.get("frames", [])
	if fr.is_empty():
		return
	var lanes: Array = a["header"].get("lanes", ["main"])
	# the frame-time strip: one bar a frame, 33 ms full height
	for f in fr:
		var x0 := _x(float(f["t"]))
		var x1 := _x(float(f["t"]) + float(f["ms"]))
		if x1 < 0.0 or x0 > w:
			continue
		var ms := float(f["ms"])
		var hh := clampf(ms / 33.0, 0.02, 1.0) * (STRIP_H - 8.0)
		var c := RED if ms > 33.0 else (AMBER if ms > 16.7 else GREEN.darkened(0.25))
		_time.draw_rect(Rect2(x0, STRIP_H - 4.0 - hh, maxf(x1 - x0 - 1.0, 1.0), hh), c)
		for e in f.get("events", []):
			var ex := _x(float(f["t"]) + float(e[0]))
			_time.draw_line(Vector2(ex, 0), Vector2(ex, _time.size.y), Color(0.6, 0.8, 1.0, 0.5), 1.0)
			_time.draw_string(font, Vector2(ex + 3, 10), str(e[1]), HORIZONTAL_ALIGNMENT_LEFT, 300, 10, Color(0.6, 0.8, 1.0))
	# lanes
	var lh := _lane_h()
	for li in lanes.size():
		var y := STRIP_H + li * lh
		_time.draw_rect(Rect2(0, y, w, lh - 1), Color(1, 1, 1, 0.03 if li % 2 else 0.06))
	for fi in fr.size():
		var f: Dictionary = fr[fi]
		var ft := float(f["t"])
		if _x(ft + float(f["ms"]) + 50.0) < 0.0 or _x(ft - 50.0) > w:
			continue
		for s in f.get("spans", []):
			var x0 := _x(ft + float(s[1]))
			var x1 := _x(ft + float(s[1]) + float(s[2]))
			if x1 < 0.0 or x0 > w:
				continue
			var y := STRIP_H + int(s[3]) * lh + 1.0
			var col := _color(str(s[0]))
			if not picked.is_empty() and picked[0] == fi and picked[1] == s:
				col = Color.WHITE
			_time.draw_rect(Rect2(x0, y, maxf(x1 - x0, 1.0), lh - 3.0), col)
			if x1 - x0 > 40.0 and lh >= 14.0:
				_time.draw_string(font, Vector2(maxf(x0, 0.0) + 3, y + 12), "%s %.2f" % [s[0], float(s[2])], HORIZONTAL_ALIGNMENT_LEFT, x1 - maxf(x0, 0.0) - 4, 10, Color(0.05, 0.05, 0.05))
	# lane names on top, on a dark tab
	if lh >= 9.0:
		for li in lanes.size():
			var y := STRIP_H + li * lh
			_time.draw_rect(Rect2(0, y, 62, lh - 1), Color(0.08, 0.09, 0.11, 0.85))
			_time.draw_string(font, Vector2(4, y + minf(lh - 4.0, 15.0)), str(lanes[li]), HORIZONTAL_ALIGNMENT_LEFT, 58, int(minf(11.0, lh - 2.0)), DIM)
	# the scale
	var step: float = pow(10.0, floor(log(view_ms / 4.0) / log(10.0)))
	var t: float = ceil(view_t0 / step) * step
	while t < view_t0 + view_ms:
		var x := _x(t)
		_time.draw_line(Vector2(x, _time.size.y - 6), Vector2(x, _time.size.y), DIM, 1.0)
		_time.draw_string(font, Vector2(x + 2, _time.size.y - 8), "%s ms" % snappedf(t, step), HORIZONTAL_ALIGNMENT_LEFT, 80, 9, DIM)
		t += step


func _time_input(ev: InputEvent) -> void:
	var mb := ev as InputEventMouseButton
	if mb and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var at := view_t0 + mb.position.x / _time.size.x * view_ms
		var k := 0.8 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.25
		view_ms = clampf(view_ms * k, 0.05, 1e7)
		view_t0 = at - mb.position.x / _time.size.x * view_ms
		_time.queue_redraw()
		_time.accept_event()
	elif mb and mb.button_index == MOUSE_BUTTON_LEFT:
		_drag = mb.pressed
		if mb.pressed:
			pick(mb.position)
	var mm := ev as InputEventMouseMotion
	if mm and _drag:
		view_t0 -= mm.relative.x / _time.size.x * view_ms
		_time.queue_redraw()


## Picks the span under a point of the timeline; shows its numbers.
func pick(p: Vector2) -> void:
	var fr: Array = a.get("frames", [])
	var lane := int((p.y - STRIP_H) / _lane_h())
	var t := view_t0 + p.x / _time.size.x * view_ms
	picked = []
	for fi in fr.size():
		var f: Dictionary = fr[fi]
		var ft := float(f["t"])
		if t < ft - 50.0 or t > ft + float(f["ms"]) + 50.0:
			continue
		for s in f.get("spans", []):
			if int(s[3]) == lane and t >= ft + float(s[1]) and t <= ft + float(s[1]) + float(s[2]):
				picked = [fi, s]
	if picked.is_empty():
		_time.queue_redraw()
		return
	var s: Array = picked[1]
	var sum: Dictionary = FrameTrace.summary(a).get(str(s[0]), {})
	_line.text = "%s: %.3f ms in frame #%d (%.2f ms)  ·  over the trace: avg %.3f ms a frame, worst %.3f, longest %.3f, %d times" % [
		s[0], float(s[2]), picked[0], float(fr[picked[0]]["ms"]), sum.get("avg", 0.0), sum.get("worst", 0.0), sum.get("longest", 0.0), sum.get("count", 0)]
	_time.queue_redraw()
