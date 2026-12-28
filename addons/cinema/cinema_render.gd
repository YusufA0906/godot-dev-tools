class_name CinemaRender
extends PopupPanel
## The render queue (Cinema add-on, addons/cinema/README.md): the sequencer's
## "Render" panel, and the queue file record/render_queue.sh works through.
## A job = a sequence × a preset, with or without motion blur. The queue is
## cinematics/render_queue.txt, one job a line, everything the runner needs
## written out (so the presets live only here):
##   state|sequence|WxH|fps|subframes|mp4 or png|out
## state: queued, rendering, done, failed. The runner renders the queued jobs
## in order, each a separate Godot (Movie Maker is a launch flag), and marks
## them. "Render when I quit" starts it in a console window; it waits for
## the game to close first (rendering beside a running game is slower).

## (a variable so the check can use a scratch queue)
static var queue := ""
const RUNNER := "res://addons/cinema/record/render_queue.sh"


## The queue file: `queue` if set, else render_queue.txt in the sequences folder.
static func queue_file() -> String:
	return queue if queue != "" else CinemaDirector.SEQ_DIR.path_join("render_queue.txt")
const SUBFRAMES := 8
## Label, short name (in the output's name), size, fps, mp4 / png.
const PRESETS := [
	["4K 60 fps (mp4)", "4k60", "3840x2160", 60, "mp4"],
	["1080p 60 fps (mp4)", "1080p60", "1920x1080", 60, "mp4"],
	["1080p 30 fps (mp4)", "1080p30", "1920x1080", 30, "mp4"],
	["PNG frames + WAV, 1080p 60", "png1080p60", "1920x1080", 60, "png"],
	["PNG frames + WAV, 4K 60", "png4k60", "3840x2160", 60, "png"],
]
## Seconds of rendering per rendered frame (sub-frames count), measured
## 2026-12-09 on the RTX 5060 laptop (Ultra; a 3 s orbit: 1080p 8 sub-frames
## 82 s, 4K 8 sub-frames 660 s, start-up and pre-roll included):
## only for the rough time shown in the panel.
const SEC_PER_FRAME_1080 := 0.025
const SEC_PER_FRAME_4K := 0.26

var sequence := ""
var _preset: OptionButton
var _blur: CheckBox
var _list: ItemList
var _info: Label


## A job line for a sequence and a preset (index into PRESETS).
static func job(seq: String, preset: int, blur: bool) -> String:
	var p: Array = PRESETS[preset]
	var name := seq.get_file().get_basename()
	var tag: String = p[1] + ("" if blur else "_noblur")
	var out := "recordings/%s_%s%s" % [name, tag, ".mp4" if p[4] == "mp4" else ""]
	return "|".join(PackedStringArray(["queued", seq, p[2], str(p[3]), str(SUBFRAMES if blur else 1), p[4], out]))


static func read_queue() -> PackedStringArray:
	var out := PackedStringArray()
	if not FileAccess.file_exists(queue_file()):
		return out
	for l in FileAccess.get_file_as_string(queue_file()).split("\n"):
		if l.strip_edges().count("|") == 6:
			out.append(l.strip_edges())
	return out


static func write_queue(lines: PackedStringArray) -> void:
	var f := FileAccess.open(queue_file(), FileAccess.WRITE)
	f.store_string("\n".join(lines) + ("\n" if lines.size() > 0 else ""))
	f.close()


## Rough render time of a job, in minutes (shown, never relied on).
static func estimate_min(line: String, seconds: float) -> float:
	var p := line.split("|")
	var frames := seconds * p[3].to_float() * p[4].to_float()
	var per := SEC_PER_FRAME_4K if p[2].begins_with("3840") else SEC_PER_FRAME_1080
	return frames * per / 60.0


## Starts the runner in its own console window; it waits for this game to end.
static func start_runner() -> int:
	var bash := "C:/Program Files/Git/bin/bash.exe"
	if not FileAccess.file_exists(bash):
		bash = "bash"
	# The console build of this Godot when there is one (its output goes to the logs).
	var exe := OS.get_executable_path()
	var con := exe.get_basename() + ".console.exe"
	if FileAccess.file_exists(con):
		exe = con
	return OS.create_process(bash, [ProjectSettings.globalize_path(RUNNER), "--queue=" + ProjectSettings.globalize_path(queue_file()),
		"--godot=" + exe, "--wait-pid=%d" % OS.get_process_id()], true)


