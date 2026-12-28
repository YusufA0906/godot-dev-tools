extends SceneTree
## The Frame Budget add-on in a plain project (no budget file: the default
## rows; the base hooks):
##   godot --headless --path . --script res://tools/check_frame_budget.gd
## Off, begin / end cost under 1 µs; a marker round a 2 ms busy loop reads
## ~2 ms and goes red against a 1 ms budget; the default rows get time;
## Ctrl+F10 opens and closes the overlay; the CSV.

var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _process(_d: float) -> bool:
	if Time.get_ticks_msec() > 60000:
		print("RESULT FAIL (timeout)")
		quit(1)
	return false


func _run() -> void:
	await process_frame
	var fb := root.get_node("BudgetOverlay")
	ok(fb.enabled and fb.rows.size() == 3, "on; no budget file: 3 default rows")
	var t := Time.get_ticks_usec()
	for i in 100000:
		FrameBudget.begin(&"x")
		FrameBudget.end(&"x")
	var per := float(Time.get_ticks_usec() - t) / 100000.0
	ok(per < 1.0, "off: begin + end %.3f µs" % per)
	var k := InputEventKey.new()
	k.keycode = KEY_F10
	k.ctrl_pressed = true
	k.pressed = true
	Input.parse_input_event(k)
	await process_frame
	ok(fb.is_open, "Ctrl+F10 opens it")
	fb.rows.append({"name": "busy", "label": "busy", "budget": 1.0, "source": "marker"})
	for i in 30:
		FrameBudget.begin(&"busy")
		var b := Time.get_ticks_usec()
		while Time.get_ticks_usec() - b < 2000:
			pass
		FrameBudget.end(&"busy")
		await process_frame
	fb.update_stats()
	ok(absf(fb.stats["busy"]["avg"] - 2.0) < 0.3 and fb.stats["busy"]["state"] == "over", "2 ms marker: %.2f ms, %s" % [fb.stats["busy"]["avg"], fb.stats["busy"]["state"]])
	ok(fb.stats["frame"]["avg"] >= 2.0, "the frame's time holds it (%.2f ms)" % fb.stats["frame"]["avg"]) # (it runs on process_frame, before any node's _process)
	var csv: String = fb.dump_csv()
	ok(FileAccess.get_file_as_string(csv).begins_with("frame,cpu_process,cpu_physics,busy"), "CSV")
	DirAccess.remove_absolute(csv)
	Input.parse_input_event(k)
	await process_frame
	ok(not fb.is_open, "Ctrl+F10 closes it")
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
