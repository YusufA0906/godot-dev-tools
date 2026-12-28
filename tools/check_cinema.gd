extends SceneTree
## The Cinema add-on in a plain project (no game around it): F8's sequencer on
## the demo scene, keys from the view, a shot on a moving node's frame, orbit,
## look-at, fade, playing and putting things back, a camera take, undo, the
## render queue file. Headless:
##   godot --headless --path . --script res://tools/check_cinema.gd

const SEQ_DIR := "user://cinema_check"

var failed := 0
var main: Node3D


func ok(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		failed += 1


func _initialize() -> void:
	# Frame counts below mean seconds at 60 fps (headless runs uncapped otherwise).
	Engine.max_fps = 60
	ProjectSettings.set_setting("cinema/sequences_dir", SEQ_DIR)
	DirAccess.make_dir_recursive_absolute(SEQ_DIR)
	for f in DirAccess.get_files_at(SEQ_DIR):
		DirAccess.remove_absolute(SEQ_DIR.path_join(f))
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _frames(3)
	var cin: Node = root.get_node_or_null("Cinema")
	ok(cin != null, "the Cinema autoload is there")
	var scene_cam := main.get_node("Camera") as Camera3D
	ok(root.get_viewport().get_camera_3d() == scene_cam, "the scene's camera is the view")

	# F8: the sequencer on this scene
	var msg: String = cin.toggle()
	var ed: CinemaEditor = cin.editor
	var d: CinemaDirector = cin.director
	ok(ed != null and ed.is_open() and d != null, "F8 opens the sequencer on the running scene (%s)" % msg)
	ok(d.get_class() == "Node" and d.get_script() == load("res://addons/cinema/cinema_director.gd"), "with the add-on's own director")
	var cam := d.camera()
	ok(cam.current and cam != scene_cam and cam.global_transform.is_equal_approx(scene_cam.global_transform),
		"the sequencer's camera takes over where the scene's camera was")
	ok(ed.rows.size() == CinemaTimeline.CORE_ROWS.size(), "the add-on's own rows only (%d)" % ed.rows.size())
	ok(not ed.has_method("key_ship") and d.take_sources().size() == 1, "no game's rows, keys or takes")

	# a sequence, shots on the world and on the box
	ed.new_sequence()
	ok(d.library_path.begins_with(SEQ_DIR), "a new sequence goes in the sequences folder (%s)" % d.library_path)
	cam.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 2, 8))
	ed.new_shot()
	var a := d.shot(0)
	ok(a != null and a.get_meta("body", "x") == "", "a new shot is on the world frame")
	ed.seek(2.0)
	cam.global_transform = Transform3D(Basis(Vector3.UP, 0.5), Vector3(4, 2, 8))
	ed.key_camera()
	ed.seek(1.0)
	ok(cam.global_position.is_equal_approx(Vector3(2, 2, 8)) or cam.global_position.distance_to(Vector3(2, 2, 8)) < 0.3,
		"scrubbing poses the camera between the keys (%s)" % cam.global_position)

	# a shot on the box's frame follows the box
	var box := main.get_node("Box") as Node3D
	a.set_meta("body", "Box")
	ok(d.shot_body(a) == box, "a shot's frame can be any node of the scene, by name")
	var a2 := Animation.new()
	CinemaDirector.set_key(a2, "cam_pos", 0.0, Vector3(0, 1, 5))
	CinemaDirector.set_key(a2, "cam_rot", 0.0, Quaternion.IDENTITY)
	CinemaDirector.set_key(a2, "cam_pos", 1.0, Vector3(0, 1, 5))
	CinemaDirector.set_key(a2, "cam_rot", 1.0, Quaternion.IDENTITY)
	a2.set_meta("body", "Box")
	d.library.add_animation("020_box", a2)
	d.refresh_shots()
	box.global_position = Vector3(10, 1, 0)
	d.pose(1, 0.5)
	ok(cam.global_position.distance_to(Vector3(10, 2, 5)) < 0.01, "the camera stays put in the box's frame as the box moves (%s)" % cam.global_position)

	# orbit and look-at round a point, up +Y
	var a3 := Animation.new()
	CinemaDirector.set_key(a3, "look_target", 0.0, CinemaDirector.LOOK_POINT)
	CinemaDirector.set_key(a3, "look_point", 0.0, Vector3(0, 1, 0))
	CinemaDirector.set_key(a3, "cam_mode", 0.0, CinemaDirector.CAM_ORBIT)
	CinemaDirector.set_key(a3, "orbit_yaw", 0.0, 0.0)
	CinemaDirector.set_key(a3, "orbit_yaw", 2.0, 90.0)
	CinemaDirector.set_key(a3, "orbit_pitch", 0.0, 30.0)
	CinemaDirector.set_key(a3, "orbit_dist", 0.0, 6.0)
	CinemaDirector.set_key(a3, "fade", 0.0, 0.0)
	CinemaDirector.set_key(a3, "fade", 2.0, 1.0)
	d.library.add_animation("030_orbit", a3)
	d.refresh_shots()
	box.global_position = Vector3(0, 1, 0)
	d.pose(2, 1.0)
	var to := Vector3(0, 1, 0) - cam.global_position
	ok(absf(cam.global_position.distance_to(Vector3(0, 1, 0)) - 6.0) < 0.05, "orbit: 6 m from the point (%.2f)" % cam.global_position.distance_to(Vector3(0, 1, 0)))
	ok(absf(rad_to_deg(asin(-to.normalized().y)) - 30.0) < 0.5, "orbit: 30 degrees above it, up is +Y")
	ok((-cam.global_basis.z).dot(to.normalized()) > 0.999, "orbit: aimed at the point")
	ok(cam.global_basis.y.y > 0.5, "the camera stays upright")
	ok(d.path_point(a3, 1.0).distance_to(cam.global_position) < 0.05, "the editor's 3D path matches the shot")
	ed.close()
	ok(not ed.is_open() and scene_cam.current, "closing the sequencer gives the view back to the scene's camera")

	# playing the whole sequence
	var ended := [false]
	d.finished.connect(func(): ended[0] = true)
	var err := d.play()
	ok(err == "" and d.playing and cam.current, "Play: the sequence plays from the director's camera (%s)" % err)
	var saw_fade := false
	for i in 400:
		await process_frame
		if d._overlay.visible and d._overlay.color.a > 0.3:
			saw_fade = true
		if ended[0]:
			break
	ok(ended[0] and not d.playing, "the sequence ends (%.1f s of %.1f)" % [d.elapsed, d.length()])
	ok(saw_fade, "the fade track shows")
	ok(scene_cam.current, "and the scene's camera is the view again")

	# a camera take (simulated flight)
	ed.open()
	ed.pick_shot(0)
	ed.seek(0.0)
	var m := ed.start_take("camera")
	ok(ed.takes.busy(), "a camera take counts down (%s)" % m)
	for i in 240:
		cam.global_position += Vector3(0.02, 0, 0)
		await process_frame
	ed.stop_take()
	ok(CinemaTakes.takes(d.shot(0)).size() == 1, "the take is kept and becomes keys")
	ed.undo()
	ok(CinemaTakes.takes(d.shot(0)).is_empty(), "undo takes it back")
	ed.close()

	ok(CinemaRender.queue_file() == SEQ_DIR.path_join("render_queue.txt"), "the render queue sits in the sequences folder")
	ok(FileAccess.file_exists(d.library_path), "the sequence was saved")
	var main_text := FileAccess.get_file_as_string("res://main.tscn")
	ok(not main_text.contains("Cinema"), "main.tscn isn't touched")

	print("RESULT %s (%d failed)" % ["OK" if failed == 0 else "FAIL", failed])
	quit(1 if failed else 0)
