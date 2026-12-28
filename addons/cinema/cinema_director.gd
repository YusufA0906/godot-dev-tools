class_name CinemaDirector
extends Node
## Cinema add-on (addons/cinema/README.md): plays a sequence of shots in any
## scene, for the sequencer's previews (F8, cinema_editor.gd) and Movie Maker
## recordings (record/record_cinematic.gd). A game extends this class for its
## own world, tracks and events.
##
## A sequence is an AnimationLibrary file (in the sequences folder, project
## setting cinema/sequences_dir, default res://cinematics); each of its
## animations is one shot, played in name order with a cut (or a blend) between
## them. The shot's tracks animate this node's properties (paths ".:cam_pos"
## ...), so they are plain AnimationPlayer tracks: cubic and bezier curves,
## method-call events and audio tracks (on the Music / Sfx players) all work,
## and the Godot editor's Animation panel can edit them (cinema_director.tscn).
##
## Positions and turns are in the frame of the shot's frame node (the
## animation's "body" meta: a Node3D's name in the scene; "" = the world), so
## a shot stays on something that moves.
##
## While a shot plays: the camera is the director's (camera()), every UI layer
## is hidden, and everything is put back when the sequence ends or stop() is
## called. A game changes what happens through the hooks at the end of this
## file (frames, camera, the world's own tracks, look-at targets, takes, the
## editor's rows and events); each has a plain default for any scene.

signal finished

## Animated by the shots (body frame).
@export var cam_pos := Vector3.ZERO
@export var cam_rot := Quaternion.IDENTITY
## Vertical field of view (degrees).
@export var cam_fov := 70.0
## Focus distance (m); 0 = no depth of field.
@export var cam_focus := 0.0
## 0 = clear, 1 = black.
@export var fade := 0.0
## Look-at: the camera's keyed turn blends towards a target. LOOK_NONE,
## LOOK_POINT, or a game's own target id (target_world()).
@export var look_target := 0
## The target point for LOOK_POINT (body frame).
@export var look_point := Vector3.ZERO
## 0 = the keyed turn, 1 = aimed straight at the target.
@export var look_weight := 1.0
## Camera feel (round 2, phase 2). CAM_FREE: the keyed pose; CAM_ORBIT: round
## the look-at target (or the look point) at orbit_yaw / orbit_pitch (degrees)
## and orbit_dist (m), aimed at it.
@export var cam_mode := 0
@export var orbit_yaw := 0.0
@export var orbit_pitch := 20.0
@export var orbit_dist := 50.0
## Dolly zoom: > 0 = the view is this many metres across at the target; the
## field of view follows the distance (the Vertigo effect as the camera moves).
@export var dolly_width := 0.0
## 0..1: handheld shake (slow sway, ~1.5 degrees at 1).
@export var cam_shake := 0.0

## Library name inside the AnimationPlayer.
const LIB := &"seq"
## The sequences folder (project setting cinema/sequences_dir).
static var SEQ_DIR: String:
	get: return str(ProjectSettings.get_setting("cinema/sequences_dir", "res://cinematics"))
## Track paths the director reads (anything else is a plain track: audio, events).
const CAM_TRACKS := ["cam_pos", "cam_rot"]
const LOOK_NONE := 0
const LOOK_POINT := 3
## Float properties: bezier tracks (curves with tangent handles, edited in the
## curve editor); so is any track keyed with a float. Everything else is a
## value track (cubic; steps for STEP_PROPS and any track keyed with an int).
const FLOAT_PROPS := ["cam_fov", "cam_focus", "fade", "look_weight",
	"orbit_yaw", "orbit_pitch", "orbit_dist", "dolly_width", "cam_shake"]
const STEP_PROPS := ["look_target", "cam_mode"]
const CAM_FREE := 0
const CAM_ORBIT := 1
## Blends into a shot (its "blend_in" meta {kind, time}); a cut is the default.
const BLENDS := ["cut", "crossfade", "black", "white"]
var library: AnimationLibrary
var library_path := ""
## Shot names in play order.
var shots: Array[StringName] = []
var playing := false
## Offline recording (Movie Maker): terrain is built fully every frame, and
## there is a black pre-roll before the first shot (see record_cinematic.gd).
var capture := false
## Frames of black held before the first shot while the ground builds.
var preroll_frames := 0
## Keep the editor's panel (and the dev console) visible while playing.
var keep_editor := false
var shot_index := -1
var shot_time := 0.0
## Total seconds played (for tests and the recorder).
var elapsed := 0.0

@onready var player: AnimationPlayer = $AnimationPlayer
@onready var music: AudioStreamPlayer = $Music
@onready var sfx: AudioStreamPlayer = $Sfx
@onready var _overlay: ColorRect = $Overlay/Fade

var _body: Node3D
var _saved := {}
var _hidden_layers: Array[CanvasLayer] = []
## The world frame ("" body): a Node3D at the origin.
var _world: Node3D
## The director's own camera (camera()'s default).
var _own_cam: Camera3D
var _fly_turn := Vector2.ZERO
var _dof: CameraAttributesPractical
var _preroll := 0
var _single := false
var _pose_saved := {}
## Take recording (cinema_takes.gd): the shot plays its other tracks (the
## world's, actors not being recorded, events) while you fly; the props being recorded are left alone.
var taking := false
var take_skip: Array = []
## The crossfade's frozen frame of the outgoing shot, and its opacity now.
var blend_alpha := 0.0
## The dip overlay's opacity now (black / white blends).
var dip := 0.0
var _xfade: TextureRect
var _xfade_end := 0.0
var _xfade_time := 0.0


