@tool
extends VBoxContainer
## The Checks dock (bottom panel): the project's checks grouped by name, run
## side by side through TestRunner. Run shown (the filter's), Run selected
## (rows, or whole groups), Rerun failed, Stop. Click a row for its log (live
## while it runs). No editor API, so a plain scene can show it too.

const COLORS := {"pass": Color(0.45, 0.85, 0.5), "fail": Color(1.0, 0.42, 0.38), "running": Color(1.0, 0.72, 0.3),
	"queued": Color(0.62, 0.64, 0.68), "": Color(0.85, 0.85, 0.85)}
const WORDS := {"pass": "PASS", "fail": "FAIL", "running": "running", "queued": "queued", "": ""}

var runner := TestRunner.new()
var _tree: Tree
var _log: TextEdit
var _filter: LineEdit
var _status: Label
var _items := {} # key -> TreeItem
var _shown_key := ""
var _log_dirty := false
var _t0 := 0


func _ready() -> void:
	custom_minimum_size = Vector2(0, 260)
	var bar := HBoxContainer.new()
	add_child(bar)
	bar.add_child(_button("Run shown", run_shown, "Runs every check the filter shows"))
	bar.add_child(_button("Run selected", run_selected, "Runs the selected rows (a group row: all of it)"))
	bar.add_child(_button("Rerun failed", rerun_failed, "Runs the checks that failed last time"))
	bar.add_child(_button("Stop", func(): runner.stop_all(), "Stops every running check"))
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter: names, space-separated (e.g. jet ship_)"
	_filter.custom_minimum_size = Vector2(300, 0)
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_t): _fill())
	bar.add_child(_filter)
	bar.add_child(_button("Refresh", refresh, "Looks for new check scripts"))
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.clip_text = true
	bar.add_child(_status)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 520
	add_child(split)
	_tree = Tree.new()
	_tree.columns = 3
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_MULTI
	_tree.set_column_expand(0, true)
	_tree.set_column_expand(1, false)
	_tree.set_column_custom_minimum_width(1, 64)
	_tree.set_column_expand(2, false)
	_tree.set_column_custom_minimum_width(2, 56)
	_tree.custom_minimum_size = Vector2(380, 0)
	_tree.multi_selected.connect(func(item, _c, sel): if sel: _show_log(item.get_metadata(0)))
	_tree.item_activated.connect(func(): var it := _tree.get_selected(); if it and it.get_metadata(0): runner.start([it.get_metadata(0)]))
	split.add_child(_tree)
	_log = TextEdit.new()
	_log.editable = false
	_log.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_log.placeholder_text = "Pick a check to see its log."
	split.add_child(_log)
	runner.changed.connect(_on_changed)
	runner.finished.connect(_on_finished)
	refresh()


