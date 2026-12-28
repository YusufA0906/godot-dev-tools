extends SceneTree
## Writes cinematics/demo_orbit.tres: three shots round the box, made with the
## Cinema add-on's key functions (no editor needed):
##   godot --headless --path . --script res://tools/build_demo_sequence.gd

const OUT := "res://cinematics/demo_orbit.tres"


func _initialize() -> void:
	var lib := AnimationLibrary.new()
	var D := CinemaDirector
	# 1: fade in, orbiting the box from low to high
	var a1 := Animation.new()
	D.set_key(a1, "look_target", 0.0, D.LOOK_POINT)
	D.set_key(a1, "look_point", 0.0, Vector3(0, 1, 0))
	D.set_key(a1, "cam_mode", 0.0, D.CAM_ORBIT)
	D.set_key(a1, "orbit_yaw", 0.0, -40.0)
	D.set_key(a1, "orbit_yaw", 4.0, 50.0)
	D.set_key(a1, "orbit_pitch", 0.0, 8.0)
	D.set_key(a1, "orbit_pitch", 4.0, 35.0)
	D.set_key(a1, "orbit_dist", 0.0, 7.0)
	D.set_key(a1, "orbit_dist", 4.0, 5.0)
	D.set_key(a1, "cam_fov", 0.0, 55.0)
	D.set_key(a1, "fade", 0.0, 1.0)
	D.set_key(a1, "fade", 1.0, 0.0)
	lib.add_animation("010_orbit", a1)
	# 2: crossfade into a handheld push-in on the box's frame
	var a2 := Animation.new()
	a2.set_meta("body", "Box")
	D.set_key(a2, "cam_pos", 0.0, Vector3(3.5, 0.6, 3.5))
	D.set_key(a2, "cam_rot", 0.0, Basis.looking_at(Vector3(-3.5, -0.6, -3.5)).get_rotation_quaternion())
	D.set_key(a2, "cam_pos", 3.0, Vector3(1.8, 0.4, 1.8))
	D.set_key(a2, "cam_rot", 3.0, Basis.looking_at(Vector3(-1.8, -0.4, -1.8)).get_rotation_quaternion())
	D.set_key(a2, "cam_fov", 0.0, 50.0)
	D.set_key(a2, "cam_shake", 0.0, 0.5)
	D.set_key(a2, "cam_focus", 0.0, 4.9)
	D.set_key(a2, "cam_focus", 3.0, 2.5)
	a2.set_meta("blend_in", {"kind": "crossfade", "time": 0.8})
	lib.add_animation("020_push_in", a2)
	# 3: dip to black, then a dolly zoom out from the box
	var a3 := Animation.new()
	D.set_key(a3, "look_target", 0.0, D.LOOK_POINT)
	D.set_key(a3, "look_point", 0.0, Vector3(0, 1, 0))
	D.set_key(a3, "cam_pos", 0.0, Vector3(0, 1.4, 4.0))
	D.set_key(a3, "cam_rot", 0.0, Quaternion.IDENTITY)
	D.set_key(a3, "cam_pos", 4.0, Vector3(0, 1.4, 12.0))
	D.set_key(a3, "cam_rot", 4.0, Quaternion.IDENTITY)
	D.set_key(a3, "dolly_width", 0.0, D.view_width(60.0, 4.0, 16.0 / 9.0))
	D.set_key(a3, "fade", 0.0, 0.0)
	D.set_key(a3, "fade", 3.0, 0.0)
	D.set_key(a3, "fade", 4.0, 1.0)
	a3.set_meta("blend_in", {"kind": "black", "time": 0.6})
	lib.add_animation("030_dolly", a3)
	DirAccess.make_dir_recursive_absolute(OUT.get_base_dir())
	var err := ResourceSaver.save(lib, OUT)
	print("RESULT %s %s" % ["OK" if err == OK else "FAIL", OUT])
	quit(0 if err == OK else 1)