func _ready() -> void:
	process_priority = -20 # before the clock's lighting (-10) and everything that draws
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.animation_finished.connect(_on_shot_done, CONNECT_DEFERRED)
	_overlay.visible = false
	_xfade = TextureRect.new()
	_xfade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_xfade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_xfade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_xfade.stretch_mode = TextureRect.STRETCH_SCALE
	_xfade.visible = false
	$Overlay.add_child(_xfade)
	$Overlay.move_child(_xfade, 0)
	_world = Node3D.new()
	_world.name = "World"
	add_child(_world)


# ------------------------------------------------------------------ sequences

## Every sequence file, sorted.
static func sequence_files() -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(SEQ_DIR):
		return out
	for f in DirAccess.get_files_at(SEQ_DIR):
		if f.ends_with(".tres") or f.ends_with(".res"):
			out.append(SEQ_DIR.path_join(f))
	out.sort()
	return out


## Loads a sequence (an AnimationLibrary file) into the player.
func load_sequence(path: String) -> bool:
	var lib := load(path) as AnimationLibrary
	if lib == null:
		push_warning("CinemaDirector: no sequence at %s" % path)
		return false
	use_library(lib, path)
	return true


func use_library(lib: AnimationLibrary, path := "") -> void:
	if player.has_animation_library(LIB):
		player.remove_animation_library(LIB)
	library = lib
	library_path = path
	for n in lib.get_animation_list():
		upgrade(lib.get_animation(n))
	player.add_animation_library(LIB, lib)
	refresh_shots()


func refresh_shots() -> void:
	shots.clear()
	if library:
		for n in library.get_animation_list():
			shots.append(n)
	shots.sort_custom(func(a, b): return String(a) < String(b))


func save() -> String:
	if library == null or library_path == "":
		return "Nothing to save"
	var err := ResourceSaver.save(library, library_path)
	return "Saved %s" % library_path if err == OK else "Save failed (%d)" % err


func shot(i: int) -> Animation:
	return library.get_animation(shots[i]) if library and i >= 0 and i < shots.size() else null


## The shot's frame node (its "body" meta), null if it isn't in the scene.
func shot_body(a: Animation) -> Node3D:
	var nm: String = a.get_meta("body", default_frame_name()) if a else default_frame_name()
	return frame_node(nm)


func length() -> float:
	var t := 0.0
	for i in shots.size():
		t += shot(i).length
	return t


# ------------------------------------------------------------------- playing

## Plays the loaded sequence from its first shot (`from` > 0: a later one).
## Returns "" or why it can't.
func play(from := 0, only_one := false) -> String:
	if library == null or shots.is_empty():
		return "No shots"
	var why := play_blocked()
	if why != "":
		return why
	if playing:
		stop()
	_single = only_one
	_begin()
	elapsed = 0.0
	_preroll = preroll_frames if capture else 0
	_xfade_end = 0.0
	blend_alpha = 0.0
	_start_shot(clampi(from, 0, shots.size() - 1))
	return ""


func stop() -> void:
	if not playing:
		return
	player.stop()
	_end()
	finished.emit()


func _process(delta: float) -> void:
	if taking:
		player.advance(delta)
		shot_time = player.current_animation_position
		_apply_take()
		return
	if not playing:
		return
	if _preroll > 0:
		# Recording: black while the first view's ground and plants build.
		_preroll -= 1
		fade = 1.0
		player.seek(0.0, true)
		fade = 1.0
		_apply()
		if capture:
			settle_view()
		if _preroll == 0:
			# (a shot without a Fade track would stay black otherwise)
			fade = 0.0
		return
	player.advance(delta)
	shot_time = player.current_animation_position
	elapsed += delta
	_apply()
	if capture:
		settle_view()


func _start_shot(i: int, cut := false) -> void:
	if cut and blend_of(shot(i))["kind"] == "crossfade":
		_freeze_frame(blend_of(shot(i))["time"])
	shot_index = i
	shot_time = 0.0
	var a := shot(i)
	var b := shot_body(a)
	if b == null:
		push_warning("CinemaDirector: shot %s has no body" % shots[i])
		stop()
		return
	use_frame(b)
	_reset_defaults()
	player.play(LIB + "/" + shots[i])
	player.seek(0.0, true)
	_apply()
	rebase()
	_apply()
	if not capture:
		prepare_cut(b, _cam().global_position)


func _on_shot_done(_name: StringName) -> void:
	if not playing:
		return
	if _single or shot_index + 1 >= shots.size():
		stop()
		return
	_start_shot(shot_index + 1, true)


## A shot's blend in: {"kind": cut / crossfade / black / white, "time": s}.
static func blend_of(a: Animation) -> Dictionary:
	var d: Dictionary = a.get_meta("blend_in", {}) if a else {}
	return {"kind": d.get("kind", "cut"), "time": float(d.get("time", 0.5))}


## Crossfade: the last drawn frame (the outgoing shot) is held over the new
## shot and fades out (a GPU read-back at the cut, where the ground is built
## anyway). Headless there is no frame; only the opacity runs.
func _freeze_frame(t: float) -> void:
	_xfade_time = maxf(t, 0.05)
	_xfade_end = elapsed + _xfade_time
	_xfade.texture = null
	if DisplayServer.get_name() != "headless":
		var img := get_viewport().get_texture().get_image()
		if img and not img.is_empty():
			_xfade.texture = ImageTexture.create_from_image(img)


## Values a shot doesn't animate start from these each shot.
func _reset_defaults() -> void:
	cam_fov = _saved.get("fov", 70.0)
	cam_focus = 0.0
	fade = 0.0
	look_target = LOOK_NONE
	look_weight = 1.0
	cam_mode = CAM_FREE
	orbit_yaw = 0.0
	orbit_pitch = 20.0
	orbit_dist = 50.0
	dolly_width = 0.0
	cam_shake = 0.0
	reset_defaults()


func has_track(a: Animation, prop: String) -> bool:
	return a != null and track_of(a, prop, false) != -1


