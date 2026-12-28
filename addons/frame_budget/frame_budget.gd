extends CanvasLayer
## BudgetOverlay (autoload): Ctrl+F10 (frame_budget/key + frame_budget/ctrl)
## shows one bar per row of the budget file (frame_budget/budget_file): its
## average ms over the last `window` frames against its budget, the worst as
## a tick; amber from 80 % of the budget, red over it (by more than 2 %:
## vsync's 8.33 ms isn't over an 8.3 ms budget). Plus the frame time,
## hitches (frames over 33 ms, and over twice the average) and
## dump_csv() of the last 300 frames.
## The game marks a system: FrameBudget.begin(&"name") ... FrameBudget.end(&"name")
## (the static class in frame_budget_marks.gd; main thread; the same name may
## run many times a frame: the times add up). Off, they return at once. Row sources in the budget file:
##   marker          the row's name, timed by begin / end (the default)
##   frame           the frame's wall time
##   process         every node's _process this frame (first to last node)
##   physics         every node's _physics_process this frame (summed over
##                   the frame's ticks; the physics engine's own step not in)
##   monitor:<ID>    a Performance monitor in seconds, as ms (note: the
##                   engine's TIME_* monitors hold one value a second)
##   gpu_total       the main viewport's measured GPU time
##   gpu:<a>,<b>     GPU time from mark a to mark b (FrameBudgetHooks.MARKS,
##                   vp_begin / vp_end: the main viewport's start and end)
##   hook            FrameBudgetHooks.values()[name]
## Runs only in the editor or with frame_budget/launch_flag (--dev-console).
## Totals also go to Performance custom monitors "budget/<name>".
## Traces (the profiler): Ctrl+Shift+F10 records the next trace_seconds
## (default 10; again stops early), trace_next_hitch() keeps a rolling 2 s
## and saves 2 s either side of the next frame over 33 ms, and the launch
## argument --trace=<name> records the whole run (the last trace_max_frames)
## and saves it on quit. Each frame: the rows, every marker span with its
## thread, events (FrameBudget.event) and memory; saved to
## user://traces/<name>.trace (FrameTrace), opened in the editor's Traces dock.
## See addons/frame_budget/README.md.

signal toggled(on: bool)
signal trace_saved(path: String)

const KEEP := 300 # frames kept for the CSV
const HITCH_MS := 33.0
const DRAW_HZ := 4.0
const W := 380.0
const ROW_H := 17.0
const GREEN := Color(0.45, 0.85, 0.5)
const AMBER := Color(1.0, 0.72, 0.3)
const RED := Color(1.0, 0.42, 0.38)
const DIM := Color(0.62, 0.64, 0.68)

var hooks: FrameBudgetHooks
var enabled := false
var is_open := false
## Rows: [{name, label, budget, source}], in the budget file's order.
var rows: Array[Dictionary] = []
## The last KEEP frames: {name: ms} each, plus "frame".
var frames: Array[Dictionary] = []
## name -> {avg, worst, budget, state ("ok" / "warn" / "over" / "n/a")}
var stats := {}
var hitches := 0 # frames over HITCH_MS since opened
var stutters := 0 # frames over twice the average since opened

var _on := false
var _last_us := 0
var _draw_left := 0.0
var _canvas: Control
var _monitors := {}
var _proc_t0 := 0
var _phys_t0 := 0
var _phys_us := 0
var _tail: Node
var _plan: Array = [] # rows compiled: [kind, key, a, b]; rebuilt when rows change
var _plan_for := -1
var _has_gpu := false
## The trace being recorded ({} when none): {name, mode ("seconds" / "hitch" /
## "run"), seconds, frames, lanes {thread id: lane}, t0, hitch_at}.
var trace := {}
var _note := ""
var _note_left := 0.0

enum { K_MARKER, K_FRAME, K_PROCESS, K_PHYSICS, K_MONITOR, K_GPU_TOTAL, K_GPU, K_HOOK, K_NONE }


