class_name LiveInspector
extends CanvasLayer
## The live inspector (docs/engineering/live_inspector.md), a Unity / UE5-style
## Inspector + Outliner for the running game. Only in runs from the project
## (OS.has_feature("editor")); exported games never make one.
##   F11            open / close (the mouse is free, game input is ignored)
##   click the world   picks what's under the mouse (collision first, then meshes)
##   left panel     the scene tree (search box: by name); right: the selected
##                  node's or resource's properties, grouped like Godot's inspector
##   resources      open with ›; "Settings from" lists the files a node takes
##                  its settings from (for things made at run time)
##   Ctrl+Z / Ctrl+Y   undo / redo; Save: shows the lines each file will change,
##                  then writes them (InspectorSaver: only your edits go in)
## Edits change the game at once; some scripts read a value only when they
## start, so those show after the scene is loaded again.

const KEY := KEY_F11
const LEFT_W := 300.0
const RIGHT_W := 440.0
const REFRESH := 0.25
const MERGE_TIME := 0.6
const MAX_CHILDREN := 400
const MAX_SEARCH := 300
const ORANGE := Color(1.0, 0.62, 0.3)
const DIM := Color(0.55, 0.55, 0.55)

static var is_open := false
static var _inst: LiveInspector

## The object shown, and the way back to the node it was opened from.
var selected: Object
var trail: Array = []
## Unsaved edits: "id:prop" -> {obj, prop, value, original}.
var changes := {}
var _undo: Array = []
var _redo: Array = []
var _paused_by_us := false
var _mouse_before := Input.MOUSE_MODE_VISIBLE
var _refresh_t := 0.0
var _search_t := -1.0
var _rows: Array = [] # {obj, prop, update: Callable, label: Label, focus: Array[Control]}
var _open_sections := {} # "Class:category" -> bool

var _root: Control
var _tree: Tree
var _search: LineEdit
var _pause: CheckBox
var _crumbs: HBoxContainer
var _title: Label
var _where: Label
var _from: HFlowContainer
var _filter: LineEdit
var _props: VBoxContainer
var _status: Label
var _save_btn: Button
var _dialog: PanelContainer
var _dialog_text: RichTextLabel
var _dialog_write: Button
var _pending_plan: Array = []
var _box: MeshInstance3D
var _box_mesh: ImmediateMesh


## Called by GameSettings in runs from the project: one inspector, kept.
static func ensure() -> void:
	if _inst and is_instance_valid(_inst):
		return
	if not OS.has_feature("editor"):
		return
	_inst = LiveInspector.new()
	_inst.name = "LiveInspector"
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child.call_deferred(_inst)


static func instance() -> LiveInspector:
	return _inst if _inst and is_instance_valid(_inst) else null


func _ready() -> void:
	layer = 98 # (under the dev console 99 and the settings menu 100)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func _exit_tree() -> void:
	if is_open:
		close()


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY and not ev.shift_pressed and not ev.ctrl_pressed: # Ctrl+F11: another add-on's key
			toggle()
			get_viewport().set_input_as_handled()
			return
		if not is_open:
			return
		if ev.ctrl_pressed and ev.keycode == KEY_Z and not _text_focus():
			undo()
			get_viewport().set_input_as_handled()
		elif ev.ctrl_pressed and ev.keycode == KEY_Y and not _text_focus():
			redo()
			get_viewport().set_input_as_handled()
		elif ev.keycode == KEY_ESCAPE:
			if _dialog.visible:
				_dialog.visible = false
			elif _text_focus():
				get_viewport().gui_release_focus()
			else:
				close()
			get_viewport().set_input_as_handled()
	elif is_open and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		if get_viewport().gui_get_hovered_control() == null:
			var n := pick_at(ev.position)
			if n:
				select(n)
			_say("Picked %s" % n.name if n else "Nothing there")
			get_viewport().set_input_as_handled()


func _text_focus() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	if is_open:
		return
	var mx := AudioMixerPanel.instance()
	if mx and AudioMixerPanel.is_open:
		mx.close()
	is_open = true
	_root.visible = true
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	DevToolsHooks.set_open(true)
	_fill_tree()
	if selected == null or not is_instance_valid(selected):
		var cs := get_tree().current_scene
		if cs:
			select(cs)
	else:
		_show()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_root.visible = false
	_dialog.visible = false
	_box.visible = false
	DevToolsHooks.set_open(false)
	Input.mouse_mode = _mouse_before
	if _paused_by_us:
		get_tree().paused = false
		_paused_by_us = false
		_pause.set_pressed_no_signal(false)


