@tool
class_name FrameTrace
extends RefCounted
## Trace files (the Frame Budget add-on's profiler): saving, loading,
## summing up and comparing. A trace is JSON lines compressed with zstd
## (user://traces/<name>.trace): a header line, then one line a frame:
##   {"trace": 1, "name", "date", "rows": [names], "lanes": ["main", ...],
##    "frames": n, "machine": {...}}
##   {"i", "t" (frame start, ms from the first frame), "ms" (frame time),
##    "rows": {row: ms}, "mem" (static MB), "spans": [[name, start ms from
##    the frame's start, ms, lane]], "events": [[ms from the frame's start, text]]}
## No editor API: the Traces dock, the overlay and tools all use it.

const DIR := "user://traces"


static func save(path: String, header: Dictionary, frames: Array) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return FileAccess.get_open_error()
	var h := header.duplicate()
	h["trace"] = 1
	h["frames"] = frames.size()
	f.store_line(JSON.stringify(h))
	for fr in frames:
		f.store_line(JSON.stringify(fr))
	f.close()
	return OK


## {header, frames} or {} if it can't be read.
static func load_file(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var header = JSON.parse_string(f.get_line())
	if not header is Dictionary or not header.has("trace"):
		return {}
	var frames: Array = []
	while not f.eof_reached():
		var l := f.get_line()
		if l == "":
			continue
		var fr = JSON.parse_string(l)
		if fr is Dictionary:
			frames.append(fr)
	return {"header": header, "frames": frames, "path": path}


## The traces in DIR, newest first: [{name, path, size, time}].
static func list() -> Array:
	var out: Array = []
	if not DirAccess.dir_exists_absolute(DIR):
		return out
	var names := DirAccess.get_files_at(DIR)
	for n in names:
		if n.ends_with(".trace"):
			var p := DIR + "/" + n
			var f := FileAccess.open(p, FileAccess.READ)
			out.append({"name": n.get_basename(), "path": p, "time": FileAccess.get_modified_time(p),
				"size": f.get_length() if f else 0})
	out.sort_custom(func(a, b): return a["time"] > b["time"])
	return out


## Per marker over the trace: name -> {count, frames (that had it), total,
## avg (ms a frame over all frames), worst (most in one frame), longest
## (one span), lanes}. Rows (frame, GPU passes, ...) too, as "row:<name>".
static func summary(trace: Dictionary) -> Dictionary:
	var out := {}
	var frames: Array = trace.get("frames", [])
	var n := maxi(frames.size(), 1)
	for fr in frames:
		var per := {}
		for s in fr.get("spans", []):
			var name: String = s[0]
			per[name] = per.get(name, 0.0) + float(s[2])
			if not out.has(name):
				out[name] = {"count": 0, "frames": 0, "total": 0.0, "worst": 0.0, "longest": 0.0, "lanes": {}}
			var o: Dictionary = out[name]
			o["count"] += 1
			o["longest"] = maxf(o["longest"], float(s[2]))
			o["lanes"][int(s[3])] = true
		for name in per:
			var o: Dictionary = out[name]
			o["frames"] += 1
			o["total"] += per[name]
			o["worst"] = maxf(o["worst"], per[name])
		for r in fr.get("rows", {}):
			var v = fr["rows"][r]
			if v == null or (v is float and is_nan(v)):
				continue
			var key := "row:" + str(r)
			if not out.has(key):
				out[key] = {"count": 0, "frames": 0, "total": 0.0, "worst": 0.0, "longest": 0.0, "lanes": {}}
			var o: Dictionary = out[key]
			o["count"] += 1
			o["frames"] += 1
			o["total"] += float(v)
			o["worst"] = maxf(o["worst"], float(v))
			o["longest"] = o["worst"]
	for k in out:
		out[k]["avg"] = out[k]["total"] / (n if not k.begins_with("row:") else maxi(out[k]["frames"], 1))
	return out


## A against B, per marker / row: [{name, a_avg, b_avg, diff, a_worst,
## b_worst}], the biggest change first. A trace against itself: all 0.
static func compare(a: Dictionary, b: Dictionary) -> Array:
	var sa := summary(a)
	var sb := summary(b)
	var names := {}
	for k in sa:
		names[k] = true
	for k in sb:
		names[k] = true
	var out: Array = []
	for k in names:
		var x: Dictionary = sa.get(k, {})
		var y: Dictionary = sb.get(k, {})
		var aa: float = x.get("avg", 0.0)
		var bb: float = y.get("avg", 0.0)
		out.append({"name": k, "a_avg": aa, "b_avg": bb, "diff": bb - aa, "a_worst": x.get("worst", 0.0), "b_worst": y.get("worst", 0.0)})
	out.sort_custom(func(p, q): return absf(p["diff"]) > absf(q["diff"]))
	return out


## Frame indices, slowest first.
static func slowest_frames(trace: Dictionary) -> Array:
	var frames: Array = trace.get("frames", [])
	var idx := range(frames.size())
	idx.sort_custom(func(p, q): return float(frames[p]["ms"]) > float(frames[q]["ms"]))
	return idx
