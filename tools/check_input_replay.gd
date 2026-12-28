extends SceneTree
## The Input Replay add-on in a plain project:
##   godot --headless --fixed-fps 60 --path . --script res://tools/check_input_replay.gd
## A box moves with the arrow keys (read through Input). 120 ticks of scripted
## key presses are recorded; the box is put back; the replay ends with the box
## within 1 cm of where the recording left it.

var box: Node3D
var fails := 0


class Mover extends Node3D:
	func _physics_process(d: float) -> void:
		var v := Vector3(float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT)), 0,
			float(Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_UP)))
		position += v * 3.0 * d


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	Engine.physics_ticks_per_second = 60
	box = Mover.new()
	root.add_child(box)
	current_scene = box # the Dev State restores into the current scene
	var cam := Camera3D.new()
	box.add_child(cam) # the base hooks' checkpoint: the camera
	cam.current = true
	_run.call_deferred()


func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func _ticks(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var ir := root.get_node("InputReplay")
	await _ticks(2)
	ir.record("demo")
	_key(KEY_RIGHT, true)
	await _ticks(40)
	_key(KEY_UP, true)
	await _ticks(30)
	_key(KEY_RIGHT, false)
	await _ticks(30)
	_key(KEY_UP, false)
	await _ticks(20)
	var path: String = ir.stop()
	var end := box.position
	ok(end.length() > 2.0, "recorded 120 ticks; the box went to %s" % [end])
	box.position = Vector3.ZERO
	var rep := [{}]
	ir.finished.connect(func(r): rep[0] = r, CONNECT_ONE_SHOT)
	await ir.play(path)
	while rep[0].is_empty():
		await physics_frame
	ok(box.position.distance_to(end) < 0.01, "replayed: %.4f m from the recording's end" % box.position.distance_to(end))
	DirAccess.remove_absolute(path)
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