func _button(text: String, action: Callable, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(action)
	return b


func refresh() -> void:
	runner.discover()
	_fill()


func _process(_d: float) -> void:
	if not runner.busy():
		return
	runner.poll()
	for k in _items:
		var r: Dictionary = runner.runs[k]
		if r["status"] == "running":
			_items[k].set_text(2, "%d s" % int(r["secs"]))
	if _log_dirty and _shown_key != "":
		_log_dirty = false
		_set_log(runner.runs[_shown_key])
	_status_line()


func shown() -> PackedStringArray:
	var words := _filter.text.strip_edges().split(" ", false) if _filter else PackedStringArray()
	var out: PackedStringArray = []
	for k in runner.order:
		if words.is_empty() or Array(words).any(func(w): return k.contains(w)):
			out.append(k)
	return out


func run_shown() -> void:
	_go(shown())


func run_selected() -> void:
	var keys: PackedStringArray = []
	var it := _tree.get_next_selected(null)
	while it:
		var k = it.get_metadata(0)
		if k:
			keys.append(k)
		else:
			for c in it.get_children():
				keys.append(c.get_metadata(0))
		it = _tree.get_next_selected(it)
	_go(keys)


func rerun_failed() -> void:
	_go(runner.failed())


func _go(keys: PackedStringArray) -> void:
	if keys.is_empty():
		return
	if not runner.busy():
		_t0 = Time.get_ticks_msec()
		var others := runner.other_godots()
		if others > 0:
			push_warning("Checks: %d other Godot process%s running: times will read slow (results are still right)." % [others, "es" if others > 1 else ""])
			_status.set_meta(&"warn", "%d other Godot running: times read slow" % others)
		else:
			_status.remove_meta(&"warn")
	runner.start(keys)
	_status_line()


func _fill() -> void:
	if _tree == null:
		return
	_tree.clear()
	_items.clear()
	var root := _tree.create_item()
	var groups := {}
	for k in shown():
		var g: String = runner.runs[k]["group"]
		if not groups.has(g):
			groups[g] = []
		groups[g].append(k)
	var names := groups.keys()
	names.sort_custom(func(a, b): return a != "other" and (b == "other" or a < b))
	for g in names:
		var gi := _tree.create_item(root)
		gi.set_text(0, "%s  (%d)" % [g, groups[g].size()])
		gi.set_custom_color(0, Color(1.0, 0.72, 0.3))
		gi.set_metadata(0, "")
		for k in groups[g]:
			var it := _tree.create_item(gi)
			it.set_metadata(0, k)
			_items[k] = it
			_row(k)
	_status_line()


func _row(k: String) -> void:
	var it: TreeItem = _items.get(k)
	if it == null:
		return
	var r: Dictionary = runner.runs[k]
	it.set_text(0, k + ("   [windowed]" if r["windowed"] else ""))
	it.set_text(1, WORDS[r["status"]])
	it.set_custom_color(1, COLORS[r["status"]])
	it.set_text(2, "%d s" % int(r["secs"]) if r["status"] in ["pass", "fail", "running"] else "")
	it.set_tooltip_text(0, r["result"] if r["result"] != "" else r["path"])
	it.set_tooltip_text(1, r["result"])


func _on_changed(k: String) -> void:
	_row(k)
	if k == _shown_key:
		_log_dirty = true


func _on_finished() -> void:
	if _shown_key != "":
		_set_log(runner.runs[_shown_key])
	var f := runner.failed()
	print("Checks: %d run, %d failed%s (%.0f s)" % [_count(["pass", "fail"]), f.size(), (": " + ", ".join(f)) if f else "", (Time.get_ticks_msec() - _t0) / 1000.0])
	_status_line()


func _count(states: Array) -> int:
	var n := 0
	for k in runner.order:
		if runner.runs[k]["status"] in states:
			n += 1
	return n


func _status_line() -> void:
	if _status == null:
		return
	var txt := "%d checks  ·  %d pass  ·  %d fail" % [runner.order.size(), _count(["pass"]), _count(["fail"])]
	if runner.busy():
		txt += "  ·  %d running, %d queued  ·  %d s" % [_count(["running"]), _count(["queued"]), (Time.get_ticks_msec() - _t0) / 1000]
	if _status.has_meta(&"warn"):
		txt = str(_status.get_meta(&"warn")) + "  ·  " + txt
	_status.text = txt
	_status.add_theme_color_override("font_color", COLORS["fail"] if _count(["fail"]) > 0 else Color(0.85, 0.85, 0.85))


func _show_log(k) -> void:
	if not k:
		return
	_shown_key = k
	_set_log(runner.runs[k])


func _set_log(r: Dictionary) -> void:
	var head := "%s   %s   %s\n%s\n\n" % [r["key"], WORDS[r["status"]], r["result"], r["log"] if r["log"] != "" else r["path"]]
	var at_end := _log.get_v_scroll_bar().value >= _log.get_v_scroll_bar().max_value - _log.get_v_scroll_bar().page - 2
	_log.text = head + str(r["out"])
	if at_end or r["status"] == "running":
		_log.scroll_vertical = _log.get_line_count()