func _process(delta: float) -> void:
	if not is_open:
		return
	if _search_t >= 0.0:
		_search_t -= delta
		if _search_t < 0.0:
			_fill_tree()
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = REFRESH
		_refresh_values()
	_draw_box()


# --- Selecting -----------------------------------------------------------

## Shows a node or resource. A node starts a new trail; a resource opened
## from the panel is added to it (the crumbs lead back).
func select(o: Object, from_panel := false) -> void:
	if o == null:
		return
	if o is Node or not from_panel:
		trail = [o]
	else:
		var i := trail.find(o)
		if i != -1:
			trail.resize(i + 1)
		else:
			trail.append(o)
	selected = o
	if o is Node:
		_reveal(o)
	_show()


func _back_to(i: int) -> void:
	trail.resize(i + 1)
	selected = trail[i]
	_show()


## The node under a screen point: the collision hit, or a mesh whose box the
## ray enters nearer (meshes without collision); boxes round the camera skipped.
func pick_at(pos: Vector2) -> Node:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var best: Node = null
	var best_d := INF
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * maxf(cam.far, 1000.0))
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit["collider"] is Node:
		best = hit["collider"]
		best_d = from.distance_to(hit["position"])
	for g in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree() or gi == _box or gi.get_parent() == self:
			continue
		var box: AABB = gi.global_transform * gi.get_aabb()
		if box.has_point(from) or box.size.length() <= 0.0:
			continue
		var p = box.intersects_ray(from, dir)
		if p == null:
			continue
		var d := from.distance_to(p)
		# (a box is looser than the mesh: it wins only when clearly nearer)
		if d + 0.5 < best_d:
			best_d = d
			best = gi
	return best


# --- Outliner ------------------------------------------------------------

func _fill_tree() -> void:
	_tree.clear()
	var top := _tree.create_item()
	var t := _search.text.strip_edges()
	if t != "":
		var found := get_tree().root.find_children("*" + t + "*", "", true, false)
		var n := 0
		for f in found:
			if f == self or is_ancestor_of(f):
				continue
			var it := _tree.create_item(top)
			it.set_text(0, "%s  · %s" % [f.name, f.get_class()])
			it.set_tooltip_text(0, str(f.get_path()))
			it.set_metadata(0, f.get_instance_id())
			n += 1
			if n >= MAX_SEARCH:
				var more := _tree.create_item(top)
				more.set_text(0, "… more (narrow the search)")
				more.set_selectable(0, false)
				break
		return
	for c in get_tree().root.get_children():
		if c != self:
			_add_item(top, c)


func _add_item(parent: TreeItem, n: Node) -> TreeItem:
	var it := _tree.create_item(parent)
	var file := ""
	if n.scene_file_path != "":
		file = "  ⧉ " + n.scene_file_path.get_file()
	it.set_text(0, "%s  · %s%s" % [n.name, n.get_class(), file])
	it.set_metadata(0, n.get_instance_id())
	if n.get_child_count() > 0:
		var dummy := _tree.create_item(it)
		dummy.set_text(0, "…")
		dummy.set_metadata(0, 0)
		it.collapsed = true
	return it


func _expand(it: TreeItem) -> void:
	var first := it.get_first_child()
	if first == null or first.get_metadata(0) != 0:
		return
	first.free()
	var n := instance_from_id(it.get_metadata(0)) as Node
	if n == null:
		return
	var k := 0
	for c in n.get_children():
		_add_item(it, c)
		k += 1
		if k >= MAX_CHILDREN:
			var more := _tree.create_item(it)
			more.set_text(0, "… %d more (use the search)" % (n.get_child_count() - k))
			more.set_selectable(0, false)
			break


## Opens the tree down to a node and selects it there.
func _reveal(n: Node) -> void:
	if _tree == null or _search.text.strip_edges() != "":
		return
	var chain: Array[Node] = []
	var at := n
	while at and at != get_tree().root:
		chain.push_front(at)
		at = at.get_parent()
	var it := _tree.get_root()
	if it == null:
		return
	for c in chain:
		var found: TreeItem = null
		var ch := it.get_first_child()
		while ch:
			if ch.get_metadata(0) is int and ch.get_metadata(0) == c.get_instance_id():
				found = ch
				break
			ch = ch.get_next()
		if found == null:
			return
		if c != n:
			_expand(found)
			found.collapsed = false
		it = found
	it.select(0)
	_tree.scroll_to_item(it)


