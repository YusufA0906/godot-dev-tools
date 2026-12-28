extends SceneTree
## The Bug Report add-on in a plain project (no game around it; Dev State on,
## no hooks scripts):
##   godot --headless --path . --script res://tools/check_bug_report.gd
## report() writes state, log, perf, settings and note; list() has it;
## restore() puts the camera back; Ctrl+F12 opens the note box, Enter saves the
## typed note, Tab lists, Esc closes; F12 alone doesn't open it.

const DIR := "user://bug_reports_check"

var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	create_timer(60).timeout.connect(func(): print("RESULT FAIL (timeout)"); quit(1))
	ProjectSettings.set_setting("bug_report/save_dir", DIR)
	_remove_dir(DIR)
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: Key, ctrl := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = down
		root.push_input(e)
	await _frames(4)


func _run() -> void:
	await _frames(3)
	var br := root.get_node_or_null("BugReport")
	ok(br != null and br.enabled, "the BugReport autoload is there and on (editor binary)")
	ok(not ClassDB.class_exists("GameSettings") and not ResourceLoader.exists("res://scenes"), "(a plain project: no game classes or folders)")
	ok(br.hooks.get_script() == BugReportHooks, "no hooks script set: the base hooks")
	var cam := root.get_viewport().get_camera_3d()
	var t0 := cam.global_transform
	print("DEMO_BUG_MARKER")
	var dir: String = await br.report("demo note")
	for f in ["state.json", "log.txt", "perf.json", "settings.json", "note.txt"]:
		ok(FileAccess.file_exists(dir + "/" + f), "it has %s" % f)
	ok(FileAccess.get_file_as_string(dir + "/log.txt").contains("DEMO_BUG_MARKER"), "the log has the last lines")
	var settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/settings.json"))
	ok(settings.has("window_size"), "the base settings(): the window")
	var all: Array = br.list()
	ok(all.size() == 1 and all[0]["note"] == "demo note", "list() has it")
	cam.global_transform = Transform3D(Basis(), Vector3(9, 9, 9))
	ok(await br.restore(all[0]["id"]) and cam.global_transform.is_equal_approx(t0), "restore() puts the camera back")

	await _key(KEY_F12)
	ok(not br.is_open, "F12 alone doesn't open it")
	var pm := root.get_node_or_null("PhotoMode")
	if pm and pm.is_open:
		pm.close() # F12 is photo mode's
		await _frames(2)
	await _key(KEY_F12, true)
	ok(br.is_open and bool(Engine.get_meta(&"bug_report_open", false)), "Ctrl+F12 opens it; bug_report_open is set")
	br._note.text = "typed"
	await _key(KEY_ENTER)
	var t1 := Time.get_ticks_msec()
	while br.list().size() < 2 and Time.get_ticks_msec() - t1 < 5000:
		await process_frame
	ok(not br.is_open and br.list().size() == 2 and br.list()[0]["note"] == "typed", "Enter saves the typed note and closes")
	await _key(KEY_F12, true)
	await _key(KEY_TAB)
	ok(br.list_open and br._list.item_count == 2, "Tab lists both")
	await _key(KEY_ESCAPE)
	ok(not br.is_open and not bool(Engine.get_meta(&"bug_report_open", false)), "Esc closes it")
	_remove_dir(DIR)
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)


func _remove_dir(path: String) -> void:
	var g := ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(g):
		return
	for sub in DirAccess.get_directories_at(g):
		for f in DirAccess.get_files_at(g + "/" + sub):
			DirAccess.remove_absolute(g + "/" + sub + "/" + f)
		DirAccess.remove_absolute(g + "/" + sub)
	DirAccess.remove_absolute(g)