## Runs last in each frame's _process and _physics_process (priority 1000):
## closes the spans FrameBudget opened first (priority -1000).
class Tail extends Node:
	var fb

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		process_priority = 1000
		process_physics_priority = 1000

	func _physics_process(_d: float) -> void:
		fb._phys_us += Time.get_ticks_usec() - fb._phys_t0

	func _process(d: float) -> void:
		fb._end_frame(d)


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("frame_budget/" + key, default)


static func allowed() -> bool:
	if OS.has_feature("editor"):
		return true
	var flag := str(setting("launch_flag", "--dev-console"))
	return flag != "" and (flag in OS.get_cmdline_user_args() or flag in OS.get_cmdline_args())


func _ready() -> void:
	layer = 97 # under the dev console (99) and hand tests (100)
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000 # first: opens the frame's spans (Tail closes them)
	process_physics_priority = -1000
	enabled = allowed()
	set_process(false)
	set_physics_process(false)
	set_process_input(enabled)
	if not enabled:
		return
	hooks = _make_hooks()
	load_rows()
	for a in Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args()):
		if str(a).begins_with("--trace="):
			start_trace.call_deferred(str(a).trim_prefix("--trace="), 0.0, "run")
			break


func _make_hooks() -> FrameBudgetHooks:
	var path := str(setting("hooks_script", ""))
	var h: FrameBudgetHooks = null
	if path != "" and ResourceLoader.exists(path):
		var s := load(path) as Script
		if s:
			h = s.new() as FrameBudgetHooks
	if h == null:
		h = FrameBudgetHooks.new()
	h.fb = self
	return h


## Reads the budget file. Without one: the frame and the engine's process /
## physics time.
func load_rows(path := "") -> void:
	rows.clear()
	_plan_for = -1
	var cfg := ConfigFile.new()
	if path == "":
		path = str(setting("budget_file", "res://frame_budget.cfg"))
	if cfg.load(path) != OK:
		rows = [{"name": "frame", "label": "Frame", "budget": 16.7, "source": "frame"},
			{"name": "cpu_process", "label": "Scripts: _process", "budget": 4.0, "source": "process"},
			{"name": "cpu_physics", "label": "Scripts: _physics_process", "budget": 2.0, "source": "physics"}]
		return
	for n in cfg.get_sections():
		rows.append({"name": n, "label": str(cfg.get_value(n, "label", n)), "budget": float(cfg.get_value(n, "budget", 1.0)),
			"source": str(cfg.get_value(n, "source", "marker"))})


# ------------------------------------------------------------------ markers

## The same as FrameBudget.begin / end (the static markers).
func begin(name: StringName) -> void:
	FrameBudget.begin(name)


func end(name: StringName) -> void:
	FrameBudget.end(name)


## Starts or stops collecting without the overlay (for tools and checks).
func collect(on: bool) -> void:
	if on == _on:
		return
	_on = on
	FrameBudget.on = on
	FrameBudget.reset()
	set_process(on)
	set_physics_process(on)
	if _tail == null:
		_tail = Tail.new()
		_tail.name = "Tail"
		_tail.fb = self
		add_child(_tail)
	_tail.set_process(on)
	_tail.set_physics_process(on)
	_phys_us = 0
	_last_us = Time.get_ticks_usec()
	var vp := get_viewport().get_viewport_rid()
	if _gpu_rows():
		RenderingServer.viewport_set_measure_render_time(vp, on)
		hooks.marks(on)
	if on:
		frames.clear()
		hitches = 0
		stutters = 0
		for r in rows:
			var id: String = "budget/" + str(r["name"])
			if not Performance.has_custom_monitor(id):
				Performance.add_custom_monitor(id, func(): return stats.get(r["name"], {}).get("avg", 0.0))
				_monitors[id] = true


func _exit_tree() -> void:
	# a monitor's callable left pointing at a freed autoload crashes the quit
	for id in _monitors:
		if Performance.has_custom_monitor(id):
			Performance.remove_custom_monitor(id)
	_monitors.clear()
	if not trace.is_empty():
		stop_trace()
	FrameBudget.on = false
	FrameBudget.tracing = false
	if _on and _gpu_rows():
		hooks.marks(false)


func _gpu_rows() -> bool:
	_compile()
	return _has_gpu