func _ready() -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.13, 0.13, 0.13)
	bg.border_color = Color(0.3, 0.3, 0.3)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(4)
	bg.set_content_margin_all(10)
	add_theme_stylebox_override("panel", bg)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(560, 0)
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var title := Label.new()
	title.text = "Render"
	title.add_theme_color_override("font_color", Color(1.0, 0.55, 0.3))
	box.add_child(title)
	var row := HBoxContainer.new()
	box.add_child(row)
	_preset = OptionButton.new()
	for p in PRESETS:
		_preset.add_item(p[0])
	_preset.select(1)
	_preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_preset)
	_blur = CheckBox.new()
	_blur.text = "Motion blur"
	_blur.tooltip_text = "Film-like 180° shutter: %d sub-frames a frame, half of them blended (renders %d× longer)" % [SUBFRAMES, SUBFRAMES]
	_blur.button_pressed = true
	row.add_child(_blur)
	var add := Button.new()
	add.text = "Add to queue"
	add.pressed.connect(func(): add_job(_preset.selected, _blur.button_pressed))
	box.add_child(add)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(0, 130)
	_list.select_mode = ItemList.SELECT_MULTI
	box.add_child(_list)
	var row2 := HBoxContainer.new()
	box.add_child(row2)
	var rm := Button.new()
	rm.text = "Remove"
	rm.pressed.connect(_remove_selected)
	row2.add_child(rm)
	var clear := Button.new()
	clear.text = "Clear finished"
	clear.pressed.connect(clear_finished)
	row2.add_child(clear)
	var go := Button.new()
	go.text = "Render when I quit the game"
	go.tooltip_text = "Opens a console window that waits for the game to close, then renders the queued jobs in order (bash addons/cinema/record/render_queue.sh also runs it)"
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.pressed.connect(func():
		var pid := start_runner()
		_info.text = "Runner started (waits for you to quit)" if pid > 0 else "Couldn't start bash")
	row2.add_child(go)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 12)
	_info.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_info.custom_minimum_size = Vector2(560, 36)
	box.add_child(_info)


func open_for(seq: String, length: float) -> void:
	sequence = seq
	set_meta("length", length)
	refresh()
	popup_centered(Vector2i(580, 0))
	reset_size()


func add_job(preset: int, blur: bool) -> void:
	if sequence == "":
		_info.text = "Save the sequence first"
		return
	var q := read_queue()
	q.append(job(sequence, preset, blur))
	write_queue(q)
	refresh()


func clear_finished() -> void:
	var q := PackedStringArray()
	for l in read_queue():
		if l.begins_with("queued|") or l.begins_with("rendering|"):
			q.append(l)
	write_queue(q)
	refresh()


func _remove_selected() -> void:
	var sel := _list.get_selected_items()
	var q := PackedStringArray()
	var all := read_queue()
	for i in all.size():
		if not i in sel or all[i].begins_with("rendering|"):
			q.append(all[i])
	write_queue(q)
	refresh()


func refresh() -> void:
	if _list == null:
		return
	_list.clear()
	var total := 0.0
	for l in read_queue():
		var p := l.split("|")
		var blur := "blur" if p[4] != "1" else "no blur"
		var size := "4K" if p[2].begins_with("3840") else ("1080p" if p[2].begins_with("1920") else p[2])
		_list.add_item("%s   %s %s %s, %s  →  %s" % [p[0], size, p[3], p[5], blur, p[6].get_file()])
		_list.set_item_tooltip(_list.item_count - 1, "%s: %s, %s fps, %s sub-frames, %s → %s" % [p[1], p[2], p[3], p[4], p[5], p[6]])
		if p[0] == "queued" and p[1] == sequence:
			total += estimate_min(l, get_meta("length", 0.0))
	_info.text = "Queued for this sequence: about %d min of rendering. Close other Godot windows while it runs." % ceili(total) if total > 0.0 else "Pick a preset and add it; the runner renders the queue in order."
