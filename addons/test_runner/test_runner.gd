@tool
class_name TestRunner
extends RefCounted
## Runs check scripts as separate Godot processes, side by side, and reads
## their result: the logic behind the Checks dock (no editor API, so a script
## can drive it too). Settings (test_runner/...):
##   pattern        which scripts are checks (res://tools/check_*.gd)
##   parallel       how many at once (0 = one per CPU thread)
##   timeout_s      a check still running after this is stopped and fails
##   fixed_fps      passed as --fixed-fps to headless checks (0 = not)
##   variants       "name:a,b" runs a check with its own args; a check
##                  with variants runs only as those (list "name" too for
##                  a plain run)
##   fresh_file_env an environment variable given each check its own fresh
##                  file path (e.g. a settings file the game reads)
## A check whose first 10 lines have a "# windowed" line runs with a window
## and in real time, alone. Pass: a summary line (RESULT ..., NAME PASS (...),
## PASS, n/n checks passed) and no FAIL line, as tools/run_checks.sh judges.
## Logs: user://test_runs/<run>/<key>.log.
## Use: discover(); start(keys); call poll() every frame until !busy().

signal changed(key: String)
signal finished

const SUMMARY := "(?m)^(RESULT.*|[A-Z0-9_]+ (PASS|FAIL) \\(.*|(PASS|FAIL)\\s*|[0-9]+/[0-9]+ checks passed.*)$"
const FAILS := "(?m)^( *FAIL|RESULT FAIL|[A-Z0-9_]+ FAIL \\()"
const RUNS_KEPT := 10
const OUT_KEPT := 400000 # characters of a run's output kept in memory

## key -> {key, name, path, args, windowed, group, status ("" / queued /
## running / pass / fail), secs, result, out, log}
var runs := {}
var order: PackedStringArray = []
var run_dir := ""

var _queue: PackedStringArray = []
var _live := {} # key -> {pid, io, err, file, t0}
var _summary := RegEx.create_from_string(SUMMARY)
var _fails := RegEx.create_from_string(FAILS)


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("test_runner/" + key, default)


## The checks the pattern finds (with variants), sorted, each grouped by its
## name's first word when another check shares it. Keeps old results.
func discover() -> PackedStringArray:
	var pattern := str(setting("pattern", "res://tools/check_*.gd"))
	var dir := pattern.get_base_dir()
	var mask := pattern.get_file()
	var prefix := mask.get_slice("*", 0)
	var names: PackedStringArray = []
	for f in DirAccess.get_files_at(dir):
		if f.match(mask):
			names.append(f.get_basename().trim_prefix(prefix.get_basename() if prefix.ends_with(".gd") else prefix))
	names.sort()
	var variants := {}
	for v in PackedStringArray(setting("variants", PackedStringArray())):
		var n := v.get_slice(":", 0)
		if not variants.has(n):
			variants[n] = []
		variants[n].append(v)
	var firsts := {}
	for n in names:
		var w := n.get_slice("_", 0)
		firsts[w] = firsts.get(w, 0) + 1
	var keep := runs
	runs = {}
	order.clear()
	for n in names:
		var path := "%s/%s" % [dir, mask.replace("*", n)]
		var w := n.get_slice("_", 0)
		for key in variants.get(n, [n]):
			var args := PackedStringArray(key.get_slice(":", 1).split(",", false)) if key.contains(":") else PackedStringArray()
			var r: Dictionary = keep.get(key, {"status": "", "secs": 0.0, "result": "", "out": "", "log": ""})
			r.merge({"key": key, "name": n, "path": path, "args": args, "windowed": is_windowed(path),
				"group": w if firsts[w] > 1 else "other"}, true)
			runs[key] = r
			order.append(key)
	return order