## Parses the rows' sources once (not every frame).
func _compile() -> void:
	if _plan_for == rows.size() and _plan.size() == rows.size():
		return
	_plan.clear()
	_has_gpu = false
	for r in rows:
		var src: String = r["source"]
		var n: String = r["name"]
		var p: Array = [K_NONE, n, null, null]
		match src:
			"marker": p = [K_MARKER, StringName(n), null, null]
			"frame": p[0] = K_FRAME
			"process": p[0] = K_PROCESS
			"physics": p[0] = K_PHYSICS
			"gpu_total": p[0] = K_GPU_TOTAL
			"hook": p[0] = K_HOOK
			_:
				if src.begins_with("monitor:"):
					p = [K_MONITOR, n, ClassDB.class_get_integer_constant(&"Performance", StringName(src.trim_prefix("monitor:"))), null]
				elif src.begins_with("gpu:") and src.trim_prefix("gpu:").split(",").size() == 2:
					var ab := src.trim_prefix("gpu:").split(",")
					p = [K_GPU, n, ab[0], ab[1]]
		if p[0] == K_GPU or p[0] == K_GPU_TOTAL:
			_has_gpu = true
		_plan.append(p)
	_plan_for = rows.size()


# ------------------------------------------------------------------ per frame

func _physics_process(_d: float) -> void:
	_phys_t0 = Time.get_ticks_usec()


func _process(_d: float) -> void:
	_proc_t0 = Time.get_ticks_usec()


## Builds the frame's record (Tail, last in the frame): this frame's markers,
## its _process and _physics_process spans.
func _end_frame(_d: float) -> void:
	var now := Time.get_ticks_usec()
	var start := _last_us
	var rec := {"frame": (now - _last_us) / 1000.0}
	_last_us = now
	var proc_ms := (now - _proc_t0) / 1000.0
	var phys_ms := _phys_us / 1000.0
	_phys_us = 0
	_compile()
	var gpu := _gpu_frame() if _has_gpu else {}
	var extra := {}
	var acc := FrameBudget.acc
	for p in _plan:
		var v: float = NAN
		match p[0]:
			K_MARKER:
				v = acc.get(p[1], 0) / 1000.0
			K_FRAME:
				v = rec["frame"]
			K_PROCESS:
				v = proc_ms
			K_PHYSICS:
				v = phys_ms
			K_MONITOR:
				v = Performance.get_monitor(p[2]) * 1000.0
			K_GPU_TOTAL:
				v = gpu.get("total", NAN)
			K_GPU:
				if gpu.has(p[2]) and gpu.has(p[3]):
					v = maxf(float(gpu[p[3]]) - float(gpu[p[2]]), 0.0)
			K_HOOK:
				if extra.is_empty():
					extra = hooks.values()
				v = float(extra.get(str(p[1]), NAN))
		rec[str(p[1])] = v
	FrameBudget.acc.clear()
	if not trace.is_empty():
		_trace_frame(rec, start, now)
	frames.append(rec)
	if frames.size() > KEEP:
		frames.pop_front()
	_draw_left -= _d
	if _draw_left <= 0.0:
		_draw_left = 1.0 / DRAW_HZ
		update_stats()
		if _has_gpu:
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
			hooks.marks(true)
		if _canvas and _canvas.visible:
			_canvas.queue_redraw()
	if frames.size() > 10:
		var avg: float = stats["frame"]["avg"] if stats.has("frame") else 0.0
		if rec["frame"] > HITCH_MS:
			hitches += 1
		elif avg > 0.0 and rec["frame"] > 2.0 * avg:
			stutters += 1


## The main viewport's GPU marks of the last measured frame: mark -> ms from
## vp_begin, plus "total". {} without a RenderingDevice.
func _gpu_frame() -> Dictionary:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return {}
	var out := {"total": RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())}
	var tag := str(get_viewport().get_viewport_rid().get_id())
	var t0 := -1.0
	for k in rd.get_captured_timestamps_count():
		var nm := rd.get_captured_timestamp_name(k)
		var t := rd.get_captured_timestamp_gpu_time(k) / 1e6
		if nm == "vp_begin_" + tag:
			t0 = t
			out["vp_begin"] = 0.0
		elif t0 >= 0.0:
			if nm == "vp_end_" + tag:
				out["vp_end"] = t - t0
				break
			if nm.begins_with("m_") and not out.has(nm):
				out[nm] = t - t0
	return out


