extends SceneTree
## The Play From Here add-on in a plain project (no game around it; the base
## hooks; Dev State on):
##   godot --headless --path . --script res://tools/check_play_here.gd
## A camera transform makes a state for this scene with that camera;
## write_start() writes Dev State's start-up file; the game uses it up and
## the camera is there. (The editor button and Ctrl+Alt+P are the plugin's:
## they call the same two functions and then play the scene.)

var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	create_timer(60).timeout.connect(func(): print("RESULT FAIL (timeout)"); quit(1))
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var ds := root.get_node("DevState")
	var hooks := PlayHere.make_hooks()
	ok(hooks.get_script() == PlayHereHooks, "no hooks script set: the base hooks")
	ok(not ClassDB.class_exists("GameSettings") and not ResourceLoader.exists("res://scenes"), "(a plain project: no game classes or folders)")
	var at := Transform3D(Basis(Vector3.UP, 0.7), Vector3(3, 4, 5))
	var state := PlayHere.build_state(at, current_scene, {})
	ok(state["scene"] == "res://main.tscn", "the scene to play is the edited one")
	ok(DevStateHooks.to_xform(state["game"]["camera"]).is_equal_approx(at), "with the editor camera's transform")
	ok(hooks.describe(state["game"]).begins_with("camera at"), "describe(): %s" % hooks.describe(state["game"]))
	ok(PlayHere.write_start(state) == ds.START_FILE, "write_start() writes Dev State's start-up file")
	await ds._start()
	ok(not FileAccess.file_exists(ds.START_FILE), "the game uses it up")
	ok(root.get_viewport().get_camera_3d().global_transform.is_equal_approx(at), "the camera starts there")
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
