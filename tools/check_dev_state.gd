extends SceneTree
## The Dev State add-on in a plain project (no game around it, so the base
## hooks: the camera's transform):
##   godot --headless --path . --script res://tools/check_dev_state.gd
## capture -> move the camera -> restore puts it back; a state file round-trips;
## the start-up file is restored and deleted; DevLog keeps prints and warnings.

var fails := 0
var main: Node


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	create_timer(60).timeout.connect(func(): print("RESULT FAIL (timeout)"); quit(1))
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _frames(3)
	var ds := root.get_node_or_null("DevState")
	ok(ds != null and ds.enabled, "the DevState autoload is there and on (editor binary)")
	ok(not ClassDB.class_exists("GameSettings") and not ResourceLoader.exists("res://scenes"), "(a plain project: no game classes or folders)")
	ok(ds.hooks != null and ds.hooks.get_script() == DevStateHooks, "no hooks script set: the base hooks")

	print("DEMO_MARKER 42")
	push_warning("DEMO_WARNING")
	ok(DevLog.text().contains("DEMO_MARKER 42"), "DevLog keeps a print")
	ok(DevLog.text().contains("WARNING: DEMO_WARNING"), "DevLog keeps a warning")

	var cam := root.get_viewport().get_camera_3d()
	ok(cam != null, "the demo has a camera")
	var t0 := cam.global_transform
	var a: Dictionary = ds.capture()
	ok(a["scene"] == "res://main.tscn" and a["game"].has("camera"), "capture(): the scene and the camera")
	cam.global_transform = Transform3D(Basis(Vector3.UP, 1.0), Vector3(5, 6, 7))
	ok(await ds.restore(a), "restore() says done")
	ok(cam.global_transform.is_equal_approx(t0), "the camera is back")

	var path: String = ds.save("demo_check")
	ok(FileAccess.file_exists(path), "save() writes %s" % path)
	cam.global_transform = Transform3D.IDENTITY
	ok(await ds.restore_file("demo_check"), "restore_file() by name")
	ok(cam.global_transform.is_equal_approx(t0), "the camera is back from the file")

	cam.global_transform = Transform3D.IDENTITY
	ds.set_start(a)
	await ds._start()
	ok(not FileAccess.file_exists(ds.START_FILE), "the start-up file is used up")
	ok(cam.global_transform.is_equal_approx(t0), "and restored")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
