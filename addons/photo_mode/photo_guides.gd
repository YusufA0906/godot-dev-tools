class_name PhotoGuides
extends Control
## Photo mode's frame guides (never in the photo): the aspect crop's bars,
## the rule of thirds, the help line and the distance left.

var pm: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var s := size
	var c: Rect2 = pm.crop_rect(s)
	var r := Rect2(c.position * s, c.size * s)
	var shade := Color(0, 0, 0, 0.62)
	if r.position.y > 0.5:
		draw_rect(Rect2(0, 0, s.x, r.position.y), shade)
		draw_rect(Rect2(0, r.end.y, s.x, s.y - r.end.y), shade)
	if r.position.x > 0.5:
		draw_rect(Rect2(0, 0, r.position.x, s.y), shade)
		draw_rect(Rect2(r.end.x, 0, s.x - r.end.x, s.y), shade)
	if pm.thirds:
		var line := Color(1, 1, 1, 0.35)
		for k in [1.0 / 3.0, 2.0 / 3.0]:
			draw_line(Vector2(r.position.x + r.size.x * k, r.position.y), Vector2(r.position.x + r.size.x * k, r.end.y), line, 1.0)
			draw_line(Vector2(r.position.x, r.position.y + r.size.y * k), Vector2(r.end.x, r.position.y + r.size.y * k), line, 1.0)
	var font := get_theme_default_font()
	var cam: PhotoCamera = pm.camera
	if cam == null:
		return
	var lines := [
		"Hold right mouse: look    WASD: move    Q / E: down / up    Shift: fast    Wheel (looking): speed",
		"Middle click: focus there    Enter: take photo    H: hide panel    Esc: close",
	]
	if pm.pad_used:
		var ps: bool = pm.ps_pad()
		lines = [
			"Left stick: move    Right stick: look    %s: down / up    L3: fast    %s: speed" % [
				"L2 / R2" if ps else "LT / RT", "L1 / R1" if ps else "LB / RB"],
			"D-pad: panel    %s: take photo    %s: hide panel    R3: focus there    %s: reset    %s: close" % [
				"Square" if ps else "X", "Triangle" if ps else "Y", "Share" if ps else "View", "Circle" if ps else "B"],
		]
	var y := s.y - 14.0 - 20.0 * (lines.size() - 1)
	var d := "%.0f / %.0f m   speed %.1f m/s" % [cam.distance_from_start(), cam.max_distance, cam.speed]
	var near_edge := cam.distance_from_start() > cam.max_distance - 0.5
	_text(font, Vector2(16, y - 24), d, Color(1.0, 0.75, 0.4) if near_edge else Color(1, 1, 1, 0.85))
	for l: String in lines:
		_text(font, Vector2(16, y), l, Color(1, 1, 1, 0.85))
		y += 20.0


func _text(font: Font, at: Vector2, t: String, col: Color) -> void:
	draw_string(font, at + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0, 0, 0, 0.7))
	draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