## Plays shot `i` from `t` for a take: only the world's tracks, actors (unless
## being recorded or flown: `skip`) and events are applied; the camera is yours.
func take_play(i: int, t: float, skip: Array) -> void:
	var a := shot(i)
	if a == null:
		return
	shot_index = i
	_body = shot_body(a)
	take_skip = skip
	taking = true
	_reset_defaults()
	player.play(LIB + "/" + shots[i])
	player.seek(t, true)
	_apply_take()


func take_stop() -> void:
	if not taking:
		return
	taking = false
	player.pause()


func _apply_take() -> void:
	var a := shot(shot_index)
	if a == null or _body == null:
		return
	apply_world(a, _body)
	apply_actors(a, _body, take_skip)


## The editor's scrub: shows shot `i` at `t` from the camera without playing
## (the free camera then flies on from there). Actors are put back by
## end_pose() when the editor closes.
func pose(i: int, t: float) -> void:
	var a := shot(i)
	if a == null or playing:
		return
	var b := shot_body(a)
	if b == null:
		return
	edit_frame(b)
	_body = b
	shot_index = i
	var first := not _pose_saved.has("fov")
	if first:
		_pose_saved["fov"] = _cam().fov
		_pose_saved["attributes"] = _cam().attributes
	_saved["fov"] = _pose_saved["fov"]
	_saved["attributes"] = _pose_saved["attributes"]
	pose_save(_pose_saved, first)
	_reset_defaults()
	player.play(LIB + "/" + shots[i])
	player.seek(t, true)
	player.pause()
	if has_track(a, "fade"):
		fade = 0.0 # editing: never black
	_apply()
	if not has_track(a, "cam_fov"):
		_cam().fov = _pose_saved["fov"]


## Puts back what pose() moved (actors, the lens).
func end_pose() -> void:
	if _pose_saved.is_empty() or playing:
		_pose_saved.clear()
		return
	_cam().fov = _pose_saved["fov"]
	_cam().attributes = _pose_saved["attributes"]
	pose_restore(_pose_saved)
	_pose_saved.clear()
	_body = null


# --------------------------------------------------------------- apply a frame

func _cam() -> Camera3D:
	return camera()


## Puts the animated values on the world.
func _apply() -> void:
	var a := shot(shot_index)
	var b := _body
	apply_world(a, b)
	var cam := _cam()
	if has_track(a, "cam_pos"):
		cam.global_transform = b.global_transform * Transform3D(Basis(cam_rot.normalized()), cam_pos)
	cam.fov = cam_fov
	_set_focus(cam_focus)
	apply_actors(a, b, [])
	if has_track(a, "cam_mode") and cam_mode == CAM_ORBIT:
		_apply_orbit(b)
	else:
		_apply_look(a, b)
	_apply_dolly(a, b)
	if playing:
		_apply_shake(a, b)
	_apply_overlay(a)


## The fade track, the dips of black / white blends (half the blend's time
## out of the shot before, half into this one) and the crossfade's frame.
func _apply_overlay(a: Animation) -> void:
	dip = 0.0
	var white := false
	if playing:
		var bl := blend_of(a)
		if bl["kind"] in ["black", "white"]:
			var h: float = maxf(bl["time"] * 0.5, 0.01)
			if shot_time < h:
				dip = 1.0 - shot_time / h
				white = bl["kind"] == "white"
		var nxt := shot(shot_index + 1) if not _single else null
		if nxt:
			var bn := blend_of(nxt)
			if bn["kind"] in ["black", "white"]:
				var h: float = maxf(bn["time"] * 0.5, 0.01)
				if shot_time > a.length - h:
					var d := clampf((shot_time - (a.length - h)) / h, 0.0, 1.0)
					if d > dip:
						dip = d
						white = bn["kind"] == "white"
	var f := clampf(fade, 0.0, 1.0)
	var c := Color(0, 0, 0, f)
	if dip > f:
		c = Color(1, 1, 1, dip) if white else Color(0, 0, 0, dip)
	_overlay.visible = playing and c.a > 0.001
	_overlay.color = c
	blend_alpha = clampf((_xfade_end - elapsed) / maxf(_xfade_time, 0.001), 0.0, 1.0) if playing else 0.0
	_xfade.visible = blend_alpha > 0.001 and _xfade.texture != null
	_xfade.modulate.a = blend_alpha


## Where orbit and dolly zoom aim (body frame): the look-at target, else the
## look point; INF if neither.
func aim_local(b: Node3D) -> Vector3:
	var w := look_world(b)
	if w != Vector3.INF:
		return b.to_local(w)
	if has_track(shot(shot_index), "look_point"):
		return look_point
	return Vector3.INF


## The orbit's frame round a target (body frame): up along `up_dir` (a game's
## local_up(); +Y by default), yaw 0 towards the frame's +Z (or +X when up is
## near it).
static func orbit_basis(target: Vector3, up_dir := Vector3.UP) -> Basis:
	var up := up_dir.normalized() if up_dir.length() > 0.001 else Vector3.UP
	var ref := Vector3.BACK if absf(up.dot(Vector3.BACK)) < 0.95 else Vector3.RIGHT
	var x := (ref - up * ref.dot(up)).normalized()
	return Basis(x, up, x.cross(up))


static func orbit_pos(target: Vector3, yaw: float, pitch: float, dist: float, up_dir := Vector3.UP) -> Vector3:
	var o := orbit_basis(target, up_dir)
	var p := deg_to_rad(pitch)
	var dir := o.x * cos(p) + o.y * sin(p)
	return target + dir.rotated(o.y, deg_to_rad(yaw)) * dist


