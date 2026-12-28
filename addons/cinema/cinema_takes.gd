class_name CinemaTakes
extends Node
## Takes, like Unreal's Take Recorder (addons/cinema/README.md): you fly, it
## becomes keys. Sources come from the director (take_sources()): the add-on's
## own "camera" (the free camera, from the sequencer) and a game's (the space
## game: "ship" as you pilot the KESTREL 7, "both" the ship and the camera you
## see it through, from the pilot seat's take bar).
## A 3-2-1 countdown, then the shot's other tracks play (world, actors, events)
## while it samples 30 times a second in the shot's body frame from the
## playhead on. Stop: the samples are thinned to keys (Ramer-Douglas-Peucker:
## positions within 8 cm, turns within 0.8 degrees, values within 0.02) and kept
## as a take in the shot's "takes" meta (never overwritten: Take 1, Take 2...).
## The newest take fills the tracks over its time span; any older one can be
## picked again (apply()).

signal changed


## A source of the director's take_sources() ({} if none).
func source_info(src: String) -> Dictionary:
	for t in editor.director.take_sources():
		if t["id"] == src:
			return t
	return {}

const RATE := 30.0
const COUNTDOWN := 3.0
const TOL_POS := 0.08
const TOL_ROT := deg_to_rad(0.8)
const TOL_VALUE := 0.02

var editor # CinemaEditor
var source := ""
## "", "countdown", "recording"
var state := ""
var countdown := 0.0
var elapsed := 0.0
var start := 0.0
var shot_i := 0
var _samples := {} # prop -> [[t, value], ...]
var _next := 0.0


func busy() -> bool:
	return state != ""


func begin(src: String) -> String:
	var d: CinemaDirector = editor.director
	if busy():
		return "Already recording"
	var info := source_info(src)
	if info.is_empty():
		return "No such source"
	var why := d.take_blocked(src, editor._compact)
	if why != "":
		return why
	if d.shot(editor.shot_i) == null:
		editor.new_shot(src == "camera")
	source = src
	shot_i = editor.shot_i
	start = editor.playhead
	state = "countdown"
	countdown = COUNTDOWN
	_samples = {}
	for p in info["props"]:
		_samples[p] = []
	if src == "camera":
		d.pose(shot_i, start)
	return "Recording a %s take in %d…" % [src, int(COUNTDOWN)]


## Stops: keeps the take (if long enough) and fills the tracks with it.
## `cancel`: throw it away.
func finish(cancel := false) -> String:
	if not busy():
		return ""
	var was := state
	state = ""
	editor.director.take_stop()
	if cancel or was == "countdown" or elapsed < 0.2:
		return "Take cancelled"
	var a: Animation = editor.director.shot(shot_i)
	var take := {"name": "Take %d" % (takes(a).size() + 1), "source": source,
		"start": start, "end": start + elapsed, "tracks": {}}
	for p in _samples:
		take["tracks"][p] = thin(_samples[p], p)
	editor._undo_push("Take")
	var list := takes(a)
	list.append(take)
	a.set_meta("takes", list)
	apply(a, list.size() - 1)
	changed.emit()
	var keys := 0
	for p in take["tracks"]:
		keys += take["tracks"][p].size()
	return "%s saved: %s, %.1f s, %d samples → %d keys" % [take["name"], source, elapsed,
		_samples.values()[0].size(), keys]


static func takes(a: Animation) -> Array:
	return a.get_meta("takes", []) if a else []


## Puts take `i`'s keys on the shot's tracks over the take's time span.
static func apply(a: Animation, i: int) -> void:
	var take: Dictionary = takes(a)[i]
	var t0: float = take["start"] - 0.0005
	var t1: float = take["end"] + 0.0005
	for p: String in take["tracks"]:
		var tr := CinemaDirector.track_of(a, p, false)
		if tr != -1:
			for k in range(a.track_get_key_count(tr) - 1, -1, -1):
				var kt := a.track_get_key_time(tr, k)
				if kt >= t0 and kt <= t1:
					a.track_remove_key(tr, k)
		for kv in take["tracks"][p]:
			CinemaDirector.set_key(a, p, kv[0], kv[1])
	a.set_meta("active_take", i)
	CinemaDirector.fit_length(a)


func _process(delta: float) -> void:
	if state == "countdown":
		countdown -= delta
		if countdown <= 0.0:
			state = "recording"
			elapsed = 0.0
			_next = 0.0
			editor.director.take_play(shot_i, start, source_info(source).get("skip", []))
			_sample()
	elif state == "recording":
		elapsed += delta
		if elapsed >= _next:
			_sample()


