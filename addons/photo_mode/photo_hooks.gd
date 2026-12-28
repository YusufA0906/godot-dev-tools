class_name PhotoHooks
extends RefCounted
## How photo mode fits a game. This base works for any scene; a game extends
## it and names its script in the project setting photo_mode/hooks_script to
## change a part (see addons/photo_mode/README.md, "Hooks").

## The PhotoMode autoload.
var pm: Node

var _hidden: Array = []          # [CanvasItem / CanvasLayer / GeometryInstance3D, ...] hidden by begin_view
var _was_paused := false
var _sun: DirectionalLight3D
var _sun_basis := Basis()


## Whether photo mode may open now (e.g. not in a menu or loading screen).
func can_open() -> bool:
	return pm.get_viewport().get_camera_3d() != null


## The node the photo camera hangs under (it moves with it), e.g. the planet
## you are on. The distance limit is measured in its space.
func frame_node(_cam: Camera3D) -> Node:
	return pm.get_tree().current_scene


## "Up" for the free camera (its horizon), in world space.
func up_dir(_cam: Camera3D) -> Vector3:
	return Vector3.UP


## Stops the world. Default: pauses the scene tree (photo mode itself keeps
## running), unless it was paused already.
func world_begin() -> void:
	_was_paused = pm.get_tree().paused
	pm.get_tree().paused = true


func world_end() -> void:
	pm.get_tree().paused = _was_paused


## Hides what belongs to the view and not to the world: every canvas (HUDs,
## overlays) apart from photo mode's own, and the meshes carried by the game's
## camera (first-person arms, a helmet). Canvases inside SubViewports are left
## alone (they may draw a screen in the world).
func begin_view(cam: Camera3D) -> void:
	_hidden.clear()
	_hide_canvases(pm.get_tree().root)
	if cam:
		_hide_carried(cam)


func end_view() -> void:
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()


## A canvas to keep showing (a screen effect that is part of the look).
func keeps_canvas(_node: Node) -> bool:
	return false


## Bodies the photo camera passes through (default: the ones carrying the
## game's camera, e.g. the player's capsule).
func collision_exclude(cam: Camera3D) -> Array[RID]:
	var out: Array[RID] = []
	var n: Node = cam
	while n:
		if n is CollisionObject3D:
			out.append((n as CollisionObject3D).get_rid())
		n = n.get_parent()
	return out


# ------------------------------------------------------------- time and sun

## The time slider: {} for none, else {"name", "min", "max", "step", "unit"}.
## Default: none (the sun sliders are shown instead when there is a sun).
func time_info() -> Dictionary:
	return {}


## Sets the time (the slider's value: an offset from when photo mode opened).
func set_time(_value: float) -> void:
	pass


## The light the sun sliders turn (default: the first DirectionalLight3D in
## the scene); null: no sun sliders.
func sun_light() -> DirectionalLight3D:
	if _sun == null or not is_instance_valid(_sun):
		_sun = _find_sun(pm.get_tree().current_scene)
		if _sun:
			_sun_basis = _sun.global_basis
	return _sun


## Turns the sun: its height above the horizon (degrees) and a compass turn
## from where it was when photo mode opened (degrees).
func set_sun(height_deg: float, turn_deg: float) -> void:
	var s := sun_light()
	if s == null:
		return
	var z := Basis(Vector3.UP, deg_to_rad(turn_deg)) * _sun_basis.z.normalized()
	var h := z - Vector3.UP * z.dot(Vector3.UP)
	if h.length() < 0.001:
		h = Basis(Vector3.UP, deg_to_rad(turn_deg)) * Vector3.BACK
	h = h.normalized()
	var e := deg_to_rad(height_deg)
	var nz := h * cos(e) + Vector3.UP * sin(e)
	var nx := Vector3.UP.cross(nz).normalized()
	s.global_basis = Basis(nx, nz.cross(nx), nz)


## The sun's height (degrees above the horizon) when photo mode opened.
func sun_height() -> float:
	var s := sun_light()
	if s == null:
		return 0.0
	return rad_to_deg(asin(clampf(_sun_basis.z.normalized().dot(Vector3.UP), -1.0, 1.0)))


## Puts the time and the sun back (on close).
func restore_time() -> void:
	set_time(0.0)
	if _sun and is_instance_valid(_sun):
		_sun.global_basis = _sun_basis
	_sun = null


# ------------------------------------------------------------------ helpers

func _hide_canvases(n: Node) -> void:
	for c in n.get_children():
		if c == pm or c is SubViewport or c is Window:
			continue
		if c is CanvasLayer or (c is CanvasItem and not (c.get_parent() is CanvasItem)):
			if c.visible and not keeps_canvas(c):
				c.visible = false
				_hidden.append(c)
			continue
		_hide_canvases(c)


func _hide_carried(cam: Node) -> void:
	for c in cam.get_children():
		if c is GeometryInstance3D and c.visible:
			c.visible = false
			_hidden.append(c)
		elif not (c is SubViewport):
			_hide_carried(c)


func _find_sun(n: Node) -> DirectionalLight3D:
	if n == null:
		return null
	if n is DirectionalLight3D and (n as DirectionalLight3D).visible:
		return n
	for c in n.get_children():
		var s := _find_sun(c)
		if s:
			return s
	return null
