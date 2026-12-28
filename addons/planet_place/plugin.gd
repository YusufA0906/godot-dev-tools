@tool
extends EditorPlugin
## Planet Place: a dock (right side) and clicks in the 3D view. Drop puts the
## picked scene on the ground, upright to the local up; Scatter places the
## previewed dots; Settle and Re-align act on the selection. Placed nodes go
## under the body that was hit (so they move with it), else the scene root.
## Every action can be undone. The ground comes from PlanetPlace.hooks().

var SETTINGS := {
	"planet_place/hooks_script": "",
}

var dock: Control
var _preview: Array = [] # scatter hits under the mouse
var _hover := {}
var _last_move := 0


func _enable_plugin() -> void:
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _enter_tree() -> void:
	dock = preload("res://addons/planet_place/place_dock.gd").new()
	dock.selected_file = func() -> String: return EditorInterface.get_current_path()
	dock.settle_pressed.connect(_settle_selection)
	dock.realign_pressed.connect(_realign_selection)
	dock.changed.connect(func():
		_preview.clear()
		update_overlays())
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)
	set_input_event_forwarding_always_enabled()
	set_force_draw_over_forwarding_enabled()


func _exit_tree() -> void:
	if dock:
		remove_control_from_docks(dock)
		dock.queue_free()
		dock = null


func _root() -> Node:
	return EditorInterface.get_edited_scene_root()


func _forward_3d_gui_input(cam: Camera3D, ev: InputEvent) -> int:
	if dock == null or dock.tool == dock.Tool.OFF or _root() == null:
		return AFTER_GUI_INPUT_PASS
	var mm := ev as InputEventMouseMotion
	if mm:
		if Time.get_ticks_msec() - _last_move > 80:
			_last_move = Time.get_ticks_msec()
			_hover = PlanetPlace.hooks().surface_at(cam.project_ray_origin(mm.position), cam.project_ray_normal(mm.position), _root())
			_preview = _scatter(_hover) if dock.tool == dock.Tool.SCATTER and not _hover.is_empty() else []
			update_overlays()
		return AFTER_GUI_INPUT_PASS
	var mb := ev as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not mb.alt_pressed:
		var hit := PlanetPlace.hooks().surface_at(cam.project_ray_origin(mb.position), cam.project_ray_normal(mb.position), _root())
		if hit.is_empty():
			dock.status.text = "Nothing under the mouse."
			return AFTER_GUI_INPUT_STOP
		var scene := _scene()
		if scene == null:
			dock.status.text = "Pick a scene to place first (.tscn, .glb …)."
			return AFTER_GUI_INPUT_STOP
		var hits: Array = [hit] if dock.tool == dock.Tool.DROP else _scatter(hit)
		if dock.tool == dock.Tool.DROP:
			hit["yaw"] = randf() * TAU if dock.random_yaw.button_pressed else 0.0
			hit["scale"] = 1.0
		_place(scene, hits)
		return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS


func _scatter(center: Dictionary) -> Array:
	return PlanetPlace.scatter(center, _root(), int(dock.count.value), dock.radius.value, dock.spacing.value, dock.max_slope.value,
		int(dock.seed_box.value), dock.scale_min.value, dock.scale_max.value, dock.random_yaw.button_pressed)


func _forward_3d_draw_over_viewport(overlay: Control) -> void:
	if dock == null or dock.tool == dock.Tool.OFF:
		return
	var cam := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	if cam == null:
		return
	if not _hover.is_empty() and not cam.is_position_behind(_hover["point"]):
		var p := cam.unproject_position(_hover["point"])
		var q := cam.unproject_position(_hover["point"] + _hover["up"] * 2.0)
		overlay.draw_circle(p, 5.0, Color(1, 0.8, 0.3))
		overlay.draw_line(p, q, Color(1, 0.8, 0.3), 2.0)
		if _hover.get("note", "") != "":
			overlay.draw_string(ThemeDB.fallback_font, p + Vector2(10, -10), _hover["note"], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.8, 0.3))
	for h in _preview:
		if not cam.is_position_behind(h["point"]):
			overlay.draw_circle(cam.unproject_position(h["point"]), 3.5, Color(0.4, 0.9, 1.0))


func _scene() -> PackedScene:
	var p: String = dock.scene_path.text.strip_edges()
	if p == "" or not ResourceLoader.exists(p):
		return null
	return load(p) as PackedScene


## Adds one instance per hit, under the body hit (else the scene root), as
## one undoable action.
func _place(scene: PackedScene, hits: Array) -> void:
	var root := _root()
	var ur := get_undo_redo()
	ur.create_action("Place %d × %s" % [hits.size(), scene.resource_path.get_file()])
	for h in hits:
		var body: Node3D = h.get("body")
		var parent: Node = body if body and (body == root or root.is_ancestor_of(body)) else root
		var n := scene.instantiate()
		var world := PlanetPlace.place_xform(h, h.get("yaw", 0.0), h.get("scale", 1.0))
		if n is Node3D:
			n.transform = (parent.global_transform.affine_inverse() * world) if parent is Node3D else world
		ur.add_do_method(parent, "add_child", n, true)
		ur.add_do_method(n, "set_owner", root)
		ur.add_do_reference(n)
		ur.add_undo_method(parent, "remove_child", n)
	ur.commit_action()
	dock.status.text = "Placed %d × %s%s" % [hits.size(), scene.resource_path.get_file(), (" (" + hits[0]["note"] + ")") if hits[0].get("note", "") != "" else ""]


func _selected() -> Array:
	return EditorInterface.get_selection().get_selected_nodes().filter(func(n): return n is Node3D)


func _settle_selection() -> void:
	var ur := get_undo_redo()
	var lines := PackedStringArray()
	ur.create_action("Settle on the ground")
	for n in _selected():
		var s := PlanetPlace.settle(n.global_transform, PlanetPlace.local_aabb(n), _root())
		if s.is_empty():
			lines.append("%s: no ground under it" % n.name)
			continue
		ur.add_do_property(n, "global_transform", s["xform"])
		ur.add_undo_property(n, "global_transform", n.global_transform)
		lines.append("%s: moved %.2f m down; ground differs by %.2f m under it (foundation)" % [n.name, s["sink"], s["gap"]])
	ur.commit_action()
	dock.status.text = "\n".join(lines) if not lines.is_empty() else "Select the base (a 3D node) first."


func _realign_selection() -> void:
	var ur := get_undo_redo()
	var done := 0
	ur.create_action("Re-align upright")
	for n in _selected():
		var g := PlanetPlace.hooks().ground_at(n.global_position, _root())
		if g.is_empty():
			continue
		ur.add_do_property(n, "global_transform", PlanetPlace.realign(n.global_transform, g["up"]))
		ur.add_undo_property(n, "global_transform", n.global_transform)
		done += 1
	ur.commit_action()
	dock.status.text = "Re-aligned %d node%s." % [done, "" if done == 1 else "s"]