func _on_tree_selected() -> void:
	var it := _tree.get_selected()
	if it == null or not it.get_metadata(0) is int or it.get_metadata(0) == 0:
		return
	var n := instance_from_id(it.get_metadata(0)) as Node
	if n and n != selected:
		trail = [n]
		selected = n
		_show()


# --- Properties ----------------------------------------------------------

## Editable properties of an object, in sections: [{name, script, props: [dict]}].
## Script sections first (open), then the built-in classes (most derived first).
static func sections_of(o: Object) -> Array:
	var out: Array = []
	var cur: Dictionary = {}
	var group := ""
	for p in o.get_property_list():
		var u: int = p["usage"]
		if u & PROPERTY_USAGE_CATEGORY:
			cur = {"name": p["name"], "script": String(p["hint_string"]).ends_with(".gd") or String(p["name"]).ends_with(".gd"), "props": []}
			out.append(cur)
			group = ""
			continue
		if u & PROPERTY_USAGE_GROUP:
			group = p["hint_string"]
			continue
		if u & PROPERTY_USAGE_SUBGROUP:
			continue
		if not (u & PROPERTY_USAGE_EDITOR) or cur.is_empty():
			continue
		var n: String = p["name"]
		if n in ["script", "resource_path", "resource_scene_unique_id"] or n.begins_with("metadata/"):
			continue
		var q: Dictionary = p.duplicate()
		q["group"] = group
		cur["props"].append(q)
	out = out.filter(func(s): return not s["props"].is_empty())
	var scripts := out.filter(func(s): return s["script"])
	var built := out.filter(func(s): return not s["script"])
	built.reverse()
	return scripts + built


func _show() -> void:
	for c in _props.get_children():
		c.queue_free()
	_rows.clear()
	for c in _crumbs.get_children():
		c.queue_free()
	for c in _from.get_children():
		c.queue_free()
	if selected == null or not is_instance_valid(selected):
		_title.text = "Nothing selected"
		_where.text = "Click something in the world, or pick it in the tree."
		return
	for i in trail.size():
		var o: Object = trail[i]
		if not is_instance_valid(o):
			continue
		var b := _flat(_short(o), func(): _back_to(i))
		b.disabled = i == trail.size() - 1
		_crumbs.add_child(b)
		if i < trail.size() - 1:
			var sep := Label.new()
			sep.text = "›"
			sep.add_theme_color_override("font_color", DIM)
			_crumbs.add_child(sep)
	_title.text = "%s  · %s" % [_short(selected), selected.get_class()]
	var t := InspectorSaver.target_of(selected)
	if t["kind"] == "":
		_where.text = "Not saved anywhere: %s." % t["why"]
		_where.add_theme_color_override("font_color", Color(0.9, 0.7, 0.4))
	else:
		_where.text = "Saved in %s%s" % [t["file"], "" if t["path"] in ["", "."] else "  (%s)" % t["path"]]
		_where.add_theme_color_override("font_color", DIM)
	if selected is Node:
		var res := InspectorSaver.settings_from(selected)
		if not res.is_empty():
			var l := Label.new()
			l.text = "Settings from:"
			l.add_theme_color_override("font_color", DIM)
			l.add_theme_font_size_override("font_size", 12)
			_from.add_child(l)
			for r in res:
				var b := _flat(r.resource_path.get_file(), func(): select(r, true))
				b.tooltip_text = r.resource_path
				_from.add_child(b)
	var f := _filter.text.strip_edges().to_lower()
	for s in sections_of(selected):
		var key := "%s:%s" % [selected.get_class(), s["name"]]
		var opened: bool = _open_sections.get(key, s["script"] or (sections_of(selected).filter(func(x): return x["script"]).is_empty() and s == sections_of(selected)[0]))
		if f != "":
			opened = true
		var props: Array = s["props"]
		if f != "":
			props = props.filter(func(p): return String(p["name"]).to_lower().contains(f))
			if props.is_empty():
				continue
		var head := Button.new()
		head.text = ("▾ " if opened else "▸ ") + String(s["name"]) + ("" if opened else "  (%d)" % props.size())
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.flat = true
		head.add_theme_color_override("font_color", ORANGE if s["script"] else Color(0.75, 0.8, 0.95))
		head.pressed.connect(func():
			_open_sections[key] = not opened
			_show())
		_props.add_child(head)
		if not opened:
			continue
		var group := ""
		for p in props:
			if p["group"] != group:
				group = p["group"]
				if group != "":
					var g := Label.new()
					g.text = "  " + group
					g.add_theme_color_override("font_color", DIM)
					g.add_theme_font_size_override("font_size", 12)
					_props.add_child(g)
			_props.add_child(_row(selected, p))
	_update_save()


