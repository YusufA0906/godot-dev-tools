extends SceneTree
## The Test Runner add-on in a plain project: two stand-in checks
## (tools/test_runner_fixtures/: one passes, one fails) show the right
## states; Rerun failed runs only the second; the dock lists them.
##   godot --headless --path . --script res://tools/check_test_runner.gd

var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _process(_d: float) -> bool:
	if Time.get_ticks_msec() > 60000:
		print("RESULT FAIL (timeout)")
		quit(1)
	return false


func _wait(r: TestRunner) -> void:
	while r.busy():
		r.poll()
		await process_frame


func _run() -> void:
	ok(TestRunner.new().discover().has("test_runner"), "the default pattern finds this project's checks")
	ProjectSettings.set_setting("test_runner/pattern", "res://tools/test_runner_fixtures/check_*.gd")
	var r := TestRunner.new()
	ok(r.discover() == PackedStringArray(["fail", "pass"]), "the two stand-ins")
	r.start(r.order)
	await _wait(r)
	ok(r.runs["pass"]["status"] == "pass" and r.runs["fail"]["status"] == "fail", "pass and fail")
	ok(r.runs["fail"]["result"] == "RESULT FAIL (1 failed)", "the result line")
	var started := []
	r.changed.connect(func(k): if r.runs[k]["status"] == "running": started.append(k))
	r.start(r.failed())
	await _wait(r)
	ok("fail" in started and not "pass" in started, "Rerun failed runs only the failed one")  # changed() fires while it runs too
	var dock: VBoxContainer = load("res://addons/test_runner/test_runner_dock.gd").new()
	root.add_child(dock)
	await process_frame
	ok(dock._items.size() == 2, "the dock lists them")
	dock.queue_free()
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
