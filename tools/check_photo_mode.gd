extends SceneTree
## Photo mode in a plain project (no hooks script: the add-on's defaults):
##   godot --headless --path demo --script res://tools/check_photo_mode.gd
##   godot --path demo --script res://tools/check_photo_mode.gd -- <out_dir>   (windowed: + tiles, pictures)
## F12 opens it and pauses the tree; the camera starts at the view; flying
## into the box stops in front of it; 30 m limit; the sun sliders turn the
## DirectionalLight3D and close puts it back. Windowed: the 2x tiled photo,
## halved, matches the 1x one; pictures in <out_dir>.

var fails := 0
var out := ""


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
		DirAccess.make_dir_recursive_absolute(out)
	var scene := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	root.push_input(e)
	var u := e.duplicate() as InputEventKey
	u.pressed = false
	root.push_input(u)


func _run() -> void:
	await _frames(5)
	var pm := root.get_node("PhotoMode")
	var game_cam := root.get_viewport().get_camera_3d()
	var sun := current_scene.get_node("Sun") as DirectionalLight3D
	var sun_before := sun.global_basis
	_key(KEY_F12)
	await _frames(3)
	ok(pm.is_open and paused, "F12 opens photo mode and pauses the tree")
	var cam: PhotoCamera = pm.camera
	ok(cam.current and cam.global_position.distance_to(game_cam.global_position) < 0.01, "the camera starts at the view")
	cam.move_by(Vector3(0, 0, -10))
	ok(cam.global_position.z > 0.6 and cam.global_position.z < 0.8, "flying into the box stops in front of it (z %.2f)" % cam.global_position.z)
	cam.position = Vector3(0, 1, 4)
	cam.move_by(Vector3(0, 100, 0))
	ok(absf(cam.distance_from_start() - 30.0) < 0.01, "30 m limit")
	cam.position = Vector3(2.5, 2.2, 5.5)
	cam.yaw = 22.0
	cam.pitch = -14.0
	cam.set_roll(0.0)
	ok(pm.hooks.sun_light() == sun, "the sun sliders turn the scene's sun")
	pm.set_sun(12.0, 60.0)
	var z := sun.global_basis.z
	ok(absf(rad_to_deg(asin(z.dot(Vector3.UP))) - 12.0) < 0.1, "sun height 12°")
	pm.set_preset("Slide film")
	await _frames(10)
	if DisplayServer.get_name() != "headless":
		var one: Image = await pm.capture(1)
		var two: Image = await pm.capture(2)
		ok(two.get_size() == one.get_size() * 2, "2x photo %s" % str(two.get_size()))
		var half := two.duplicate() as Image
		half.resize(one.get_width(), one.get_height(), Image.INTERPOLATE_BILINEAR)
		var s := 0.0
		var n := 0
		for j in range(0, one.get_height(), 4):
			for i in range(0, one.get_width(), 4):
				var a := one.get_pixel(i, j)
				var b := half.get_pixel(i, j)
				s += (absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)) / 3.0
				n += 1
		ok(s / n < 0.03, "the 2x tiles, halved, match the 1x photo (%.4f)" % (s / n))
		if out != "":
			await _frames(3)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("photo_mode_panel.png"))
			two.save_png(out.path_join("photo_mode_2x.png"))
	_key(KEY_ESCAPE)
	await _frames(3)
	ok(not pm.is_open and not paused, "Esc closes it, the tree runs")
	ok(sun.global_basis.is_equal_approx(sun_before), "the sun is put back")
	ok(root.get_viewport().get_camera_3d() == game_cam, "the scene's camera is back")
	DirAccess.remove_absolute("user://photo_mode.cfg")
	print("RESULT ", "OK" if fails == 0 else "FAIL", " (%d failed)" % fails)
	quit(1 if fails else 0)