func _sample() -> void:
	_next = elapsed + 1.0 / RATE
	var d: CinemaDirector = editor.director
	var a := d.shot(shot_i)
	var b := d.shot_body(a)
	if b == null:
		return
	var inv := b.global_transform.affine_inverse()
	var t := start + elapsed
	if _samples.has("cam_pos"):
		var cam: Camera3D = d.take_camera(source)
		var xf := inv * cam.global_transform
		_samples["cam_pos"].append([t, xf.origin])
		_samples["cam_rot"].append([t, xf.basis.orthonormalized().get_rotation_quaternion()])
		_samples["cam_fov"].append([t, cam.fov])
	d.sample_take(source, inv, _samples, t)


## Fewest keys that stay within tolerance of the samples (Ramer-Douglas-Peucker
## against straight-line / slerp in between; the cubic curves through the kept
## keys are smoother still). Turns are kept on one side as they go.
static func thin(samples: Array, prop: String) -> Array:
	var n := samples.size()
	if n <= 2:
		return samples.duplicate()
	if samples[0][1] is Quaternion:
		for i in range(1, n):
			if (samples[i][1] as Quaternion).dot(samples[i - 1][1]) < 0.0:
				samples[i][1] = -(samples[i][1] as Quaternion)
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var lo0 := 0
	var hi0 := n - 1
	if n >= 4:
		# A key one sample in from each end: the shot's keys outside the take
		# then bend only those 1/30 s, never the take's curve.
		keep[1] = 1
		keep[n - 2] = 1
		lo0 = 1
		hi0 = n - 2
	var stack := [[lo0, hi0]]
	while not stack.is_empty():
		var seg: Array = stack.pop_back()
		var lo: int = seg[0]
		var hi: int = seg[1]
		if hi - lo < 2:
			continue
		var worst := 0.0
		var at := -1
		for j in range(lo + 1, hi):
			var e := _err(samples[lo], samples[hi], samples[j])
			if e > worst:
				worst = e
				at = j
		if worst > 1.0:
			keep[at] = 1
			stack.append([lo, at])
			stack.append([at, hi])
	# The tracks are cubic: add keys where the cubic through the kept ones
	# still strays (rare; a sharp turn between two far keys).
	if not (samples[0][1] is float or samples[0][1] is int):
		for _pass in 50:
			var idx := []
			for i in n:
				if keep[i]:
					idx.append(i)
			var worst := 1.0
			var at := -1
			for s in idx.size() - 1:
				for j in range(idx[s] + 1, idx[s + 1]):
					var e := _cubic_err(samples, idx, s, j)
					if e > worst:
						worst = e
						at = j
			if at == -1:
				break
			keep[at] = 1
	var out := []
	for i in n:
		if keep[i]:
			out.append(samples[i])
	return out


## Error (in tolerances) of sample `j` against the cubic through the kept keys
## idx[s] -> idx[s + 1] (as Animation's cubic value tracks interpolate).
static func _cubic_err(samples: Array, idx: Array, s: int, j: int) -> float:
	var ia: int = idx[s]
	var ib: int = idx[s + 1]
	var ipre: int = idx[s - 1] if s > 0 else ia
	var ipost: int = idx[s + 2] if s + 2 < idx.size() else ib
	var ta: float = samples[ia][0]
	var tb: float = samples[ib][0] - ta
	var tpre: float = samples[ipre][0] - ta
	var tpost: float = samples[ipost][0] - ta
	var w: float = (float(samples[j][0]) - ta) / maxf(tb, 0.0001)
	var va: Variant = samples[ia][1]
	if va is Vector3:
		var c := (va as Vector3).cubic_interpolate_in_time(samples[ib][1], samples[ipre][1], samples[ipost][1], w, tb, tpre, tpost)
		return c.distance_to(samples[j][1]) / TOL_POS
	var q := (va as Quaternion).spherical_cubic_interpolate_in_time(samples[ib][1], samples[ipre][1], samples[ipost][1], w, tb, tpre, tpost)
	return q.angle_to(samples[j][1]) / TOL_ROT


## Error of sample `m` against the straight line from `a` to `b`, in tolerances.
static func _err(a: Array, b: Array, m: Array) -> float:
	var u := (float(m[0]) - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
	var va: Variant = a[1]
	if va is Vector3:
		return (m[1] as Vector3).distance_to((va as Vector3).lerp(b[1], u)) / TOL_POS
	if va is Quaternion:
		return (m[1] as Quaternion).angle_to((va as Quaternion).slerp(b[1], u)) / TOL_ROT
	return absf(float(m[1]) - lerpf(float(va), float(b[1]), u)) / TOL_VALUE
