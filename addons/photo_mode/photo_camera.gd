class_name PhotoCamera
extends Camera3D
## Photo mode's free camera: starts at the game's view, flies within
## `max_distance` of that spot (measured in its parent's space, e.g. the
## planet) and stops at walls and ground (a small sphere cast against
## `collision_mask`). Hold the right mouse button to look; WASD move, Q / E
## down / up along `up`, Shift faster, Alt slower, the wheel (while looking)
## changes the speed. On a controller (the first one connected): left stick
## moves, right stick looks (no button to hold), LT / RT down / up, L3 held
## fast, LB / RB the speed.

const RADIUS := 0.2

var max_distance := 30.0
var collision_mask := 1
var exclude: Array[RID] = []
var speed := 3.0
## Turn from the start, degrees: yaw round `up`, pitch above the horizon, roll.
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var looking := false
## Off while photo mode's own keys need the keyboard (a text field).
var keys_on := true
## Called with the screen point on a middle click (photo mode: focus there).
var focus_pick: Callable

var _up := Vector3.UP              # in the parent's space
var _ref := Basis()                # parent space: level, facing the start's heading
var _start := Vector3.ZERO         # parent space
var _sphere := SphereShape3D.new()
var _mouse_before := Input.MOUSE_MODE_VISIBLE


## Copies the game's camera (view, lens, layers, look) and takes its place.
func setup(src: Camera3D, up_world: Vector3) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Moved in _process, also while the tree is paused: no physics interpolation.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_sphere.radius = RADIUS
	fov = src.fov
	near = src.near
	far = src.far
	cull_mask = src.cull_mask
	environment = src.environment
	compositor = src.compositor
	doppler_tracking = Camera3D.DOPPLER_TRACKING_DISABLED
	keep_aspect = Camera3D.KEEP_HEIGHT
	var attrs := src.attributes
	if attrs is CameraAttributesPractical:
		attributes = attrs.duplicate()
	else:
		attributes = CameraAttributesPractical.new()
	global_transform = src.global_transform
	var to_parent := _parent_basis().inverse()
	_up = (to_parent * up_world).normalized()
	_start = position
	var f := (to_parent * -src.global_basis.z).normalized()
	var h := f - _up * f.dot(_up)
	if h.length() < 0.01:
		h = (to_parent * src.global_basis.y) - _up * (to_parent * src.global_basis.y).dot(_up)
		h *= signf(-f.dot(_up))
	_ref = Basis.looking_at(h.normalized(), _up)
	yaw = 0.0
	pitch = rad_to_deg(asin(clampf(f.dot(_up), -1.0, 1.0)))
	roll = 0.0
	_apply_turn()
	make_current()


## Metres from where the camera started.
func distance_from_start() -> float:
	return (position - _start).length()


## Back to the start view (the lens stays).
func reset_view(src: Camera3D) -> void:
	position = _start
	setup_turn_from(src)


func setup_turn_from(src: Camera3D) -> void:
	var f := (_parent_basis().inverse() * -src.global_basis.z).normalized()
	yaw = 0.0
	pitch = rad_to_deg(asin(clampf(f.dot(_up), -1.0, 1.0)))
	roll = 0.0
	_apply_turn()


func _apply_turn() -> void:
	pitch = clampf(pitch, -89.0, 89.0)
	basis = _ref * Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch)) \
		* Basis(Vector3.FORWARD, deg_to_rad(roll))


func set_roll(deg: float) -> void:
	roll = deg
	_apply_turn()


func _parent_basis() -> Basis:
	var p := get_parent() as Node3D
	return p.global_basis.orthonormalized() if p else Basis()


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventJoypadButton and ev.pressed and ev.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		speed = clampf(speed * (1.25 if ev.button_index == JOY_BUTTON_RIGHT_SHOULDER else 0.8), 0.25, 20.0)
		get_viewport().set_input_as_handled()
	elif ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_set_looking(mb.pressed)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed and focus_pick.is_valid():
			focus_pick.call(mb.position)
			get_viewport().set_input_as_handled()
		elif looking and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			speed = clampf(speed * (1.25 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8), 0.25, 20.0)
			get_viewport().set_input_as_handled()
	elif ev is InputEventMouseMotion and looking:
		var mm := ev as InputEventMouseMotion
		var k := 0.12 * clampf(fov / 70.0, 0.1, 1.0)   # slower when zoomed in
		yaw -= mm.relative.x * k
		pitch -= mm.relative.y * k
		_apply_turn()
		get_viewport().set_input_as_handled()


