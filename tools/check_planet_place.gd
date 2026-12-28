extends SceneTree
## The Planet Place add-on in a plain project (the base SurfaceHooks: a
## physics ray, up = +Y):
##   godot --headless --path . --script res://tools/check_planet_place.gd
## A click ray hits a 10° slope; a 4 m base settled on it reports the
## 4 × tan 10° gap; scatter keeps its spacing; re-align stands a tilted node
## upright.

var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var w := Node3D.new()
	root.add_child(w)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	(cs.shape as BoxShape3D).size = Vector3(60, 1, 60)
	body.add_child(cs)
	body.transform = Transform3D(Basis(Vector3(0, 0, 1), deg_to_rad(10.0)), Vector3(0, -0.5, 0))
	w.add_child(body)
	await physics_frame
	await physics_frame
	var h := PlanetPlace.hooks()
	var hit := h.surface_at(Vector3(0, 20, 0), Vector3.DOWN, w)
	ok(not hit.is_empty() and absf(hit["point"].y) < 0.6 and hit["up"] == Vector3.UP, "a ray down hits the slope at %s" % [hit.get("point")])
	var s := PlanetPlace.settle(Transform3D(Basis(), Vector3(0, 3, 0)), AABB(Vector3(-2, 0, -2), Vector3(4, 1, 4)), w)
	ok(absf(s["gap"] - 4.0 * tan(deg_to_rad(10.0))) < 0.03, "settle: gap %.3f m (want %.3f)" % [s["gap"], 4.0 * tan(deg_to_rad(10.0))])
	var sc := PlanetPlace.scatter(hit, w, 10, 12.0, 2.0, 30.0, 5)
	var spaced := true
	for i in sc.size():
		for j in range(i + 1, sc.size()):
			spaced = spaced and sc[i]["point"].distance_to(sc[j]["point"]) >= 2.0
	ok(sc.size() == 10 and spaced, "scatter: 10 points 2 m apart")
	var re := PlanetPlace.realign(Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3.ZERO), Vector3.UP)
	ok(re.basis.y.is_equal_approx(Vector3.UP), "re-align: upright again")
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
