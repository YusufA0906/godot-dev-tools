class_name PhotoPanel
extends PanelContainer
## Photo mode's panel, on the right: lens, focus, film look, time or sun,
## frame, and taking the photo. Built in code; mouse only (no keyboard
## focus, so the camera keys keep working).

var pm: Node

var _rows := {}                  # key -> HSlider
var _values := {}                # key -> Label (the number)
var _checks := {}                # key -> CheckBox
var _options := {}               # key -> OptionButton
var _units := {}                 # key -> unit text
var _defaults := {}              # key -> the value at the first sync (double click on the name)
var _status: Label
var _box: VBoxContainer
var _syncing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -352.0
	offset_top = 12.0
	offset_bottom = -12.0
	offset_right = -12.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.065, 0.07, 0.82)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	add_theme_stylebox_override("panel", sb)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.custom_minimum_size.x = 290.0
	_box.add_theme_constant_override("separation", 3)
	scroll.add_child(_box)
	_build()
	sync()


func _build() -> void:
	var title := Label.new()
	title.text = "Photo mode"
	title.add_theme_font_size_override("font_size", 20)
	_box.add_child(title)

	_section("Camera")
	_slider("focal_mm", "Focal length", 14.0, 200.0, 1.0, " mm", func(v: float) -> void:
		pm.focal_mm = v
		pm.apply_lens())
	_slider("roll", "Roll", -45.0, 45.0, 0.5, "°", func(v: float) -> void:
		pm.camera.set_roll(v))
	_slider("speed", "Move speed", 0.25, 20.0, 0.25, " m/s", func(v: float) -> void:
		pm.camera.speed = v)
	_button("Back to the start view  (Ctrl+R)", pm.reset_camera)

	_section("Focus")
	_check("dof", "Depth of field", func(on: bool) -> void:
		pm.dof = on
		pm.apply_lens())
	_slider("focus", "Focus distance", 0.2, 500.0, 0.1, " m", func(v: float) -> void:
		pm.focus = v
		pm.apply_lens(), true)
	_slider("focus_depth", "In focus", 0.1, 100.0, 0.1, " m", func(v: float) -> void:
		pm.focus_depth = v
		pm.apply_lens(), true)
	_slider("blur", "Blur", 0.0, 1.0, 0.01, "", func(v: float) -> void:
		pm.blur = v
		pm.apply_lens())
	_button("Focus on the centre (or middle click)", func() -> void:
		if pm.focus_at() < 0.0:
			_status.text = "Nothing in the centre to focus on.")

	_section("Film look")
	_option("look", "Look", PhotoLooks.PRESETS.keys() + ["Custom"], func(i: int) -> void:
		var names: Array = PhotoLooks.PRESETS.keys()
		if i < names.size():
			pm.set_preset(names[i])
			sync())
	for k: Array in PhotoLooks.KEYS:
		var key: String = k[0]
		_slider("look:" + key, k[1], k[2], k[3], 0.01, "", func(v: float) -> void:
			pm.set_look(key, v)
			_sync_look_name())

	var t: Dictionary = pm.hooks.time_info()
	if not t.is_empty():
		_section(str(t.get("section", "Time")))
		_slider("time", str(t.get("name", "Time of day")), float(t.get("min", -12.0)), float(t.get("max", 12.0)),
			float(t.get("step", 0.1)), str(t.get("unit", " h")), func(v: float) -> void:
				pm.set_time(v))
	elif pm.hooks.sun_light():
		_section("Sun")
		_slider("sun_height", "Height", -10.0, 90.0, 0.5, "°", func(v: float) -> void:
			pm.set_sun(v, pm.sun_turn))
		_slider("sun_turn", "Turn", -180.0, 180.0, 1.0, "°", func(v: float) -> void:
			pm.set_sun(pm.sun_height, v))

	_section("Frame")
	_option("aspect", "Crop", pm.ASPECTS.keys(), func(i: int) -> void:
		pm.aspect_name = pm.ASPECTS.keys()[i])
	_check("thirds", "Rule of thirds", func(on: bool) -> void:
		pm.thirds = on)

	_section("Photo")
	var sizes: Array = []
	var screen: Vector2i = pm.screen_px()
	for s: int in pm.SCALES:
		sizes.append("%d×  (%d × %d)" % [s, screen.x * s, screen.y * s])
	_option("scale", "Size", sizes, func(i: int) -> void:
		pm.photo_scale = pm.SCALES[i])
	var take := _button("Take photo  (Enter)", func() -> void:
		pm.take_photo())
	take.add_theme_font_size_override("font_size", 17)
	_button("Open the photos folder", pm.open_photo_folder)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85))
	_status.add_theme_font_size_override("font_size", 13)
	_box.add_child(_status)
	_button("Close  (Esc)", pm.close)