## yaw, pitch (degrees), distance of a camera point round a target (body frame).
static func orbit_from(target: Vector3, pos: Vector3, up_dir := Vector3.UP) -> Vector3:
	var o := orbit_basis(target, up_dir)
	var rel := pos - target
	var dist := rel.length()
	if dist < 0.001:
		return Vector3(0.0, 0.0, 0.0)
	var pitch := rad_to_deg(asin(clampf(rel.dot(o.y) / dist, -1.0, 1.0)))
	var h := rel - o.y * rel.dot(o.y)
	var yaw := rad_to_deg(o.x.signed_angle_to(h, o.y)) if h.length() > 0.001 else 0.0
	return Vector3(yaw, pitch, dist)


func _apply_orbit(b: Node3D) -> void:
	var target := aim_local(b)
	if target == Vector3.INF:
		return
	var cam := _cam()
	var pos := orbit_pos(target, orbit_yaw, orbit_pitch, maxf(orbit_dist, 0.1), local_up(target))
	cam.global_position = b.to_global(pos)
	var d := b.to_global(target) - cam.global_position
	var up := world_up(b, cam.global_position)
	if absf(d.normalized().dot(up)) > 0.999:
		up = b.global_basis * orbit_basis(target, local_up(target)).z
	cam.global_basis = Basis.looking_at(d, up)


## Dolly zoom: the lens follows the distance so the target keeps its size.
func _apply_dolly(a: Animation, b: Node3D) -> void:
	if not has_track(a, "dolly_width") or dolly_width <= 0.0:
		return
	var target := aim_local(b)
	if target == Vector3.INF:
		return
	var cam := _cam()
	var d := maxf(cam.global_position.distance_to(b.to_global(target)), 0.01)
	cam.fov = dolly_fov(dolly_width, d, _aspect())


static func dolly_fov(width: float, dist: float, aspect: float) -> float:
	return clampf(rad_to_deg(2.0 * atan(width * 0.5 / dist / maxf(aspect, 0.1))), 2.0, 150.0)


## Horizontal metres seen at `dist` through a vertical fov (the dolly key's value).
static func view_width(fov: float, dist: float, aspect: float) -> float:
	return 2.0 * dist * tan(deg_to_rad(fov) * 0.5) * aspect


func _aspect() -> float:
	var s := get_viewport().get_visible_rect().size
	return s.x / maxf(s.y, 1.0)


## Handheld shake and ship rumble: sums of sines at unrelated frequencies on
## the sequence's clock, so a recording repeats exactly. After everything
## else; only while playing (keys taken in the editor stay clean).
func _apply_shake(a: Animation, b: Node3D) -> void:
	if not (has_track(a, "cam_pos") or (has_track(a, "cam_mode") and cam_mode == CAM_ORBIT)):
		return # the camera isn't set each frame: offsets would add up
	var cam := _cam()
	var amt := clampf(cam_shake, 0.0, 1.0) if has_track(a, "cam_shake") else 0.0
	var rum := rumble(a, cam)
	if amt <= 0.0 and rum <= 0.0:
		return
	var o := shake_offsets(elapsed, amt, rum)
	cam.global_basis = cam.global_basis * Basis.from_euler(o[0])
	cam.global_position += cam.global_basis * (o[1] as Vector3)


## [turn (radians, pitch / yaw / roll), move (m, camera frame)] at time `t`.
static func shake_offsets(t: float, amt: float, rum: float) -> Array:
	var r := Vector3(_wave(t, 0.53, 1.31, 2.87, 0.0) * 1.1, _wave(t, 0.41, 1.07, 3.13, 1.7) * 1.4,
		_wave(t, 0.37, 0.89, 2.21, 3.1) * 0.5) * amt
	r += Vector3(_wave(t, 9.1, 13.7, 21.3, 0.4) * 0.5, _wave(t, 8.3, 12.9, 19.7, 2.2) * 0.5,
		_wave(t, 7.7, 11.3, 17.9, 4.0) * 0.25) * rum
	var m := Vector3(_wave(t, 0.31, 0.83, 1.9, 5.0), _wave(t, 0.47, 1.13, 2.3, 6.1), 0.0) * 0.03 * amt
	return [r * deg_to_rad(1.0), m]


static func _wave(t: float, f1: float, f2: float, f3: float, ph: float) -> float:
	return sin(TAU * f1 * t + ph) * 0.6 + sin(TAU * f2 * t + ph * 1.7) * 0.3 + sin(TAU * f3 * t + ph * 2.3) * 0.1


## The camera's place at `t` from a shot's tracks alone (body frame; INF if
## none): the editor's 3D path.
func path_point(a: Animation, t: float) -> Vector3:
	var mode: Variant = sample(a, "cam_mode", t)
	if mode != null and int(mode) == CAM_ORBIT:
		var tgt := Vector3.INF
		var lt: Variant = sample(a, "look_target", t)
		if lt != null and int(lt) not in [LOOK_NONE, LOOK_POINT]:
			tgt = target_from_tracks(a, t, int(lt))
		elif sample(a, "look_point", t) != null:
			tgt = sample(a, "look_point", t)
		if tgt != Vector3.INF:
			var y: Variant = sample(a, "orbit_yaw", t)
			var p: Variant = sample(a, "orbit_pitch", t)
			var d: Variant = sample(a, "orbit_dist", t)
			return orbit_pos(tgt, y if y != null else 0.0, p if p != null else 20.0, d if d != null else 50.0, local_up(tgt))
	var c: Variant = sample(a, "cam_pos", t)
	return c if c != null else Vector3.INF


## The look-at target in world space, or INF (none, or not there).
func look_world(b: Node3D) -> Vector3:
	if look_target == LOOK_POINT:
		return b.global_transform * look_point
	if look_target != LOOK_NONE:
		return target_world(look_target, b)
	return Vector3.INF