## Averages and worst over the last `window` frames.
func update_stats() -> void:
	var n := mini(int(setting("window", 60)), frames.size())
	stats = {}
	var budgets := {"frame": 0.0}
	for r in rows:
		budgets[r["name"]] = r["budget"]
	var lo := frames.size() - n
	for k in budgets:
		var sum := 0.0
		var worst := 0.0
		var got := 0
		for i in range(lo, frames.size()):
			var v: float = frames[i].get(k, NAN)
			if is_nan(v):
				continue
			sum += v
			worst = maxf(worst, v)
			got += 1
		var budget: float = budgets[k]
		var avg := sum / got if got else NAN
		var state := "n/a" if got == 0 else ("over" if avg > budget * 1.02 and budget > 0.0 else ("warn" if avg > 0.8 * budget and budget > 0.0 else "ok"))
		stats[k] = {"avg": avg, "worst": worst, "budget": budget, "state": state}


## Writes the kept frames (up to 300) as CSV; returns the path.
func dump_csv(path := "") -> String:
	if path == "":
		DirAccess.make_dir_recursive_absolute("user://frame_budget")
		path = "user://frame_budget/%s.csv" % Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	var names: Array = ["frame"]
	for r in rows:
		if r["name"] != "frame":
			names.append(r["name"])
	f.store_line(",".join(names))
	for rec in frames:
		f.store_line(",".join(names.map(func(k): var v: float = rec.get(k, NAN); return "" if is_nan(v) else "%.3f" % v)))
	f.close()
	print("FRAME BUDGET csv: ", ProjectSettings.globalize_path(path))
	return path


# ------------------------------------------------------------------ overlay

func _input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	var key := int(setting("key", KEY_F10))
	if (k.keycode == key or k.physical_keycode == key) and k.ctrl_pressed == bool(setting("ctrl", true)) and not k.shift_pressed and not k.alt_pressed:
		get_viewport().set_input_as_handled()
		toggle()
	elif (k.keycode == key or k.physical_keycode == key) and k.ctrl_pressed and k.shift_pressed and not k.alt_pressed:
		get_viewport().set_input_as_handled()
		if trace.is_empty():
			start_trace()
		else:
			stop_trace()


func toggle() -> void:
	show_overlay(not is_open)


func show_overlay(on: bool) -> void:
	if not enabled or on == is_open:
		return
	is_open = on
	if on:
		load_rows()
		_build()
	_refresh()
	if on:
		update_stats()
		_canvas.queue_redraw()
	toggled.emit(on)


## Collects while the overlay is open or a trace records; the canvas shows
## for either (the REC line).
func _refresh() -> void:
	collect(is_open or not trace.is_empty())
	_build()
	_canvas.visible = is_open or not trace.is_empty() or _note_left > 0.0
	_canvas.queue_redraw()


# ------------------------------------------------------------------ traces

## Starts recording a trace. seconds 0 = the trace_seconds setting (10).
## mode "seconds" (stops itself), "hitch" (see trace_next_hitch), "run"
## (until stop_trace() or quit; keeps the last trace_max_frames).
func start_trace(name := "", seconds := 0.0, mode := "seconds") -> void:
	if not enabled:
		return
	if not trace.is_empty():
		stop_trace()
	if name == "":
		name = Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	if seconds <= 0.0:
		seconds = float(setting("trace_seconds", 10.0))
	if rows.is_empty():
		load_rows()
	trace = {"name": name.validate_filename(), "mode": mode, "seconds": seconds, "frames": [], "lanes": {OS.get_main_thread_id(): 0},
		"t0": Time.get_ticks_usec(), "hitch_at": -1}
	FrameBudget.reset()
	FrameBudget.tracing = true
	_refresh()
	print("FRAME TRACE recording %s (%s)" % [trace["name"], "until the next hitch" if mode == "hitch" else ("the whole run" if mode == "run" else "%.0f s" % seconds)])