## Puts the current values in every control.
func sync() -> void:
	_syncing = true
	for k: Array in PhotoLooks.KEYS:
		_defaults["look:" + k[0]] = k[4]
	_put("focal_mm", pm.focal_mm)
	if pm.camera:
		_put("roll", pm.camera.roll)
		_put("speed", pm.camera.speed)
	_checks["dof"].button_pressed = pm.dof
	_put("focus", pm.focus)
	_put("focus_depth", pm.focus_depth)
	_put("blur", pm.blur)
	for k in pm.look:
		_put("look:" + k, pm.look[k])
	_sync_look_name()
	_put("time", pm.time_value)
	_put("sun_height", pm.sun_height)
	_put("sun_turn", pm.sun_turn)
	_options["aspect"].select(maxi(pm.ASPECTS.keys().find(pm.aspect_name), 0))
	_checks["thirds"].button_pressed = pm.thirds
	_options["scale"].select(maxi(pm.SCALES.find(pm.photo_scale), 0))
	_syncing = false


func _sync_look_name() -> void:
	var names: Array = PhotoLooks.PRESETS.keys()
	var i := names.find(pm.look_name)
	_options["look"].select(i if i >= 0 else names.size())


func saved(path: String, px: Vector2i) -> void:
	if _status == null:
		return
	_status.text = ("Saved %s  (%d × %d)" % [path.get_file(), px.x, px.y]) if path != "" else "Could not save the photo."


# ------------------------------------------------------------------ rows

func _section(text: String) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	_box.add_child(gap)
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.62, 0.7, 0.78))
	_box.add_child(l)


func _slider(key: String, label: String, lo: float, hi: float, step: float, unit: String, on_change: Callable, log_scale := false) -> HSlider:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 104
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var s := HSlider.new()
	s.custom_minimum_size.x = 140
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.exp_edit = log_scale
	s.focus_mode = Control.FOCUS_ALL # (a controller's D-pad moves between rows)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := Label.new()
	v.custom_minimum_size.x = 64
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_size_override("font_size", 13)
	row.add_child(v)
	s.value_changed.connect(func(x: float) -> void:
		v.text = _fmt(x, step) + unit
		if not _syncing:
			on_change.call(x))
	# Double click on the name: back to where it was when photo mode opened
	# (a look's sliders: no effect).
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.tooltip_text = "Double click: reset"
	l.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).double_click and _defaults.has(key):
			s.value = _defaults[key])
	_box.add_child(row)
	_rows[key] = s
	_values[key] = v
	_units[key] = unit
	return s


## Shows a value on a slider without calling its change.
func _put(key: String, value: float) -> void:
	if not _rows.has(key):
		return
	var s: HSlider = _rows[key]
	s.set_value_no_signal(value)
	_values[key].text = _fmt(value, s.step) + str(_units[key])
	if not _defaults.has(key):
		_defaults[key] = value


static func _fmt(x: float, step: float) -> String:
	if step >= 1.0:
		return "%d" % roundi(x)
	if step >= 0.1:
		return "%.1f" % x
	return "%.2f" % x


func _check(key: String, label: String, on_change: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = label
	c.focus_mode = Control.FOCUS_ALL # (a controller's D-pad moves between rows)
	c.add_theme_font_size_override("font_size", 13)
	c.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			on_change.call(on))
	_box.add_child(c)
	_checks[key] = c
	return c


func _option(key: String, label: String, items: Array, on_change: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 104
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var o := OptionButton.new()
	o.clip_text = true
	o.custom_minimum_size.x = 120
	o.focus_mode = Control.FOCUS_ALL # (a controller's D-pad moves between rows)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.add_theme_font_size_override("font_size", 13)
	for it in items:
		o.add_item(str(it))
	o.item_selected.connect(func(i: int) -> void:
		if not _syncing:
			on_change.call(i))
	row.add_child(o)
	_box.add_child(row)
	_options[key] = o
	return o


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.clip_text = true
	b.focus_mode = Control.FOCUS_ALL # (a controller's D-pad moves between rows)
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(on_press)
	_box.add_child(b)
	return b


## A controller's D-pad with nothing selected selects the panel's first row
## (then Godot's own focus: up / down rows, left / right a slider, A presses).
func _unhandled_input(ev: InputEvent) -> void:
	if not is_visible_in_tree() or get_viewport().gui_get_focus_owner() != null:
		return
	if ev is InputEventJoypadButton and ev.pressed and ev.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN] \
			or ev is InputEventAction and ev.pressed and ev.action in ["ui_up", "ui_down"]:
		for c in _box.find_children("*", "Control", true, false):
			var k := c as Control
			if k.focus_mode == Control.FOCUS_ALL and k.is_visible_in_tree():
				k.grab_focus()
				get_viewport().set_input_as_handled()
				return
