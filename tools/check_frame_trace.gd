extends SceneTree
## The trace profiler (Frame Budget add-on) in a plain project:
##   godot --headless --path . --script res://tools/check_frame_trace.gd
## 60 frames recorded with two markers, one on the main thread and one in a
## WorkerThreadPool job: the file has 60 frames and both lanes; a trace
## compared with itself shows no difference; the Traces dock opens it.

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


func _job() -> void:
	FrameBudget.begin(&"worker job")
	var t := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t < 500:
		pass
	FrameBudget.end(&"worker job")


func _run() -> void:
	await process_frame
	var fb := root.get_node("BudgetOverlay")
	fb.start_trace("demo_check", 0.0, "run")
	for i in 60:
		var task := WorkerThreadPool.add_task(_job)
		FrameBudget.begin(&"main work")
		var t := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t < 300:
			pass
		FrameBudget.end(&"main work")
		WorkerThreadPool.wait_for_task_completion(task)
		await process_frame
	var path: String = fb.stop_trace()
	var tr := FrameTrace.load_file(path)
	var fr: Array = tr.get("frames", [])
	ok(fr.size() >= 59 and fr.size() <= 61, "%d frames" % fr.size())
	var lanes: Array = tr["header"]["lanes"]
	var sum := FrameTrace.summary(tr)
	ok(lanes.size() >= 2 and sum["main work"]["lanes"].keys() == [0] and not sum["worker job"]["lanes"].has(0), "two lanes: main work on main, the job on a worker (%s)" % [lanes])
	ok(sum["main work"]["count"] >= 59 and sum["worker job"]["count"] >= 59, "both markers every frame")
	ok(FrameTrace.compare(tr, tr).all(func(r): return r["diff"] == 0.0), "compared with itself: no difference")
	var dock: VBoxContainer = load("res://addons/frame_budget/trace_view.gd").new()
	root.add_child(dock)
	await process_frame
	dock.open(path)
	ok(dock._frames.item_count == fr.size(), "the dock opens it")
	dock.queue_free()
	DirAccess.remove_absolute(path)
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
