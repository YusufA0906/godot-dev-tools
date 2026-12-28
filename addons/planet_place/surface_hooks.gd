@tool
class_name SurfaceHooks
extends RefCounted
## Where the ground is, for the Planet Place add-on (and anything else that
## needs "down" on a round world). This base: a physics ray against collision,
## up = +Y, no body; with nothing to hit, the y = 0 plane. A game with round
## bodies extends it and names its script in the project setting
## planet_place/hooks_script. See addons/planet_place/README.md.


## The first ground along a ray from `from` (world space) in `dir`, within
## `max_len`: {point, up, body (Node3D or null), note}; {} if none.
## `root` is the scene to look in (the edited scene in the editor).
func surface_at(from: Vector3, dir: Vector3, root: Node, max_len := 100000.0) -> Dictionary:
	var hit := _ray(root, from, from + dir.normalized() * max_len)
	if not hit.is_empty():
		return {"point": hit["position"], "up": Vector3.UP, "body": null, "note": ""}
	if absf(dir.y) > 1e-6:
		var t := -from.y / dir.normalized().y
		if t > 0.0 and t < max_len:
			return {"point": from + dir.normalized() * t, "up": Vector3.UP, "body": null, "note": "no collision hit: the y = 0 plane"}
	return {}


## The ground under (or over) a world point, along its up: {point, up, body,
## note}. Used to settle footprints and scatter.
func ground_at(point: Vector3, root: Node) -> Dictionary:
	return surface_at(point + Vector3.UP * 200.0, Vector3.DOWN, root, 400.0)


func _ray(root: Node, a: Vector3, b: Vector3) -> Dictionary:
	var n3 := _node3d(root)
	if n3 == null or n3.get_world_3d() == null:
		return {}
	var q := PhysicsRayQueryParameters3D.create(a, b)
	return n3.get_world_3d().direct_space_state.intersect_ray(q)


static func _node3d(n: Node) -> Node3D:
	if n is Node3D:
		return n
	for c in n.get_children() if n else []:
		var r := _node3d(c)
		if r:
			return r
	return null