func _short(o: Object) -> String:
	if o is Node:
		return str((o as Node).name)
	if o is Resource:
		var r := o as Resource
		if r.resource_path != "" and not r.resource_path.contains("::"):
			return r.resource_path.get_file()
		return r.resource_name if r.resource_name != "" else r.get_class()
	return o.get_class()


func _row(o: Object, p: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = String(p["name"]).capitalize()
	l.custom_minimum_size = Vector2(160, 0)
	l.clip_text = true
	l.tooltip_text = "%s (%s)\nRight-click: back to the value it had" % [p["name"], type_string(p["type"])]
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	var prop: String = p["name"]
	l.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			revert(o, prop))
	row.add_child(l)
	var r := {"obj": o, "prop": prop, "label": l, "focus": []}
	var ed := _editor(o, p, r)
	ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if p["usage"] & PROPERTY_USAGE_READ_ONLY:
		_disable(ed)
	row.add_child(ed)
	_rows.append(r)
	r["update"].call(o.get(prop))
	_mark_label(r)
	return row


func _disable(c: Control) -> void:
	if c is BaseButton:
		(c as BaseButton).disabled = true
	if c is LineEdit:
		(c as LineEdit).editable = false
	for ch in c.get_children():
		if ch is Control:
			_disable(ch)


## A widget for one property; sets r["update"] (shows a value) and r["focus"].
func _editor(o: Object, p: Dictionary, r: Dictionary) -> Control:
	var prop: String = p["name"]
	var t: int = p["type"]
	var hint: int = p["hint"]
	var hs: String = p["hint_string"]
	match t:
		TYPE_BOOL:
			var cb := CheckBox.new()
			cb.toggled.connect(func(on): edit(o, prop, on))
			r["update"] = func(v): cb.set_pressed_no_signal(bool(v))
			return cb
		TYPE_INT, TYPE_FLOAT:
			if hint == PROPERTY_HINT_ENUM and t == TYPE_INT:
				return _enum_box(o, prop, hs, r)
			return _number(o, prop, t == TYPE_INT, hint, hs, r)
		TYPE_STRING, TYPE_STRING_NAME:
			if hint == PROPERTY_HINT_ENUM:
				var ob := OptionButton.new()
				var names := hs.split(",")
				for n in names:
					ob.add_item(n)
				ob.item_selected.connect(func(i): edit(o, prop, names[i] if t == TYPE_STRING else StringName(names[i])))
				r["update"] = func(v): ob.select(names.find(String(v)))
				return ob
			var le := LineEdit.new()
			le.text_submitted.connect(func(s): edit(o, prop, s if t == TYPE_STRING else StringName(s)))
			le.focus_exited.connect(func(): if String(o.get(prop)) != le.text: edit(o, prop, le.text if t == TYPE_STRING else StringName(le.text)))
			r["update"] = func(v): le.text = String(v)
			r["focus"] = [le]
			return le
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_QUATERNION:
			return _vector(o, prop, t, r)
		TYPE_COLOR:
			var cp := ColorPickerButton.new()
			cp.edit_alpha = hint != PROPERTY_HINT_COLOR_NO_ALPHA
			cp.custom_minimum_size = Vector2(0, 22)
			cp.color_changed.connect(func(c): edit(o, prop, c))
			r["update"] = func(v): cp.color = v
			return cp
		TYPE_OBJECT:
			var b := Button.new()
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.clip_text = true
			r["update"] = func(v):
				if v == null:
					b.text = "<empty>"
					b.disabled = true
				elif v is Resource:
					b.text = "%s  ›" % _short(v)
					b.tooltip_text = (v as Resource).resource_path
					b.disabled = false
				else:
					b.text = "%s  ›" % _short(v)
					b.disabled = false
			b.pressed.connect(func():
				var v = o.get(prop)
				if v is Object:
					select(v, true))
			return b
	var lab := Label.new()
	lab.clip_text = true
	lab.add_theme_color_override("font_color", DIM)
	r["update"] = func(v):
		var s := str(v)
		lab.text = s if s.length() < 80 else s.substr(0, 77) + "…"
		lab.tooltip_text = s.substr(0, 2000)
	return lab