## Keeps the last 2 s and saves 2 s either side of the next frame over 33 ms.
func trace_next_hitch(name := "") -> void:
	start_trace(name if name != "" else "hitch_" + Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_"), 2.0, "hitch")


## Stops and saves the trace; returns its path ("" if none or nothing in it).
func stop_trace() -> String:
	if trace.is_empty():
		return ""
	var t := trace
	trace = {}
	FrameBudget.tracing = false
	FrameBudget.take()
	var path := ""
	if not t["frames"].is_empty():
		var lanes: Array = []
		lanes.resize(t["lanes"].size())
		for tid in t["lanes"]:
			lanes[t["lanes"][tid]] = "main" if tid == OS.get_main_thread_id() else "thread %d" % t["lanes"][tid]
		path = "%s/%s.trace" % [FrameTrace.DIR, t["name"]]
		var header := {"name": t["name"], "date": Time.get_datetime_string_from_system(), "mode": t["mode"],
			"rows": rows.map(func(r): return r["name"]), "labels": rows.map(func(r): return r["label"]),
			"budgets": rows.map(func(r): return r["budget"]), "lanes": lanes,
			"scene": get_tree().current_scene.scene_file_path if get_tree() and get_tree().current_scene else "",
			"machine": {"cpu": OS.get_processor_name(), "gpu": RenderingServer.get_video_adapter_name(), "os": OS.get_name()}}
		if FrameTrace.save(path, header, t["frames"]) != OK:
			path = ""
	if path != "":
		print("FRAME TRACE saved %s (%d frames)" % [ProjectSettings.globalize_path(path), t["frames"].size()])
		_note = "Trace saved: %s (%d frames)" % [path, t["frames"].size()]
		_note_left = 4.0
		if is_inside_tree():
			get_tree().create_timer(4.0, true).timeout.connect(func():
				_note_left = 0.0
				if trace.is_empty():
					_refresh())
		trace_saved.emit(path)
	if is_inside_tree():
		_refresh()
	return path


func _lane(tid: int) -> int:
	var lanes: Dictionary = trace["lanes"]
	if not lanes.has(tid):
		lanes[tid] = lanes.size()
	return lanes[tid]


func _trace_frame(rec: Dictionary, start: int, now: int) -> void:
	var got := FrameBudget.take()
	var spans: Array = []
	for sp in got[0]:
		spans.append([str(sp[0]), snappedf((sp[1] - start) / 1000.0, 0.001), snappedf((sp[2] - sp[1]) / 1000.0, 0.001), _lane(sp[3])])
	var evs: Array = []
	for e in got[1]:
		evs.append([snappedf((e[0] - start) / 1000.0, 0.001), e[1]])
	var vals := {}
	for k in rec:
		var v: float = rec[k]
		if not is_nan(v):
			vals[k] = snappedf(v, 0.001)
	var fr: Array = trace["frames"]
	fr.append({"i": fr.size(), "t": snappedf((start - trace["t0"]) / 1000.0, 0.001), "ms": snappedf(rec["frame"], 0.001), "rows": vals,
		"mem": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1), "spans": spans, "events": evs})
	var age := (now - int(trace["t0"])) / 1e6
	match trace["mode"]:
		"seconds":
			if age >= float(trace["seconds"]):
				stop_trace()
		"run":
			var cap := int(setting("trace_max_frames", 7200))
			if fr.size() > cap:
				fr.pop_front()
		"hitch":
			if int(trace["hitch_at"]) < 0:
				if rec["frame"] > HITCH_MS and fr.size() > 10:
					trace["hitch_at"] = now
					print("FRAME TRACE hitch: %.1f ms" % rec["frame"])
				else:
					while fr.size() > 1 and float(fr[-1]["t"]) - float(fr[0]["t"]) > float(trace["seconds"]) * 1000.0:
						fr.pop_front()
			elif (now - int(trace["hitch_at"])) / 1e6 >= float(trace["seconds"]):
				stop_trace()


func _build() -> void:
	if _canvas:
		return
	_canvas = Control.new()
	_canvas.name = "FrameBudgetOverlay"
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_overlay)
	add_child(_canvas)


