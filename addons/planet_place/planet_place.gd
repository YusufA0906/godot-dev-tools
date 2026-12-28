@tool
class_name PlanetPlace
extends RefCounted
## The maths of the Planet Place add-on, with no editor API (the plugin does
## the clicks and undo; tools/check_planet_place.gd tests this headless):
## upright transforms on a round world, scatter points, settling a base on
## uneven ground, turning a node upright again.

static var _hooks: SurfaceHooks


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("planet_place/" + key, default)


## The game's SurfaceHooks (planet_place/hooks_script), else the base.
static func hooks() -> SurfaceHooks:
	if _hooks == null:
		var path := str(setting("hooks_script", ""))
		var s: Script = load(path) if path != "" and ResourceLoader.exists(path) else null
		_hooks = s.new() if s else SurfaceHooks.new()
	return _hooks


## A basis with its Y along up, turned yaw radians about it; keeps `forward`
## (projected onto the ground plane) as the starting -Z when given.
static func upright(up: Vector3, yaw := 0.0, forward := Vector3.ZERO) -> Basis:
	up = up.normalized()
	var f := forward - up * forward.dot(up) if forward != Vector3.ZERO else Vector3.ZERO
	if f.length() < 1e-4:
		f = Vector3.FORWARD - up * Vector3.FORWARD.dot(up)
		if f.length() < 1e-4:
			f = Vector3.RIGHT - up * Vector3.RIGHT.dot(up)
	f = f.normalized()
	var x := f.cross(up).normalized() # right = forward × up
	var b := Basis(x, up, -f)
	return Basis(up, yaw) * b


## A world transform standing on a surface hit (surface_at / ground_at).
static func place_xform(hit: Dictionary, yaw := 0.0, scale := 1.0) -> Transform3D:
	return Transform3D(upright(hit["up"], yaw).scaled(Vector3.ONE * scale), hit["point"])


## The same transform turned so its Y is along up, keeping where it faces and
## its scale (the smallest turn).
static func realign(xf: Transform3D, up: Vector3) -> Transform3D:
	var s := xf.basis.get_scale()
	var b := xf.basis.orthonormalized()
	var q := Quaternion(b.y.normalized(), up.normalized())
	return Transform3D(Basis(q * b.get_rotation_quaternion()).scaled(s), xf.origin)


## Scatter points around a surface hit: up to `count` ground hits within
## `radius` m, at least `spacing` m apart, on ground no steeper than
## `max_slope` degrees. Same seed, same points. Each hit also gets "yaw" and
## "scale" (between scale_min and scale_max) and "slope".
static func scatter(center: Dictionary, root: Node, count: int, radius: float, spacing: float, max_slope := 30.0,
		seed := 1, scale_min := 1.0, scale_max := 1.0, random_yaw := true) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var up: Vector3 = center["up"]
	var b := upright(up)
	var out: Array = []
	var tries := count * 30
	while out.size() < count and tries > 0:
		tries -= 1
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		var p: Vector3 = center["point"] + (b.x * cos(a) + b.z * sin(a)) * r
		var hit := hooks().ground_at(p, root)
		if hit.is_empty():
			continue
		if out.any(func(o): return o["point"].distance_to(hit["point"]) < spacing):
			continue
		var slope := slope_at(hit, root)
		if slope > max_slope:
			continue
		hit["slope"] = slope
		hit["yaw"] = rng.randf() * TAU if random_yaw else 0.0
		hit["scale"] = rng.randf_range(scale_min, scale_max)
		out.append(hit)
	return out


## The ground's slope in degrees at a hit (from three ground points 0.5 m
## apart against the hit's up).
static func slope_at(hit: Dictionary, root: Node, d := 0.5) -> float:
	var up: Vector3 = hit["up"]
	var b := upright(up)
	var p0: Dictionary = hooks().ground_at(hit["point"] + b.x * d, root)
	var p1: Dictionary = hooks().ground_at(hit["point"] + b.z * d, root)
	if p0.is_empty() or p1.is_empty():
		return 0.0
	var n: Vector3 = (p0["point"] - hit["point"]).cross(p1["point"] - hit["point"]).normalized()
	if n.dot(up) < 0.0:
		n = -n
	return rad_to_deg(n.angle_to(up))


## Settling a base: the ground under its footprint (the AABB's bottom, in its
## own space, under xf) at the 4 corners, the 4 edge middles and the centre.
## Returns {xform (sunk so its bottom touches the lowest ground), sink (m it
## moved down; negative = up), gap (m between the lowest and highest ground
## under it: how tall a foundation must be), samples (the ground heights
## above the bottom, m)}.
static func settle(xf: Transform3D, aabb: AABB, root: Node) -> Dictionary:
	var up := xf.basis.y.normalized()
	var bottom := aabb.position.y
	var heights: Array = []
	for u in [0.0, 0.5, 1.0]:
		for v in [0.0, 0.5, 1.0]:
			var local := Vector3(aabb.position.x + aabb.size.x * u, bottom, aabb.position.z + aabb.size.z * v)
			var world := xf * local
			var hit := hooks().ground_at(world, root)
			if hit.is_empty():
				continue
			heights.append(snappedf((hit["point"] - world).dot(up), 0.001))
	if heights.is_empty():
		return {}
	var lo: float = heights.min()
	var hi: float = heights.max()
	var out := xf
	out.origin += up * lo
	return {"xform": out, "sink": -lo, "gap": hi - lo, "samples": heights}


## The node's footprint box in its own space: its meshes' AABBs merged
## (a 1 m box if it has none).
static func local_aabb(n: Node3D) -> AABB:
	var inv := n.global_transform.affine_inverse()
	var box := AABB()
	var any := false
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is VisualInstance3D and not (c is Light3D) and not (c is Camera3D):
			var b: AABB = (inv * (c as Node3D).global_transform) * (c as VisualInstance3D).get_aabb()
			box = b if not any else box.merge(b)
			any = true
		stack.append_array(c.get_children())
	return box if any else AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