func _enum_box(o: Object, prop: String, hs: String, r: Dictionary) -> Control:
	var ob := OptionButton.new()
	var vals: Array[int] = []
	var next := 0
	for part in hs.split(","):
		var nm := part
		var val := next
		if part.contains(":"):
			nm = part.get_slice(":", 0)
			val = part.get_slice(":", 1).to_int()
		ob.add_item(nm)
		vals.append(val)
		next = val + 1
	ob.item_selected.connect(func(i): edit(o, prop, vals[i]))
	r["update"] = func(v): ob.select(vals.find(int(v)))
	return ob


## A number: typed (Enter), the mouse wheel over it nudges it (Shift ×10,
## Ctrl ÷10), and a slider beside it when the property has a range.
func _number(o: Object, prop: String, is_int: bool, hint: int, hs: String, r: Dictionary) -> Control:
	var box := HBoxContainer.new()
	var le := _num_field(func(): return o.get(prop), func(v): edit(o, prop, v), is_int)
	box.add_child(le)
	r["focus"] = [le]
	var sl: HSlider = null
	if hint == PROPERTY_HINT_RANGE and hs.split(",").size() >= 2:
		var parts := hs.split(",")
		sl = HSlider.new()
		sl.min_value = parts[0].to_float()
		sl.max_value = parts[1].to_float()
		sl.step = parts[2].to_float() if parts.size() > 2 and parts[2].is_valid_float() else (1.0 if is_int else 0.0)
		sl.allow_greater = hs.contains("or_greater")
		sl.allow_lesser = hs.contains("or_less")
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.custom_minimum_size = Vector2(90, 0)
		sl.value_changed.connect(func(v): edit(o, prop, int(v) if is_int else v))
		box.add_child(sl)
		le.size_flags_horizontal = Control.SIZE_FILL
		le.custom_minimum_size = Vector2(80, 0)
	r["update"] = func(v):
		le.text = _num_text(v)
		if sl:
			sl.set_value_no_signal(float(v))
	return box


func _num_field(getter: Callable, setter: Callable, is_int: bool) -> LineEdit:
	var le := LineEdit.new()
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.custom_minimum_size = Vector2(50, 0)
	var apply := func():
		var s := le.text.strip_edges()
		if not (s.is_valid_float() or s.is_valid_int()):
			le.text = _num_text(getter.call())
			return
		var v = s.to_int() if is_int else s.to_float()
		if v != getter.call():
			setter.call(v)
	le.text_submitted.connect(func(_s): apply.call())
	le.focus_exited.connect(apply)
	le.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var v = getter.call()
			var step := 1.0 if is_int else nudge_step(float(v))
			if ev.shift_pressed:
				step *= 10.0
			elif ev.ctrl_pressed and not is_int:
				step *= 0.1
			var nv = float(v) + (step if ev.button_index == MOUSE_BUTTON_WHEEL_UP else -step)
			setter.call(int(nv) if is_int else nv)
			le.text = _num_text(getter.call())
			le.accept_event())
	return le


## The wheel's step for a float: a tenth of its size (0.01 at 0).
static func nudge_step(v: float) -> float:
	if absf(v) < 1e-6:
		return 0.01
	return pow(10.0, floorf(log(absf(v)) / log(10.0)) - 1.0)


static func _num_text(v) -> String:
	if v is int:
		return str(v)
	var f := float(v)
	if f == roundf(f) and absf(f) < 1e9:
		return "%d.0" % roundi(f)
	return String.num(f, 5)


