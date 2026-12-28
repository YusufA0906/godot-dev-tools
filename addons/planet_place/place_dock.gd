@tool
extends VBoxContainer
## The Planet Place dock: pick a tool (Off / Drop / Scatter), the scene to
## place, the scatter settings; Settle and Re-align act on the selection.
## No editor API: the plugin reads these fields and hands in callables.

signal settle_pressed
signal realign_pressed
signal changed

enum Tool { OFF, DROP, SCATTER }

var tool := Tool.OFF
var selected_file := Callable() # () -> String: the FileSystem's selection

var scene_path: LineEdit
var random_yaw: CheckBox
var count: SpinBox
var radius: SpinBox
var spacing: SpinBox
var max_slope: SpinBox
var scale_min: SpinBox
var scale_max: SpinBox
var seed_box: SpinBox
var status: Label
var _tools: Array[Button] = []


func _ready() -> void:
	name = "Place"
	var row := HBoxContainer.new()
	add_child(row)
	var group := ButtonGroup.new()
	for t in ["Off", "Drop", "Scatter"]:
		var b := Button.new()
		b.text = t
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = t == "Off"
		b.pressed.connect(func(): tool = ["Off", "Drop", "Scatter"].find(t) as Tool; changed.emit())
		row.add_child(b)
		_tools.append(b)
	add_child(_label("Scene to place"))
	var sr := HBoxContainer.new()
	add_child(sr)
	scene_path = LineEdit.new()
	scene_path.placeholder_text = "res://…tscn / .glb"
	scene_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sr.add_child(scene_path)
	var pick := Button.new()
	pick.text = "Selected file"
	pick.tooltip_text = "The scene selected in the FileSystem dock"
	pick.pressed.connect(func(): if selected_file.is_valid(): scene_path.text = selected_file.call())
	sr.add_child(pick)
	random_yaw = CheckBox.new()
	random_yaw.text = "Random turn about up"
	random_yaw.button_pressed = true
	add_child(random_yaw)
	add_child(_label("Scatter"))
	var grid := GridContainer.new()
	grid.columns = 2
	add_child(grid)
	count = _spin(grid, "Count", 1, 500, 1, 12)
	radius = _spin(grid, "Radius m", 0.5, 2000, 0.5, 15)
	spacing = _spin(grid, "Min spacing m", 0, 200, 0.1, 2)
	max_slope = _spin(grid, "Max slope °", 0, 90, 1, 30)
	scale_min = _spin(grid, "Scale min", 0.05, 20, 0.05, 0.8)
	scale_max = _spin(grid, "Scale max", 0.05, 20, 0.05, 1.2)
	seed_box = _spin(grid, "Seed", 0, 999999, 1, 1)
	var ns := Button.new()
	ns.text = "New seed"
	ns.pressed.connect(func(): seed_box.value = randi() % 999999; changed.emit())
	add_child(ns)
	add_child(_label("Selection"))
	var s := Button.new()
	s.text = "Settle base on the ground"
	s.tooltip_text = "Samples the ground under the selected node's footprint, sinks it to the lowest point and reports the biggest gap (the foundation height)"
	s.pressed.connect(func(): settle_pressed.emit())
	add_child(s)
	var r := Button.new()
	r.text = "Re-align upright"
	r.tooltip_text = "Turns the selected nodes so their Y is the ground's up under them"
	r.pressed.connect(func(): realign_pressed.emit())
	add_child(r)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 200 # else, while the tab is unopened, it wraps at 0 px wide and makes the whole editor too tall
	status.text = "Drop: click the ground in the 3D view. Scatter: click to place the dots shown."
	add_child(status)


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(0.65, 0.7, 0.8))
	return l


func _spin(grid: GridContainer, label: String, lo: float, hi: float, step: float, v: float) -> SpinBox:
	grid.add_child(_label(label))
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(_v): changed.emit())
	grid.add_child(s)
	return s


## Picks a tool from code (tests, keys).
func set_tool(t: Tool) -> void:
	tool = t
	_tools[t].button_pressed = true
	changed.emit()
