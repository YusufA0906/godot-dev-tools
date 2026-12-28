class_name CinemaGuides
extends Control
## Framing guides over the view while the sequencer is open (View menu;
## docs/engineering/cinematic_tools.md#3b). Never in recordings:
## they live on the editor's layer, which is closed then.
##   letterbox    a 2.39:1 frame for widescreen trailers (bars shaded)
##   thirds       rule-of-thirds lines inside the frame
##   safe         action-safe (93 %) and title-safe (90 %) boxes

const SCOPE := 2.39

var letterbox := false
var thirds := false
var safe := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The picture's frame: the whole view, or the 2.39:1 band inside it.
func frame() -> Rect2:
	var sz := get_viewport_rect().size # (the layer may not have laid us out yet)
	var r := Rect2(Vector2.ZERO, sz)
	if letterbox:
		var h := minf(sz.y, sz.x / SCOPE)
		r = Rect2(0.0, (sz.y - h) * 0.5, sz.x, h)
	return r


func _draw() -> void:
	var sz := get_viewport_rect().size
	var f := frame()
	if letterbox and f.position.y > 0.5:
		draw_rect(Rect2(0, 0, sz.x, f.position.y), Color(0, 0, 0, 0.72))
		draw_rect(Rect2(0, f.end.y, sz.x, sz.y - f.end.y), Color(0, 0, 0, 0.72))
		draw_line(Vector2(0, f.position.y), Vector2(sz.x, f.position.y), Color(1, 1, 1, 0.25))
		draw_line(Vector2(0, f.end.y), Vector2(sz.x, f.end.y), Color(1, 1, 1, 0.25))
	if thirds:
		var c := Color(1, 1, 1, 0.35)
		for i: int in [1, 2]:
			var x := f.position.x + f.size.x * i / 3.0
			var y := f.position.y + f.size.y * i / 3.0
			draw_line(Vector2(x, f.position.y), Vector2(x, f.end.y), c)
			draw_line(Vector2(f.position.x, y), Vector2(f.end.x, y), c)
	if safe:
		for m in [[0.93, Color(0.4, 0.9, 1.0, 0.45)], [0.90, Color(1.0, 0.85, 0.3, 0.45)]]:
			var k: float = m[0]
			var r := Rect2(f.position + f.size * (1.0 - k) * 0.5, f.size * k)
			draw_rect(r, m[1], false, 1.0)