func _vector(o: Object, prop: String, t: int, r: Dictionary) -> Control:
	var box := HBoxContainer.new()
	var n := {TYPE_VECTOR2: 2, TYPE_VECTOR2I: 2, TYPE_VECTOR3: 3, TYPE_VECTOR3I: 3}.get(t, 4) as int
	var is_int := t in [TYPE_VECTOR2I, TYPE_VECTOR3I]
	var fields: Array[LineEdit] = []
	var axis := ["x", "y", "z", "w"]
	var colours := [Color(1, 0.45, 0.45), Color(0.5, 1, 0.5), Color(0.5, 0.7, 1), Color(0.8, 0.8, 0.8)]
	for i in n:
		var l := Label.new()
		l.text = axis[i]
		l.add_theme_color_override("font_color", colours[i])
		box.add_child(l)
		var k := i
		var f := _num_field(func(): return o.get(prop)[k], func(v):
			var vec = o.get(prop)
			vec[k] = v
			edit(o, prop, vec), is_int)
		f.custom_minimum_size = Vector2(40, 0)
		box.add_child(f)
		fields.append(f)
	r["focus"] = fields
	r["update"] = func(v):
		for i in n:
			fields[i].text = _num_text(v[i])
	return box


func _refresh_values() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	for r in _rows:
		if not is_instance_valid(r["obj"]):
			continue
		if focus and focus in r["focus"]:
			continue
		r["update"].call(r["obj"].get(r["prop"]))
		_mark_label(r)


func _mark_label(r: Dictionary) -> void:
	var on := changes.has(_key(r["obj"], r["prop"]))
	(r["label"] as Label).add_theme_color_override("font_color", ORANGE if on else Color(0.85, 0.85, 0.85))


# --- Editing, undo -------------------------------------------------------

static func _key(o: Object, prop: String) -> String:
	return "%d:%s" % [o.get_instance_id(), prop]


## Sets a property now and keeps it as an unsaved edit (with undo). Quick
## changes of the same property (a drag, the wheel) make one undo step.
func edit(o: Object, prop: String, value) -> void:
	var before = o.get(prop)
	if typeof(before) == typeof(value) and before == value:
		return
	o.set(prop, value)
	var after = o.get(prop)
	var now := Time.get_ticks_msec() / 1000.0
	var last: Dictionary = _undo.back() if not _undo.is_empty() else {}
	if not last.is_empty() and last["obj"] == o and last["prop"] == prop and now - last["t"] < MERGE_TIME:
		last["after"] = after
		last["t"] = now
	else:
		_undo.append({"obj": o, "prop": prop, "before": before, "after": after, "t": now})
	_redo.clear()
	_note(o, prop, before, after)
	_update_save()


func _note(o: Object, prop: String, before, after) -> void:
	var k := _key(o, prop)
	var original = changes[k]["original"] if changes.has(k) else before
	if typeof(original) == typeof(after) and original == after:
		changes.erase(k)
	else:
		changes[k] = {"obj": o, "prop": prop, "value": after, "original": original}


func undo() -> void:
	while not _undo.is_empty():
		var u: Dictionary = _undo.pop_back()
		if not is_instance_valid(u["obj"]):
			continue
		u["obj"].set(u["prop"], u["before"])
		_note(u["obj"], u["prop"], u["after"], u["before"])
		_redo.append(u)
		_say("Undo %s" % u["prop"])
		break
	_after_edit()


func redo() -> void:
	while not _redo.is_empty():
		var u: Dictionary = _redo.pop_back()
		if not is_instance_valid(u["obj"]):
			continue
		u["obj"].set(u["prop"], u["after"])
		_note(u["obj"], u["prop"], u["before"], u["after"])
		u["t"] = 0.0
		_undo.append(u)
		_say("Redo %s" % u["prop"])
		break
	_after_edit()


## Puts one property back to the value it had before any edit.
func revert(o: Object, prop: String) -> void:
	var k := _key(o, prop)
	if not changes.has(k):
		return
	edit(o, prop, changes[k]["original"])
	_after_edit()


func revert_all() -> void:
	for k in changes.keys():
		var c: Dictionary = changes[k]
		if is_instance_valid(c["obj"]):
			edit(c["obj"], c["prop"], c["original"])
	changes.clear()
	_after_edit()


func _after_edit() -> void:
	_refresh_values()
	_update_save()


func _update_save() -> void:
	var n := 0
	for k in changes:
		if is_instance_valid(changes[k]["obj"]):
			n += 1
	_save_btn.text = "Save (%d)" % n
	_save_btn.disabled = n == 0


# --- Saving --------------------------------------------------------------