func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var size := _canvas.size
	var line := ""
	var line_col := RED
	if not trace.is_empty():
		var age := (Time.get_ticks_usec() - int(trace["t0"])) / 1e6
		match trace["mode"]:
			"seconds": line = "● REC  %s   %.0f / %.0f s   (Ctrl+Shift+F10 stops)" % [trace["name"], age, trace["seconds"]]
			"run": line = "● REC  %s   %.0f s, saved on quit" % [trace["name"], age]
			"hitch": line = "● WAITING FOR A HITCH  (keeping the last 2 s)" if int(trace["hitch_at"]) < 0 else "● HITCH CAUGHT, recording 2 s more"
	elif _note_left > 0.0:
		line = _note
		line_col = GREEN
	if line != "":
		_canvas.draw_string(font, Vector2(size.x - W - 16.0, 140.0), line, HORIZONTAL_ALIGNMENT_LEFT, W, 12, line_col)
	if not is_open:
		return
	var h := 50.0 + ROW_H * rows.size()
	var at := Vector2(size.x - W - 16.0, 150.0)
	_canvas.draw_rect(Rect2(at, Vector2(W, h)), Color(0.06, 0.07, 0.08, 0.82))
	_canvas.draw_rect(Rect2(at, Vector2(W, h)), Color(1, 1, 1, 0.12), false, 1.0)
	var fr: Dictionary = stats.get("frame", {})
	var favg: float = fr.get("avg", 0.0)
	var head := "FRAME BUDGET   %.2f ms  (%d fps)   hitches %d · stutters %d" % [favg, roundi(1000.0 / favg) if favg > 0.0 else 0, hitches, stutters]
	_canvas.draw_string(font, at + Vector2(10, 19), head, HORIZONTAL_ALIGNMENT_LEFT, W - 20, 12, AMBER)
	var bar_x := at.x + 170.0
	var bar_w := 120.0
	var y := at.y + 30.0
	for r in rows:
		var s: Dictionary = stats.get(r["name"], {})
		var state: String = s.get("state", "n/a")
		var col: Color = {"ok": GREEN, "warn": AMBER, "over": RED}.get(state, DIM)
		_canvas.draw_string(font, Vector2(at.x + 10, y + 12), r["label"], HORIZONTAL_ALIGNMENT_LEFT, 156, 11, Color(0.9, 0.9, 0.9) if state != "n/a" else DIM)
		var budget: float = r["budget"]
		var scale := bar_w / (budget * 1.5) if budget > 0.0 else 0.0
		_canvas.draw_rect(Rect2(bar_x, y + 3, bar_w, ROW_H - 6), Color(1, 1, 1, 0.06))
		if state != "n/a":
			var avg: float = s["avg"]
			_canvas.draw_rect(Rect2(bar_x, y + 3, minf(avg * scale, bar_w), ROW_H - 6), col)
			var wx := bar_x + minf(float(s["worst"]) * scale, bar_w)
			_canvas.draw_line(Vector2(wx, y + 1), Vector2(wx, y + ROW_H - 1), Color(1, 1, 1, 0.8), 1.0)
			_canvas.draw_string(font, Vector2(bar_x + bar_w + 8, y + 12), "%.2f / %.1f" % [avg, budget], HORIZONTAL_ALIGNMENT_LEFT, 80, 11, col)
		else:
			_canvas.draw_string(font, Vector2(bar_x + bar_w + 8, y + 12), "— / %.1f" % budget, HORIZONTAL_ALIGNMENT_LEFT, 80, 11, DIM)
		var bx := bar_x + bar_w / 1.5
		_canvas.draw_line(Vector2(bx, y + 1), Vector2(bx, y + ROW_H - 1), Color(1, 1, 1, 0.35), 1.0)
		y += ROW_H
	_canvas.draw_string(font, Vector2(at.x + 10, y + 14), "avg of %d frames, tick = worst, line = budget   ·   Ctrl+F10 hides" % int(setting("window", 60)),
		HORIZONTAL_ALIGNMENT_LEFT, W - 20, 10, DIM)