## Turns the camera towards the look-at target by look_weight (its up stays
## away from the body, as the keyed views have it).
func _apply_look(a: Animation, b: Node3D) -> void:
	if not has_track(a, "look_target") or look_target == LOOK_NONE or look_weight <= 0.0:
		return
	var target := look_world(b)
	if target == Vector3.INF:
		return
	var cam := _cam()
	var d := target - cam.global_position
	if d.length() < 0.05:
		return
	var up := world_up(b, cam.global_position)
	if absf(d.normalized().dot(up)) > 0.999:
		up = cam.global_basis.y
	var aim := Basis.looking_at(d, up).get_rotation_quaternion()
	var have := cam.global_basis.orthonormalized().get_rotation_quaternion()
	cam.global_basis = Basis(have.slerp(aim, clampf(look_weight, 0.0, 1.0)))


func _set_focus(d: float) -> void:
	var cam := _cam()
	if d <= 0.0:
		if cam.attributes == _dof:
			cam.attributes = _saved.get("attributes")
		return
	if _dof == null:
		_dof = CameraAttributesPractical.new()
		_dof.dof_blur_amount = 0.08
	_dof.dof_blur_near_enabled = true
	_dof.dof_blur_near_distance = d * 0.45
	_dof.dof_blur_near_transition = d * 0.35
	_dof.dof_blur_far_enabled = true
	_dof.dof_blur_far_distance = d * 1.6
	_dof.dof_blur_far_transition = d * 2.0
	cam.attributes = _dof


# -------------------------------------------------------------- hooks on / off

func _begin() -> void:
	playing = true
	var cam := _cam()
	_saved = {
		"fov": cam.fov,
		"near": cam.near,
		"attributes": cam.attributes,
		"cam": cam.global_transform,
		"view_cam": get_viewport().get_camera_3d(),
		"mouse": Input.mouse_mode,
	}
	stage_begin(_saved)
	cam.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if not keep_editor else Input.mouse_mode
	_hide_ui(true)


func _end() -> void:
	playing = false
	_xfade.visible = false
	_xfade.texture = null
	blend_alpha = 0.0
	dip = 0.0
	var cam := _cam()
	_overlay.visible = false
	fade = 0.0
	music.stop()
	sfx.stop()
	cam.fov = _saved["fov"]
	cam.near = _saved["near"]
	cam.attributes = _saved["attributes"]
	_hide_ui(false)
	stage_end(_saved)
	Input.mouse_mode = _saved["mouse"]
	_body = null


func _hide_ui(hide: bool) -> void:
	if not hide:
		for l in _hidden_layers:
			if is_instance_valid(l):
				l.visible = true
		_hidden_layers.clear()
		return
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var l := n as CanvasLayer
		if l == $Overlay or not l.visible:
			continue
		if keep_editor and keeps_layer(l):
			continue
		l.visible = false
		_hidden_layers.append(l)


# ---------------------------------------------------------------- shot events
# Method-call tracks on "." call these (a game adds its own).

## Music from a file (Music bus); "" stops it.
func play_music(path: String, volume_db := -3.0) -> void:
	if path == "":
		music.stop()
		return
	music.stream = load(path) as AudioStream
	music.volume_db = volume_db
	music.play()


# -------------------------------------------------------------- key editing
# Used by the in-game editor (cinema_editor.gd) and the sequence builders.

## The track for a director property (value or bezier), made if missing:
## float properties get a bezier track, steps a constant one, the rest cubic.
static func track_of(a: Animation, prop: String, make := true, value: Variant = null) -> int:
	var path := NodePath(".:" + prop)
	var i := a.find_track(path, Animation.TYPE_VALUE)
	if i == -1:
		i = a.find_track(path, Animation.TYPE_BEZIER)
	if i == -1 and make:
		if FLOAT_PROPS.has(prop) or value is float:
			i = a.add_track(Animation.TYPE_BEZIER)
			a.track_set_path(i, path)
		else:
			i = a.add_track(Animation.TYPE_VALUE)
			a.track_set_path(i, path)
			if STEP_PROPS.has(prop) or value is int:
				a.value_track_set_update_mode(i, Animation.UPDATE_DISCRETE)
				a.track_set_interpolation_type(i, Animation.INTERPOLATION_NEAREST)
			else:
				a.value_track_set_update_mode(i, Animation.UPDATE_CONTINUOUS)
				a.track_set_interpolation_type(i, Animation.INTERPOLATION_CUBIC)
	return i


static func prop_of(a: Animation, i: int) -> String:
	return String(a.track_get_path(i)).trim_prefix(".:")


static func is_bezier(a: Animation, i: int) -> bool:
	return a.track_get_type(i) == Animation.TYPE_BEZIER


## A key's value, whatever the track type.
static func key_value(a: Animation, i: int, k: int) -> Variant:
	return a.bezier_track_get_key_value(i, k) if is_bezier(a, i) else a.track_get_key_value(i, k)


## A property's value at `t` in a shot (null: no track).
static func sample(a: Animation, prop: String, t: float) -> Variant:
	var i := track_of(a, prop, false)
	if i == -1:
		return null
	if is_bezier(a, i):
		return a.bezier_track_interpolate(i, t)
	return a.value_track_interpolate(i, t)


## Old sequences: float value tracks become bezier tracks (same keys, smooth).
static func upgrade(a: Animation) -> void:
	for i in range(a.get_track_count() - 1, -1, -1):
		if a.track_get_type(i) != Animation.TYPE_VALUE:
			continue
		var prop := prop_of(a, i)
		if not FLOAT_PROPS.has(prop) and not (a.track_get_key_count(i) > 0 and a.track_get_key_value(i, 0) is float):
			continue
		var keys := []
		for k in a.track_get_key_count(i):
			keys.append([a.track_get_key_time(i, k), float(a.track_get_key_value(i, k))])
		var linear := a.track_get_interpolation_type(i) == Animation.INTERPOLATION_LINEAR
		a.remove_track(i)
		var j := track_of(a, prop, true, 0.0)
		for kv in keys:
			a.bezier_track_insert_key(j, kv[0], kv[1])
		smooth_bezier(a, j, linear)