## Shows what saving would change (per file, the changed lines); Write does it.
func save_preview() -> void:
	var list: Array = []
	for k in changes:
		if is_instance_valid(changes[k]["obj"]):
			list.append(changes[k])
	_pending_plan = InspectorSaver.plan(list)
	var txt := ""
	var ok := 0
	for e in _pending_plan:
		if e["error"] != "":
			txt += "[color=#e0a060]✗ %s[/color]\n" % e["error"]
			continue
		ok += 1
		txt += "[b]%s[/b]  (%d lines)\n" % [e["file"], e["diff"].size()]
		for i in mini(e["diff"].size(), 40):
			var l: String = e["diff"][i]
			txt += "[color=%s]%s[/color]\n" % ["#f08080" if l.begins_with("-") else "#90e090", l.replace("[", "[lb]")]
		if e["diff"].size() > 40:
			txt += "… %d more\n" % (e["diff"].size() - 40)
		txt += "\n"
	_dialog_text.text = txt
	_dialog_write.text = "Write %d file%s" % [ok, "" if ok == 1 else "s"]
	_dialog_write.disabled = ok == 0
	_dialog.visible = true


func save_write() -> PackedStringArray:
	var done := InspectorSaver.write(_pending_plan)
	for k in changes.keys():
		var t := InspectorSaver.target_of(changes[k]["obj"])
		if t["file"] in done:
			changes.erase(k)
	_dialog.visible = false
	_pending_plan = []
	_say("Saved %s" % ", ".join(done) if not done.is_empty() else "Nothing saved")
	_after_edit()
	return done


# --- Selection box -------------------------------------------------------

func _draw_box() -> void:
	_box_mesh.clear_surfaces()
	var n := selected as Node3D
	if n == null or not is_instance_valid(n) or not n.is_inside_tree():
		_box.visible = false
		return
	var box := _bounds(n)
	_box.visible = true
	_box_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var c := [box.position, box.end]
	var p := []
	for k in 8:
		p.append(Vector3(c[k & 1].x, c[(k >> 1) & 1].y, c[(k >> 2) & 1].z))
	for e in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		_box_mesh.surface_add_vertex(p[e[0]])
		_box_mesh.surface_add_vertex(p[e[1]])
	_box_mesh.surface_end()


## A node's box in the world: its own mesh, else its meshes' (up to 200), else
## a 1 m box round it.
static func _bounds(n: Node3D) -> AABB:
	if n is VisualInstance3D and (n as VisualInstance3D).get_aabb().size != Vector3.ZERO:
		return n.global_transform * (n as VisualInstance3D).get_aabb()
	var box := AABB()
	var any := false
	var k := 0
	for v in n.find_children("*", "VisualInstance3D", true, false):
		var vi := v as VisualInstance3D
		if not vi.is_visible_in_tree():
			continue
		var b: AABB = vi.global_transform * vi.get_aabb()
		box = b if not any else box.merge(b)
		any = true
		k += 1
		if k >= 200:
			break
	if not any:
		return AABB(n.global_position - Vector3.ONE * 0.5, Vector3.ONE)
	return box


# --- Building ------------------------------------------------------------

func _say(s: String) -> void:
	_status.text = s