func _set_looking(on: bool) -> void:
	if on == looking:
		return
	looking = on
	if on:
		_mouse_before = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = _mouse_before


func _exit_tree() -> void:
	_set_looking(false)


func _process(delta: float) -> void:
	if not keys_on:
		return
	var v := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W): v.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S): v.z += 1.0
	if Input.is_physical_key_pressed(KEY_A): v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D): v.x += 1.0
	var lift := 0.0
	if Input.is_physical_key_pressed(KEY_E): lift += 1.0
	if Input.is_physical_key_pressed(KEY_Q): lift -= 1.0
	var s := speed
	var pad := pad_device()
	if pad >= 0:
		var ls := pad_stick(pad, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
		v += Vector3(ls.x, 0.0, ls.y)
		lift += Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
		if absf(lift) < 0.1:
			lift = 0.0
		var rs := pad_stick(pad, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		if rs != Vector2.ZERO:
			var k := PAD_LOOK * clampf(fov / 70.0, 0.1, 1.0) * minf(delta, 0.1) # (slower zoomed in)
			yaw -= rs.x * k
			pitch -= rs.y * k
			_apply_turn()
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_STICK): s *= 4.0
	if v == Vector3.ZERO and lift == 0.0:
		return
	if Input.is_physical_key_pressed(KEY_SHIFT): s *= 4.0
	if Input.is_physical_key_pressed(KEY_ALT): s *= 0.25
	var m := (basis * v.limit_length(1.0) + _up * clampf(lift, -1.0, 1.0)) * s * minf(delta, 0.1)
	move_by(m)


## Degrees a second at full right-stick tilt (unzoomed).
const PAD_LOOK := 110.0
## The stick deadzone (rescaled past it, squared for fine aim).
const PAD_DEADZONE := 0.15


## The first connected controller, or -1.
static func pad_device() -> int:
	var pads := Input.get_connected_joypads()
	return pads[0] if not pads.is_empty() else -1


static func pad_stick(pad: int, ax: JoyAxis, ay: JoyAxis) -> Vector2:
	var raw := Vector2(Input.get_joy_axis(pad, ax), Input.get_joy_axis(pad, ay))
	var l := raw.length()
	if l < PAD_DEADZONE:
		return Vector2.ZERO
	var t := minf((l - PAD_DEADZONE) / (1.0 - PAD_DEADZONE), 1.0)
	return raw / l * t * t


## Moves by `motion` (parent space), stopping at walls and at max_distance.
## Returns the move made.
func move_by(motion: Vector3) -> Vector3:
	var from := position
	var p := position
	var pb := _parent_basis()
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space and collision_mask != 0:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = _sphere
		q.collision_mask = collision_mask
		q.exclude = exclude
		var to_world := (get_parent() as Node3D).global_transform if get_parent() is Node3D else Transform3D()
		# Up to three goes: move until something is hit, then slide the rest
		# of the move along what was hit.
		var left := pb * motion
		var at := to_world * p
		for i in 3:
			if left.length() < 0.0001:
				break
			q.transform = Transform3D(Basis(), at)
			q.motion = left
			var r := space.cast_motion(q)
			at += left * r[0]
			if r[0] >= 1.0:
				break
			q.transform = Transform3D(Basis(), at + left * (r[1] - r[0]))
			q.motion = Vector3.ZERO
			var info := space.get_rest_info(q)
			left *= 1.0 - r[0]
			if info.is_empty():
				break
			var nrm: Vector3 = info.normal
			left -= nrm * left.dot(nrm)
		p = to_world.affine_inverse() * at
	else:
		p += motion
	var off := p - _start
	if off.length() > max_distance:
		p = _start + off.limit_length(max_distance)
	position = p
	return p - from