## Handles of hand-tuned bezier keys (the curve editor) are kept: "prop@t".
static func manual_handles(a: Animation) -> Dictionary:
	if not a.has_meta("manual_handles"):
		a.set_meta("manual_handles", {})
	return a.get_meta("manual_handles")


static func handle_key(prop: String, t: float) -> String:
	return "%s@%.3f" % [prop, t]


## A hand-tuned key moved from `from` to `to` stays hand-tuned.
static func move_manual(a: Animation, prop: String, from: float, to: float) -> void:
	var m := manual_handles(a)
	var k := handle_key(prop, from)
	if m.has(k):
		m.erase(k)
		m[handle_key(prop, to)] = true


## Ease presets for one key (how the track leaves it). Value tracks (camera,
## ship, look-at): the key's transition; bezier tracks: its handles.
const EASES_VALUE := {"Smooth": 1.0, "Ease in": 2.0, "Ease out": 0.5, "Ease in-out": -2.0, "Hold": 0.0}
const EASES_BEZIER := ["Auto", "Flat", "Linear"]


static func set_ease(a: Animation, i: int, k: int, preset: String) -> void:
	if not is_bezier(a, i):
		a.track_set_key_transition(i, k, EASES_VALUE.get(preset, 1.0))
		return
	var prop := prop_of(a, i)
	var t := a.track_get_key_time(i, k)
	var m := manual_handles(a)
	if preset == "Auto":
		m.erase(handle_key(prop, t))
		smooth_bezier(a, i)
		return
	var n := a.track_get_key_count(i)
	var v := a.bezier_track_get_key_value(i, k)
	var tp := a.track_get_key_time(i, k - 1) if k > 0 else t - 1.0
	var tn := a.track_get_key_time(i, k + 1) if k < n - 1 else t + 1.0
	var vp := a.bezier_track_get_key_value(i, k - 1) if k > 0 else v
	var vn := a.bezier_track_get_key_value(i, k + 1) if k < n - 1 else v
	var din := (t - tp) / 3.0
	var dout := (tn - t) / 3.0
	if preset == "Flat":
		a.bezier_track_set_key_in_handle(i, k, Vector2(-din, 0.0))
		a.bezier_track_set_key_out_handle(i, k, Vector2(dout, 0.0))
	else:
		a.bezier_track_set_key_in_handle(i, k, Vector2(-din, (vp - v) / 3.0))
		a.bezier_track_set_key_out_handle(i, k, Vector2(dout, (vn - v) / 3.0))
	m[handle_key(prop, t)] = true


## The preset a key has now ("" when hand-shaped).
static func ease_of(a: Animation, i: int, k: int) -> String:
	if not is_bezier(a, i):
		var tr := a.track_get_key_transition(i, k)
		for e in EASES_VALUE:
			if is_equal_approx(EASES_VALUE[e], tr):
				return e
		return ""
	return "" if manual_handles(a).has(handle_key(prop_of(a, i), a.track_get_key_time(i, k))) else "Auto"


## Smooth tangents on a bezier track (Catmull-Rom slopes, flat at the ends
## and at peaks, so a curve never overshoots its keys); `linear`: straight.
static func smooth_bezier(a: Animation, i: int, linear := false) -> void:
	var n := a.track_get_key_count(i)
	var prop := prop_of(a, i)
	var manual := manual_handles(a)
	for k in n:
		var t := a.track_get_key_time(i, k)
		if manual.has(handle_key(prop, t)):
			continue
		var v := a.bezier_track_get_key_value(i, k)
		var tp := t - 1.0
		var vp := v
		var tn := t + 1.0
		var vn := v
		if k > 0:
			tp = a.track_get_key_time(i, k - 1)
			vp = a.bezier_track_get_key_value(i, k - 1)
		if k < n - 1:
			tn = a.track_get_key_time(i, k + 1)
			vn = a.bezier_track_get_key_value(i, k + 1)
		var slope := 0.0
		if linear:
			slope = 0.0
		elif k > 0 and k < n - 1 and (vp - v) * (vn - v) < 0.0:
			slope = (vn - vp) / maxf(tn - tp, 0.0001)
		var din := (t - tp) / 3.0
		var dout := (tn - t) / 3.0
		if linear:
			a.bezier_track_set_key_in_handle(i, k, Vector2(-din, (vp - v) / 3.0) if k > 0 else Vector2(-din, 0.0))
			a.bezier_track_set_key_out_handle(i, k, Vector2(dout, (vn - v) / 3.0) if k < n - 1 else Vector2(dout, 0.0))
		else:
			a.bezier_track_set_key_in_handle(i, k, Vector2(-din, -slope * din))
			a.bezier_track_set_key_out_handle(i, k, Vector2(dout, slope * dout))


## Sets (or replaces) a key at `t`. Turns are kept on the same side as their
## neighbours, so a cubic turn never takes the long way round.
static func set_key(a: Animation, prop: String, t: float, value: Variant) -> void:
	var i := track_of(a, prop, true, value)
	if is_bezier(a, i):
		var bk := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
		if bk != -1:
			a.bezier_track_set_key_value(i, bk, float(value))
		else:
			a.bezier_track_insert_key(i, t, float(value))
		smooth_bezier(a, i)
		fit_length(a)
		return
	if value is Quaternion:
		var q := value as Quaternion
		var prev := -1
		for k in a.track_get_key_count(i):
			if a.track_get_key_time(i, k) < t - 0.0005:
				prev = k
		if prev != -1 and (a.track_get_key_value(i, prev) as Quaternion).dot(q) < 0.0:
			value = -q
	var k := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
	if k != -1:
		a.track_set_key_value(i, k, value)
	else:
		a.track_insert_key(i, t, value)
	fit_length(a)


