class_name DevStateHooks
extends RefCounted
## How DevState fits a game. This base works for any scene: it saves the
## current camera's transform. A game extends it and names its script in the
## project setting dev_state/hooks_script to save more (where the player is,
## the clock, the weather...). See addons/dev_state/README.md.

## The DevState autoload.
var ds: Node


## The game's part of a saved state: anything JSON can hold (use vec() /
## to_vec() for vectors).
func capture() -> Dictionary:
	var cam := ds.get_viewport().get_camera_3d()
	if cam == null:
		return {}
	return {"camera": xform(cam.global_transform)}


## Puts the game back as `game` (what capture() gave) says. May await; return
## when the player can play. False if it couldn't.
func restore(game: Dictionary) -> bool:
	var cam := ds.get_viewport().get_camera_3d()
	if cam == null or not game.has("camera"):
		return false
	cam.global_transform = to_xform(game["camera"])
	return true


## Whether the current scene is ready to be restored into (e.g. not still
## loading). DevState waits for it, up to 10 s.
func ready_to_restore() -> bool:
	return ds.get_tree().current_scene != null


## The scene a state belongs in.
func scene_for(state: Dictionary) -> String:
	return str(state.get("scene", ""))


# -------------------------------------------------------------- JSON helpers

static func vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func to_vec(a: Variant) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a is Array and a.size() >= 3 else Vector3.ZERO


static func xform(t: Transform3D) -> Array:
	return vec(t.basis.x) + vec(t.basis.y) + vec(t.basis.z) + vec(t.origin)


static func to_xform(a: Variant) -> Transform3D:
	if not (a is Array) or a.size() < 12:
		return Transform3D.IDENTITY
	return Transform3D(Basis(to_vec(a.slice(0, 3)), to_vec(a.slice(3, 6)), to_vec(a.slice(6, 9))), to_vec(a.slice(9, 12)))