## Whether a check must run with a window: a "# windowed" line at its top.
static func is_windowed(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	for i in 10:
		if f.eof_reached():
			break
		var l := f.get_line().strip_edges()
		if l.begins_with("#") and l.trim_prefix("#").trim_prefix("#").strip_edges().begins_with("windowed"):
			return true
	return false


## The Godot to run checks with: this one, or its .console.exe beside it on
## Windows (its output reaches a pipe for sure).
static func godot() -> String:
	var exe := OS.get_executable_path()
	if exe.ends_with(".exe") and not exe.ends_with(".console.exe"):
		var c := exe.trim_suffix(".exe") + ".console.exe"
		if FileAccess.file_exists(c):
			return c
	return exe


func busy() -> bool:
	return not _queue.is_empty() or not _live.is_empty()


func failed() -> PackedStringArray:
	var out: PackedStringArray = []
	for k in order:
		if runs[k]["status"] == "fail":
			out.append(k)
	return out


## Queues checks (keys from discover()); a new run folder if nothing is running.
func start(keys: PackedStringArray) -> void:
	if not busy():
		run_dir = "user://test_runs/" + Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
		DirAccess.make_dir_recursive_absolute(run_dir)
		_prune()
	for k in keys:
		if runs.has(k) and not k in _queue and not _live.has(k):
			_queue.append(k)
			runs[k].merge({"status": "queued", "secs": 0.0, "result": "", "out": "", "log": ""}, true)
			changed.emit(k)


func stop_all() -> void:
	for k in _queue:
		runs[k]["status"] = ""
		changed.emit(k)
	_queue.clear()
	for k in _live.keys():
		OS.kill(_live[k]["pid"])
		_end(k, "stopped")


## Moves things on: reads output, ends finished checks, starts queued ones.
func poll() -> void:
	for k in _live.keys():
		var l: Dictionary = _live[k]
		_read(k)
		if not OS.is_process_running(l["pid"]):
			_read(k)
			_end(k, "")
		elif Time.get_ticks_msec() - l["t0"] > int(setting("timeout_s", 900)) * 1000:
			OS.kill(l["pid"])
			_end(k, "timed out after %d s" % int(setting("timeout_s", 900)))
		else:
			runs[k]["secs"] = (Time.get_ticks_msec() - l["t0"]) / 1000.0
	var cap := int(setting("parallel", 0))
	if cap <= 0:
		cap = OS.get_processor_count()
	var windowed_live := _live.keys().any(func(k): return runs[k]["windowed"])
	while not _queue.is_empty() and _live.size() < cap and not windowed_live:
		var k := _queue[0]
		if runs[k]["windowed"] and not _live.is_empty():
			# alone: wait for the rest to finish, run the headless ones first
			var h := Array(_queue).filter(func(q): return not runs[q]["windowed"])
			if h.is_empty():
				break
			k = h[0]
		_queue.remove_at(_queue.find(k))
		_spawn(k)
		windowed_live = runs[k]["windowed"]
	if not busy():
		finished.emit()


func _spawn(k: String) -> void:
	var r: Dictionary = runs[k]
	var safe := k.replace(":", "_").replace(",", "_")
	var args := PackedStringArray()
	if not r["windowed"]:
		args.append("--headless")
		if int(setting("fixed_fps", 60)) > 0:
			args.append_array(["--fixed-fps", str(int(setting("fixed_fps", 60)))])
	args.append_array(["--path", ProjectSettings.globalize_path("res://").trim_suffix("/"), "--script", r["path"]])
	if not r["args"].is_empty():
		args.append("--")
		args.append_array(r["args"])
	var env := str(setting("fresh_file_env", ""))
	if env != "":
		var cfg := ProjectSettings.globalize_path("%s/%s.fresh" % [run_dir, safe])
		DirAccess.remove_absolute(cfg)
		OS.set_environment(env, cfg)
	var p := OS.execute_with_pipe(godot(), args, false)
	if env != "":
		OS.unset_environment(env)
	r["log"] = "%s/%s.log" % [run_dir, safe]
	if p.is_empty():
		r["status"] = "fail"
		r["result"] = "couldn't start %s" % godot()
		changed.emit(k)
		return
	_live[k] = {"pid": p["pid"], "io": p["stdio"], "err": p["stderr"], "file": FileAccess.open(r["log"], FileAccess.WRITE), "t0": Time.get_ticks_msec()}
	r["status"] = "running"
	changed.emit(k)


func _read(k: String) -> void:
	var l: Dictionary = _live[k]
	var got := false
	for pipe in [l["io"], l["err"]]:
		if pipe == null:
			continue
		for i in 64:
			var b: PackedByteArray = pipe.get_buffer(65536)
			if b.is_empty():
				break
			got = true
			if l["file"]:
				l["file"].store_buffer(b)
			var s: String = runs[k]["out"] + b.get_string_from_utf8()
			runs[k]["out"] = s.right(OUT_KEPT) if s.length() > OUT_KEPT else s
	if got:
		changed.emit(k)


func _end(k: String, why: String) -> void:
	var l: Dictionary = _live[k]
	_live.erase(k)
	if l["file"]:
		l["file"].close()
	var r: Dictionary = runs[k]
	r["secs"] = (Time.get_ticks_msec() - l["t0"]) / 1000.0
	var out: String = r["out"]
	var sums := _summary.search_all(out)
	var code := OS.get_process_exit_code(l["pid"]) if why == "" else -1
	if why != "":
		r["result"] = why
	elif sums.is_empty():
		r["result"] = "no result (exit %d; crashed or timed out?)" % code
	else:
		r["result"] = sums[-1].get_string().strip_edges()
	r["status"] = "pass" if why == "" and not sums.is_empty() and _fails.search(out) == null else "fail"
	changed.emit(k)


## Other Godot processes on this machine (not this one, not our checks):
## they skew timings. -1 where it can't tell.
func other_godots() -> int:
	if OS.get_name() != "Windows":
		return -1
	var out := []
	if OS.execute("tasklist", ["/FO", "CSV", "/NH"], out) != 0 or out.is_empty():
		return -1
	var mine := [OS.get_process_id()]
	for k in _live:
		mine.append(_live[k]["pid"])
	var n := 0
	for line in str(out[0]).split("\n"):
		var c := line.split("\",\"")
		if c.size() > 1 and c[0].to_lower().trim_prefix("\"").begins_with("godot") and not int(c[1]) in mine:
			n += 1
	return n


func _prune() -> void:
	var dirs := DirAccess.get_directories_at("user://test_runs")
	dirs.sort()
	for i in maxi(dirs.size() - RUNS_KEPT, 0):
		var d := "user://test_runs/" + dirs[i]
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d + "/" + f)
		DirAccess.remove_absolute(d)