## Removes every key at `t` (all tracks); returns how many.
static func remove_keys_at(a: Animation, t: float) -> int:
	var n := 0
	for i in range(a.get_track_count() - 1, -1, -1):
		var k := a.track_find_key(i, t, Animation.FIND_MODE_APPROX)
		if k != -1:
			if a.track_get_type(i) != Animation.TYPE_METHOD:
				manual_handles(a).erase(handle_key(prop_of(a, i), t))
			a.track_remove_key(i, k)
			n += 1
		if a.track_get_key_count(i) == 0:
			a.remove_track(i)
		elif is_bezier(a, i):
			smooth_bezier(a, i)
	fit_length(a)
	return n


## A method-call event key (on the director).
static func add_event(a: Animation, t: float, method: String, args: Array = []) -> void:
	var i := a.find_track(NodePath("."), Animation.TYPE_METHOD)
	if i == -1:
		i = a.add_track(Animation.TYPE_METHOD)
		a.track_set_path(i, NodePath("."))
	a.track_insert_key(i, t, {"method": StringName(method), "args": args})
	fit_length(a)


## A shot is as long as its last key (at least half a second).
static func fit_length(a: Animation) -> void:
	var t := 0.5
	for i in a.get_track_count():
		var n := a.track_get_key_count(i)
		if n > 0:
			t = maxf(t, a.track_get_key_time(i, n - 1))
	a.length = t


## Every key time in a shot, per kind ("cam", "lens", "event", or the track's
## first word: "ship", "clock", "orbit"...).
static func key_times(a: Animation) -> Dictionary:
	var out := {}
	for i in a.get_track_count():
		var p := String(a.track_get_path(i)).trim_prefix(".:")
		var kind := p.get_slice("_", 0)
		if a.track_get_type(i) == Animation.TYPE_METHOD:
			kind = "event"
		elif p == "cam_pos" or p == "cam_rot":
			kind = "cam"
		elif p.begins_with("cam_"):
			kind = "lens"
		if not out.has(kind):
			out[kind] = PackedFloat32Array()
		for k in a.track_get_key_count(i):
			out[kind].append(a.track_get_key_time(i, k))
	return out


# ===================================================================== hooks
# A game overrides these (scenes/cinema/space_director.gd); the defaults work
# in any scene: frames are Node3Ds found by name, the camera is the director's
# own (starting where the scene's camera was), up is +Y.

## The scene the director is in (the topmost node under the root).
func scene_root() -> Node:
	var n: Node = self
	while n.get_parent() and n.get_parent() != get_tree().root:
		n = n.get_parent()
	return n


## The frame a new shot's "body" meta is when the shot has none.
func default_frame_name() -> String:
	return ""


## A shot's frame by name: "" = the world (the origin), else a Node3D of that
## name in the scene (null: not there, the shot can't play).
func frame_node(nm: String) -> Node3D:
	if nm == "":
		return _world
	var r := scene_root()
	return r.find_child(nm, true, false) as Node3D if r else null


## The camera the shots drive (and the editor flies).
func camera() -> Camera3D:
	if _own_cam == null or not is_instance_valid(_own_cam):
		_own_cam = Camera3D.new()
		_own_cam.name = "CinemaCamera"
		var view := get_viewport().get_camera_3d()
		scene_root().add_child(_own_cam)
		if view:
			_copy_view(view)
	return _own_cam


func _copy_view(view: Camera3D) -> void:
	_own_cam.global_transform = view.global_transform
	_own_cam.fov = view.fov
	_own_cam.near = view.near
	_own_cam.far = view.far
	_own_cam.cull_mask = view.cull_mask
	_own_cam.environment = view.environment
	_own_cam.attributes = view.attributes


## Up in a frame at a point of it (local): orbits keep it up.
func local_up(_p_local: Vector3) -> Vector3:
	return Vector3.UP


## Up in the world at a world point of frame `b`.
func world_up(b: Node3D, world: Vector3) -> Vector3:
	return (b.global_basis * local_up(b.to_local(world))).normalized()


## Why a sequence can't play now ("" = it can).
func play_blocked() -> String:
	return ""


## Playing starts / ends: save and put back what the game needs (`saved` is
## the director's own record, the game adds its keys).
func stage_begin(_saved_state: Dictionary) -> void:
	pass


func stage_end(saved_state: Dictionary) -> void:
	var vc := saved_state.get("view_cam") as Camera3D
	if vc and is_instance_valid(vc) and vc != _own_cam:
		vc.make_current()


## A shot starts on frame `b`.
func use_frame(b: Node3D) -> void:
	_body = b


## The editor's scrub shows a shot on frame `b`.
func edit_frame(_b: Node3D) -> void:
	pass


## Once per shot, after its first pose (a floating origin moves the world here).
func rebase() -> void:
	pass


## A cut to frame `b` with the camera at `cam_pos` (not recording): load what
## the new view needs now.
func prepare_cut(_b: Node3D, _cam_pos: Vector3) -> void:
	pass


## Recording: called every frame after the pose; may take as long as it needs.
func settle_view() -> void:
	pass


## Before the camera is posed: the game's world tracks (a clock...).
func apply_world(_a: Animation, _b: Node3D) -> void:
	pass


## After the camera, before look-at: actors (a ship...). `skip`: take sources
## being recorded.
func apply_actors(_a: Animation, _b: Node3D, _skip: Array) -> void:
	pass


## The game's own values a shot doesn't animate start from these each shot.
func reset_defaults() -> void:
	pass


## A look-at target of the game (ids other than LOOK_NONE / LOOK_POINT) in the
## world, INF if not there.
func target_world(_id: int, _b: Node3D) -> Vector3:
	return Vector3.INF


