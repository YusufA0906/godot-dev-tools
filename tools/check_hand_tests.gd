extends SceneTree
## The Hand Tests add-on in a plain project (no game around it; the base
## hooks; the demo's hand_tests/hand_tests.cfg):
##   godot --headless --path . --script res://tools/check_hand_tests.gd
## The list loads; Go on a test with a setup line reports it couldn't run it
## (no hooks); Pass and Fail write the day's results file (a scratch folder),
## the newest wins; Ctrl+F11 opens the panel on this scene's tests, Esc closes.

const RESULTS := "user://hand_tests_check"
var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	create_timer(60).timeout.connect(func(): print("RESULT FAIL (timeout)"); quit(1))
	ProjectSettings.set_setting("hand_tests/results_dir", RESULTS)
	for f in DirAccess.get_files_at(RESULTS):
		DirAccess.remove_absolute(RESULTS + "/" + f)
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _key(code: Key, ctrl := false) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.ctrl_pressed = ctrl
	k.pressed = true
	Input.parse_input_event(k)
	await process_frame


func _run() -> void:
	await process_frame
	var ht := root.get_node("HandTests")
	ok(ht.enabled and ht.hooks.get_script() == HandTestHooks, "on, with the base hooks")
	ok(ht.tests(true).size() == 3, "the demo's list: 3 tests")
	var problems: PackedStringArray = await ht.go("demo_setup_lines")
	ok(problems.size() == 1 and problems[0].contains("no hooks"), "Go: the setup line is reported, not run")
	ok(ht.active == "demo_setup_lines", "the test is active")
	await ht.mark("demo_setup_lines", "FAIL", "x")
	await ht.mark("demo_setup_lines", "PASS")
	var md := "%s/%s.md" % [RESULTS, Time.get_date_string_from_system()]
	ok(FileAccess.get_file_as_string(md).count("`demo_setup_lines`") == 2, "two lines in the day's file")
	ok(ht.latest()["demo_setup_lines"]["result"] == "PASS", "the newest result wins")
	await _key(KEY_F11, true)
	ok(ht.is_open and ht._list.get_item_text(0) == "THIS SCENE", "Ctrl+F11: this scene's tests first")
	ht.open("demo_elsewhere")
	ok(ht._go.disabled, "a test with no scene: Go greyed out")
	await _key(KEY_ESCAPE)
	ok(not ht.is_open, "Esc closes")
	for f in DirAccess.get_files_at(RESULTS):
		DirAccess.remove_absolute(RESULTS + "/" + f)
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
