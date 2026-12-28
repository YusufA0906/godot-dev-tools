extends SceneTree
## Plays a cinematic sequence (Cinema add-on, addons/cinema/README.md): recorded
## with Godot's Movie Maker, or in real time to time it. Normally run through
## record_cinematic.sh (records, then encodes an mp4):
##   godot --path . --write-movie <dir>/frame.cine --fixed-fps 60 --resolution 1920x1080 \
##       --script res://addons/cinema/record/record_cinematic.gd -- [sequence.tres]
##   godot --path . --script res://addons/cinema/record/record_cinematic.gd -- [sequence.tres] --realtime
## The scene: project setting cinema/record_scene (default: the main scene);
## its CinemaDirector plays (one is made from cinema/director_scene if it has
## none). A game's setup script (cinema/record_setup: static before_load(recording)
## and after_load(scene, director, recording), which may await) readies its world.
## Frames: with a native CinemaFrameWriter (--write-movie <dir>/frame.cine) the
## black pre-roll is dropped and --subframes=N blends sub-frames into motion
## blur; with Godot's own PNG writer (frame.png) every frame is kept, no pre-roll.
## --realtime: plays as the game would and prints the frame times.

const PREROLL := 120

var scene: Node
var director: CinemaDirector
var seq := ""
var realtime := false
var movie_dir := ""
var writer: Object
var setup: Script
var _times: PackedFloat32Array = []
var _live := false
## Frame size (--size WxH). Windows keeps a framed window inside the screen's
## work area, so --resolution 1920x1080 on a 1080p laptop gave 1152x648: the
## window goes borderless at the top-left corner instead.
var frame_size := Vector2i(1920, 1080)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--realtime":
			realtime = true
		elif a.ends_with(".tres") or a.ends_with(".res"):
			seq = a
		elif a.begins_with("--size="):
			var wh := a.trim_prefix("--size=").split("x")
			frame_size = Vector2i(wh[0].to_int(), wh[1].to_int())
	if seq == "":
		var files := CinemaDirector.sequence_files()
		if files.is_empty():
			print("RESULT FAIL no sequence given and none in %s" % CinemaDirector.SEQ_DIR)
			quit(1)
			return
		seq = files[0]
	var movie := Engine.get_write_movie_path()
	movie_dir = movie.get_base_dir() if movie != "" else ""
	if movie == "" and not realtime:
		print("record_cinematic: no --write-movie given; playing in real time instead")
		realtime = true
	if not realtime and movie.ends_with(".cine"):
		writer = Engine.get_singleton(&"CinemaFrameWriter") if Engine.has_singleton(&"CinemaFrameWriter") else null
		if writer == null:
			print("RESULT FAIL frame.cine needs the native CinemaFrameWriter (record to frame.png without it)")
			quit(1)
			return
		writer.hold = true
		# Physics as fast as the frames (sub-frames too), so what moves in
		# physics moves every frame and blurs like the rest.
		Engine.physics_ticks_per_second = maxi(Engine.physics_ticks_per_second, writer.get_fps())
	var sp := str(ProjectSettings.get_setting("cinema/record_setup", ""))
	setup = load(sp) as Script if sp != "" else null
	if setup:
		setup.before_load(not realtime)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_position(DisplayServer.screen_get_position())
		DisplayServer.window_set_size(frame_size)
	var path := str(ProjectSettings.get_setting("cinema/record_scene", ""))
	if path == "":
		path = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	var ps := load(path) as PackedScene if path != "" else null
	if ps == null:
		print("RESULT FAIL no scene to record in (cinema/record_scene or the main scene)")
		quit(1)
		return
	scene = ps.instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _run() -> void:
	for i in 30:
		await process_frame
	director = find_director(scene)
	if director == null:
		var ds := load(str(ProjectSettings.get_setting("cinema/director_scene", "res://addons/cinema/cinema_director.tscn"))) as PackedScene
		director = ds.instantiate() as CinemaDirector
		scene.add_child(director)
		await process_frame
	if setup:
		await setup.after_load(scene, director, not realtime)
	for i in 4:
		await physics_frame
	if not director.load_sequence(seq):
		print("RESULT FAIL can't load %s" % seq)
		quit(1)
		return
	director.capture = not realtime
	# (in frames: the same time with sub-frames; no pre-roll when every frame is kept)
	director.preroll_frames = 0 if realtime or writer == null else PREROLL * writer.get_subframes()
	director.finished.connect(_done)
	print("CINEMA %s: %d shots, %.1f s, %dx%d, %s" % [seq, director.shots.size(), director.length(),
		root.size.x, root.size.y,
		"real time" if realtime else "recording to %s" % movie_dir])
	var err := director.play()
	if err != "":
		print("RESULT FAIL %s" % err)
		quit(1)
		return
	if realtime or writer == null:
		_live = true
	if not realtime and writer == null:
		# Godot's own writer kept every frame so far: the script trims them.
		print("CINEMA skip %d" % Engine.get_frames_drawn())


## The first CinemaDirector under `n`.
static func find_director(n: Node) -> CinemaDirector:
	if n is CinemaDirector:
		return n
	for c in n.get_children():
		var d := find_director(c)
		if d:
			return d
	return null


func _process(delta: float) -> bool:
	if director == null or not director.playing:
		return false
	if not _live and director._preroll <= 0:
		_live = true
		if writer:
			# From this frame on the writer keeps frames (numbered from 0).
			writer.hold = false
			print("CINEMA first real frame after %d engine frames" % Engine.get_frames_drawn())
	if _live and realtime:
		_times.append(delta * 1000.0)
	return false


func _done() -> void:
	if realtime and _times.size() > 2:
		var t := _times.duplicate()
		t.sort()
		var sum := 0.0
		for x in t:
			sum += x
		var over := 0
		for x in _times:
			if x > 33.4:
				over += 1
		print("CINEMA real time: %d frames, avg %.1f fps, median %.1f ms, 99%% %.1f ms, worst %.1f ms, %d over 33 ms" % [
			t.size(), 1000.0 * t.size() / sum, t[t.size() / 2], t[int(t.size() * 0.99)], t[t.size() - 1], over])
		print("RESULT OK" if t[int(t.size() * 0.99)] < 33.4 else "RESULT SLOW")
	else:
		print("CINEMA recorded %.1f s, %d frames" % [director.elapsed, writer.get_frames_written() if writer else Engine.get_frames_drawn()])
		print("RESULT OK")
	quit(0)