## The same target from a shot's tracks alone (body frame; the editor's path).
func target_from_tracks(_a: Animation, _t: float, _id: int) -> Vector3:
	return Vector3.INF


## Extra camera rumble 0..1 (added to the handheld shake's fast part).
func rumble(_a: Animation, _cam: Camera3D) -> float:
	return 0.0


## The editor's scrub moves actors: save them the first time, put them back.
func pose_save(_pose: Dictionary, _first: bool) -> void:
	pass


func pose_restore(_pose: Dictionary) -> void:
	pass


## UI layers kept while previewing with the editor open.
func keeps_layer(l: CanvasLayer) -> bool:
	return l is CinemaEditor


# ---------------------------------------------------------- editor hooks

## Game input that should stop the editor's keys (another tool is open).
func input_blocked() -> bool:
	return bool(Engine.get_meta(&"dev_tools_open", false))


## The editor opens as a small take bar only (e.g. from a vehicle's seat).
func edit_compact() -> bool:
	return false


## The editor opens / closes (full panel).
func edit_begin() -> void:
	var view := get_viewport().get_camera_3d()
	_saved_view = view
	var cam := camera()
	if view and view != cam:
		_copy_view(view)
	cam.make_current()


func edit_end() -> void:
	if _saved_view and is_instance_valid(_saved_view) and _saved_view != _own_cam:
		_saved_view.make_current()
	_saved_view = null


var _saved_view: Camera3D


## The "body" meta for a frame node ("" = the world).
func frame_name_of(b: Node3D) -> String:
	return "" if b == null or b == _world else String(b.name)


## The editor opens / closes compact (the take bar only).
func compact_begin() -> void:
	pass


func compact_end() -> void:
	pass


## The frame a new shot goes on.
func new_shot_frame() -> Node3D:
	return _world


## The world point in the middle of the view (focus, look-at point), INF if none.
func focus_hit() -> Vector3:
	var cam := camera()
	var from := cam.global_position
	var to := from - cam.global_basis.z * 6000.0
	var w := cam.get_world_3d()
	if w == null:
		return Vector3.INF
	var hit := w.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	return hit["position"] if hit else Vector3.INF


## Where helper nodes (the editor's path line) go.
func world_parent() -> Node:
	return scene_root()


## The editor's flight while the right mouse button is held (a game that flies
## its own camera returns false from flies_camera()).
func flies_camera() -> bool:
	return true


const FLY_SPEED := 8.0


func fly_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion:
		var m := (ev as InputEventMouseMotion).relative * 0.0025
		var cam := camera()
		cam.rotate(Vector3.UP, -m.x)
		cam.rotate_object_local(Vector3.RIGHT, -m.y)
		cam.orthonormalize()


func fly(delta: float) -> void:
	var cam := camera()
	var v := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): v.z -= 1.0
	if Input.is_key_pressed(KEY_S): v.z += 1.0
	if Input.is_key_pressed(KEY_A): v.x -= 1.0
	if Input.is_key_pressed(KEY_D): v.x += 1.0
	var up := 0.0
	if Input.is_key_pressed(KEY_SPACE): up += 1.0
	if Input.is_key_pressed(KEY_CTRL): up -= 1.0
	var sp := FLY_SPEED * (5.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	cam.global_position += (cam.global_basis * v + Vector3.UP * up) * sp * delta


## Extra timeline rows: {id, name, props, color}; put before the Fade row.
func extra_rows() -> Array:
	return []


## The Events track's + menu: [label, method, args].
func events() -> Array:
	return [["Stop music", "play_music", [""]]]


## A float track's first key when the track has none.
func key_defaults() -> Dictionary:
	return {"fade": 0.0, "look_weight": 1.0, "cam_shake": 0.4}


## The + of an extra row (or its key): key it at the editor's playhead; false
## = not a row of the game's.
func key_row(_ed: CinemaEditor, _a: Animation, _id: String) -> bool:
	return false


## Extra keys / toolbar buttons: {key (KEY_*), label, tip, call: Callable(editor), button: bool}.
func extra_keys() -> Array:
	return []


## A float property's [min, max, step] in the details, and the curve editor's
## smallest span.
func prop_info(prop: String) -> Dictionary:
	match prop:
		"cam_fov": return {"range": [10.0, 120.0, 0.5]}
		"cam_focus": return {"range": [0.0, 5000.0, 0.5]}
	return {}


## The Look-at track's + menu: [label, id] ("point" = the middle of the view).
func look_items() -> Array:
	return [["Point in the middle of the view", LOOK_POINT], ["Off (the keyed turn)", LOOK_NONE]]


func target_name(id: int) -> String:
	match id:
		LOOK_NONE: return "nothing (keyed turn)"
		LOOK_POINT: return "a point"
	return "target %d" % id


## Take sources: {id, label, props, skip (rows not applied while recording),
## compact (offered in the take bar)}. "camera" is the add-on's own.
func take_sources() -> Array:
	return [{"id": "camera", "label": "Camera take: fly the free camera", "props": ["cam_pos", "cam_rot", "cam_fov"],
		"skip": [], "compact": false}]


## Why a take from `src` can't start now ("" = it can).
func take_blocked(src: String, compact: bool) -> String:
	if src == "camera" and compact:
		return "Camera takes are flown with the full editor"
	return ""


## The camera a take records (the view's).
func take_camera(src: String) -> Camera3D:
	return camera() if src == "camera" else get_viewport().get_camera_3d()


## Samples a game's props for a take (`inv`: world to the shot's frame).
func sample_take(_src: String, _inv: Transform3D, _samples: Dictionary, _t: float) -> void:
	pass


## Props the editor's 3D path draws as extra lines: {prop: Color}.
func path_props() -> Dictionary:
	return {}