func _flat(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(cb)
	return b


func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.11, 0.11, 0.12, 0.96)
	s.border_color = Color(0.28, 0.28, 0.3)
	s.set_border_width_all(1)
	s.set_content_margin_all(8)
	return s


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var th := Theme.new()
	th.default_font_size = 13
	_root.theme = th
	# Left: the outliner.
	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", _panel_style())
	left.anchor_bottom = 1.0
	left.offset_right = LEFT_W
	_root.add_child(left)
	var lv := VBoxContainer.new()
	left.add_child(lv)
	var top := HBoxContainer.new()
	lv.add_child(top)
	var t := Label.new()
	t.text = "INSPECTOR"
	t.add_theme_color_override("font_color", ORANGE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	_pause = CheckBox.new()
	_pause.text = "Pause"
	_pause.tooltip_text = "Pause the game while you look (F11 closes and lets it run again)"
	_pause.toggled.connect(func(on):
		get_tree().paused = on
		_paused_by_us = on)
	top.add_child(_pause)
	var mixer := _flat("Mixer", func():
		var mx := AudioMixerPanel.instance()
		if mx:
			close()
			mx.open())
	mixer.tooltip_text = "The audio mixer and what's playing (Shift+F11)"
	top.add_child(mixer)
	top.add_child(_flat("✕", func(): close()))
	_search = LineEdit.new()
	_search.placeholder_text = "Search nodes by name…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_s): _search_t = 0.3)
	lv.add_child(_search)
	_tree = Tree.new()
	_tree.hide_root = true
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_collapsed.connect(func(it): if not it.collapsed: _expand(it))
	_tree.item_selected.connect(_on_tree_selected)
	lv.add_child(_tree)
	var hint := Label.new()
	hint.text = "Click the world to pick · F11 closes · Shift+F11 mixer"
	hint.add_theme_color_override("font_color", DIM)
	hint.add_theme_font_size_override("font_size", 11)
	lv.add_child(hint)
	# Right: the properties.
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", _panel_style())
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.anchor_bottom = 1.0
	right.offset_left = -RIGHT_W
	_root.add_child(right)
	var rv := VBoxContainer.new()
	right.add_child(rv)
	_crumbs = HBoxContainer.new()
	rv.add_child(_crumbs)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 15)
	_title.clip_text = true
	rv.add_child(_title)
	_where = Label.new()
	_where.add_theme_font_size_override("font_size", 12)
	_where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_where.custom_minimum_size = Vector2(RIGHT_W - 20.0, 0)
	rv.add_child(_where)
	_from = HFlowContainer.new()
	rv.add_child(_from)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter properties…"
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_s): _show())
	rv.add_child(_filter)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(scroll)
	_props = VBoxContainer.new()
	_props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_props)
	var foot := HBoxContainer.new()
	rv.add_child(foot)
	var b_undo := Button.new()
	b_undo.text = "Undo"
	b_undo.tooltip_text = "Ctrl+Z"
	b_undo.pressed.connect(undo)
	foot.add_child(b_undo)
	var b_redo := Button.new()
	b_redo.text = "Redo"
	b_redo.tooltip_text = "Ctrl+Y"
	b_redo.pressed.connect(redo)
	foot.add_child(b_redo)
	var b_rev := Button.new()
	b_rev.text = "Revert all"
	b_rev.tooltip_text = "Put every edited value back (right-click a name: just that one)"
	b_rev.pressed.connect(revert_all)
	foot.add_child(b_rev)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	_save_btn = Button.new()
	_save_btn.text = "Save (0)"
	_save_btn.tooltip_text = "Shows the lines each file will change, then writes them"
	_save_btn.pressed.connect(save_preview)
	foot.add_child(_save_btn)
	_status = Label.new()
	_status.add_theme_color_override("font_color", DIM)
	_status.add_theme_font_size_override("font_size", 12)
	_status.clip_text = true
	rv.add_child(_status)
	# The save preview.
	_dialog = PanelContainer.new()
	var ds := _panel_style()
	ds.bg_color.a = 1.0
	ds.border_color = ORANGE.darkened(0.3)
	_dialog.add_theme_stylebox_override("panel", ds)
	_dialog.set_anchors_preset(Control.PRESET_CENTER)
	_dialog.custom_minimum_size = Vector2(620, 380)
	_dialog.offset_left = -310
	_dialog.offset_right = 310
	_dialog.offset_top = -190
	_dialog.offset_bottom = 190
	_dialog.visible = false
	_root.add_child(_dialog)
	var dv := VBoxContainer.new()
	_dialog.add_child(dv)
	var dt := Label.new()
	dt.text = "Save: these lines will change"
	dt.add_theme_color_override("font_color", ORANGE)
	dv.add_child(dt)
	_dialog_text = RichTextLabel.new()
	_dialog_text.bbcode_enabled = true
	_dialog_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dialog_text.add_theme_font_size_override("normal_font_size", 12)
	dv.add_child(_dialog_text)
	var db := HBoxContainer.new()
	db.alignment = BoxContainer.ALIGNMENT_END
	dv.add_child(db)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(func(): _dialog.visible = false)
	db.add_child(cancel)
	_dialog_write = Button.new()
	_dialog_write.pressed.connect(save_write)
	db.add_child(_dialog_write)
	# The selection box (over everything, like the cinema path).
	_box_mesh = ImmediateMesh.new()
	_box = MeshInstance3D.new()
	_box.mesh = _box_mesh
	_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = ORANGE
	m.no_depth_test = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.render_priority = 10
	_box.material_override = m
	_box.visible = false
	add_child(_box)
