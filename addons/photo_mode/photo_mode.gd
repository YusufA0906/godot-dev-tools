extends Node
## Photo mode (addons/photo_mode/README.md), the PhotoMode autoload.
## F12 (the input action "photo_mode" when the game has one, else the
## project setting photo_mode/key), or open() from a pause menu, stops the
## world and gives:
##   - a free camera near the view (PhotoCamera: within max_distance, blocked
##     by walls), roll and a lens (focal length, depth of field);
##   - 60s film looks (film_look.gdshader, PhotoLooks presets);
##   - the time of day or the sun (PhotoHooks);
##   - frame guides (thirds, aspect crops) and photos of 1x, 2x or 4x the
##     screen, rendered in tiles, saved as PNG in photo_mode/save_dir.
## The game's own parts plug in through a PhotoHooks script (photo_mode/hooks_script).
## While open, Engine meta "photo_mode_open" is true (games can block their input).

signal opened
signal closed
signal photo_saved(path: String)

const SHADER := preload("res://addons/photo_mode/film_look.gdshader")
const PREFS := "user://photo_mode.cfg"
const ASPECTS := {"Screen": 0.0, "16:9": 16.0 / 9.0, "2.39:1": 2.39, "1.85:1": 1.85, "3:2": 1.5, "4:3": 4.0 / 3.0, "1:1": 1.0, "4:5": 0.8}
const SCALES := [1, 2, 4]
## Frames to wait per tile, so temporal effects (TAA, SSIL, fog) settle.
const SETTLE_FRAMES := 12

var is_open := false
## A controller was used last (the help line shows its buttons).
var pad_used := false
var busy := false                 # taking a photo
var hooks: PhotoHooks
var camera: PhotoCamera
var game_camera: Camera3D
var panel: PhotoPanel

## Film look values (PhotoLooks.KEYS) and the preset they came from.
var look := PhotoLooks.defaults()
var look_name := "None"
## Lens: focal length (mm, 35 mm film), depth of field on / focus distance (m) /
## in-focus depth (m) / blur (0..1).
var focal_mm := 35.0
var dof := false
var focus := 10.0
var focus_depth := 4.0
var blur := 0.2
var aspect_name := "Screen"
var thirds := false
var photo_scale := 1
var time_value := 0.0
var sun_height := 45.0
var sun_turn := 0.0
var last_photo := ""

var _fx_layer: CanvasLayer
var _fx: ColorRect
var _ui_layer: CanvasLayer
var _guides: Control
var _mouse_mode := Input.MOUSE_MODE_VISIBLE
var _ui_hidden := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_prefs()


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("photo_mode/" + key, default)


func _input(ev: InputEvent) -> void:
	if ev is InputEventJoypadButton or ev is InputEventJoypadMotion or ev is InputEventAction:
		pad_used = ev is not InputEventJoypadMotion or absf(ev.axis_value) > 0.5 or pad_used
		_pad_input(ev)
		return
	if ev is InputEventKey or ev is InputEventMouseButton:
		pad_used = false
	if not (ev is InputEventKey and ev.pressed and not ev.echo):
		return
	var k := ev as InputEventKey
	var toggle_key := ev.is_action_pressed("photo_mode") if InputMap.has_action("photo_mode") \
		else k.physical_keycode == int(setting("key", KEY_F12)) or k.keycode == int(setting("key", KEY_F12))
	toggle_key = toggle_key and not k.ctrl_pressed # Ctrl+F12: another add-on's key
	if not is_open:
		if toggle_key and open():
			get_viewport().set_input_as_handled()
		return
	if busy:
		get_viewport().set_input_as_handled()
		return
	if toggle_key or k.keycode == KEY_ESCAPE:
		close()
	elif k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER or k.keycode == KEY_P:
		take_photo()
	elif k.keycode == KEY_H:
		set_ui_hidden(not _ui_hidden)
	elif k.keycode == KEY_R and k.ctrl_pressed:
		reset_camera()
	else:
		return
	get_viewport().set_input_as_handled()


## A controller (Godot's pads; a game's own actions where it has them): the
## game's "photo_mode" action opens it (not closes: the D-pad moves round the
## panel). Open: X / Square takes the photo, Y / Triangle hides the panel,
## B / Circle closes (or the game's "menu_back"), View / Share puts the camera
## back, R3 focuses on the middle. The sticks and triggers fly the camera
## (PhotoCamera).
func _pad_input(ev: InputEvent) -> void:
	if not ev.is_pressed() or ev.is_echo() or ev is InputEventJoypadMotion:
		return
	if not is_open:
		if InputMap.has_action("photo_mode") and ev.is_action_pressed("photo_mode") and open():
			get_viewport().set_input_as_handled()
		return
	if busy:
		get_viewport().set_input_as_handled()
		return
	var b: int = (ev as InputEventJoypadButton).button_index if ev is InputEventJoypadButton else -1
	if b == JOY_BUTTON_B or _game_action(ev, "menu_back"):
		close()
	elif b == JOY_BUTTON_X or _game_action(ev, "menu_clear"):
		take_photo()
	elif b == JOY_BUTTON_Y or _game_action(ev, "menu_reset"):
		set_ui_hidden(not _ui_hidden)
	elif b == JOY_BUTTON_BACK:
		reset_camera()
	elif b == JOY_BUTTON_RIGHT_STICK:
		focus_at()
	else:
		return
	get_viewport().set_input_as_handled()


static func _game_action(ev: InputEvent, action: String) -> bool:
	return ev is InputEventAction and InputMap.has_action(action) and ev.is_action_pressed(action)


## A PlayStation pad connected (by its name): the help line's button names.
static func ps_pad() -> bool:
	for d in Input.get_connected_joypads():
		var n := Input.get_joy_name(d).to_lower()
		if n.contains("ps") or n.contains("sony") or n.contains("dualsense") or n.contains("dualshock"):
			return true
	return false


# ------------------------------------------------------------- open / close

func _make_hooks() -> PhotoHooks:
	var path := str(setting("hooks_script", ""))
	var h: PhotoHooks = null
	if path != "" and ResourceLoader.exists(path):
		var s := load(path) as Script
		if s:
			h = s.new() as PhotoHooks
	if h == null:
		h = PhotoHooks.new()
	h.pm = self
	return h


func can_open() -> bool:
	if is_open:
		return false
	if hooks == null:
		hooks = _make_hooks()
	return hooks.can_open()


## Opens photo mode on the current view. False when it can't (no 3D camera,
## or the game says not now).
func open() -> bool:
	if not can_open():
		return false
	game_camera = get_viewport().get_camera_3d()
	if game_camera == null:
		return false
	is_open = true
	Engine.set_meta("photo_mode_open", true)
	_mouse_mode = Input.mouse_mode
	hooks.world_begin()
	hooks.begin_view(game_camera)

	camera = PhotoCamera.new()
	camera.name = "PhotoCamera"
	camera.max_distance = float(setting("max_distance", 30.0))
	camera.collision_mask = int(setting("collision_mask", 1))
	camera.exclude = hooks.collision_exclude(game_camera)
	camera.focus_pick = focus_at
	var frame := hooks.frame_node(game_camera)
	(frame if frame else get_tree().current_scene).add_child(camera)
	camera.setup(game_camera, hooks.up_dir(game_camera))
	focal_mm = fov_to_mm(camera.fov)
	time_value = 0.0
	sun_turn = 0.0
	sun_height = hooks.sun_height()

	_fx_layer = CanvasLayer.new()
	_fx_layer.layer = 120
	add_child(_fx_layer)
	_fx = ColorRect.new()
	_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.material = ShaderMaterial.new()
	(_fx.material as ShaderMaterial).shader = SHADER
	_fx_layer.add_child(_fx)

	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 121
	add_child(_ui_layer)
	_guides = PhotoGuides.new()
	_guides.pm = self
	_ui_layer.add_child(_guides)
	panel = PhotoPanel.new()
	panel.pm = self
	_ui_layer.add_child(panel)
	_ui_hidden = false

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	apply_all()
	opened.emit()
	return true


func close() -> void:
	if not is_open or busy:
		return
	_save_prefs()
	hooks.restore_time()
	if camera:
		camera.queue_free()
		camera.get_parent().remove_child(camera)
	camera = null
	if game_camera and is_instance_valid(game_camera):
		game_camera.make_current()
	for n in [_fx_layer, _ui_layer]:
		if n:
			n.queue_free()
	_fx_layer = null
	_ui_layer = null
	panel = null
	_guides = null
	hooks.end_view()
	hooks.world_end()
	Input.mouse_mode = _mouse_mode
	is_open = false
	Engine.set_meta("photo_mode_open", false)
	closed.emit()


func toggle() -> bool:
	if is_open:
		close()
		return false
	return open()


func reset_camera() -> void:
	if camera and game_camera:
		camera.reset_view(game_camera)
		camera.fov = game_camera.fov
		focal_mm = fov_to_mm(camera.fov)
		if panel:
			panel.sync()


func set_ui_hidden(on: bool) -> void:
	_ui_hidden = on
	if panel:
		panel.visible = not on
	if _guides:
		_guides.visible = not on


# -------------------------------------------------------------- the look

## Puts every value on the camera, the film pass and the world.
func apply_all() -> void:
	apply_look()
	apply_lens()
	if hooks.time_info().is_empty():
		hooks.set_sun(sun_height, sun_turn)
	else:
		hooks.set_time(time_value)


func apply_look() -> void:
	if _fx == null:
		return
	var m := _fx.material as ShaderMaterial
	for k in look:
		m.set_shader_parameter(k, look[k])
	m.set_shader_parameter("ref_height", float(screen_px().y))
	_fx.visible = PhotoLooks.match_preset(look) != "None"


func set_look(key: String, value: float) -> void:
	look[key] = value
	var n := PhotoLooks.match_preset(look)
	look_name = n if n != "" else "Custom"
	apply_look()


func set_preset(name: String) -> void:
	look = PhotoLooks.preset(name)
	look_name = name
	apply_look()
	if panel:
		panel.sync()


## 35 mm film (24 mm tall): focal length <-> vertical field of view.
static func mm_to_fov(mm: float) -> float:
	return rad_to_deg(2.0 * atan(12.0 / mm))


static func fov_to_mm(fov_deg: float) -> float:
	return 12.0 / tan(deg_to_rad(fov_deg) * 0.5)


func apply_lens() -> void:
	if camera == null:
		return
	camera.fov = clampf(mm_to_fov(focal_mm), 1.0, 170.0)
	var a := camera.attributes as CameraAttributesPractical
	if a == null:
		return
	a.dof_blur_far_enabled = dof
	a.dof_blur_near_enabled = dof
	if dof:
		var near_d := maxf(focus - focus_depth * 0.5, 0.05)
		a.dof_blur_far_distance = focus + focus_depth * 0.5
		a.dof_blur_far_transition = maxf(focus * 0.5, 0.5)
		a.dof_blur_near_distance = near_d
		a.dof_blur_near_transition = near_d * 0.7
		a.dof_blur_amount = blur


## Focus on what is in the middle of the screen (or at a screen point).
## Returns the distance, or -1 when nothing is there.
func focus_at(screen_pos := Vector2(-1, -1)) -> float:
	if camera == null:
		return -1.0
	var vp := camera.get_viewport()
	if screen_pos.x < 0.0:
		screen_pos = vp.get_visible_rect().size * 0.5
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 5000.0)
	q.exclude = camera.exclude
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return -1.0
	focus = from.distance_to(hit.position)
	dof = true
	apply_lens()
	if panel:
		panel.sync()
	return focus


func set_time(v: float) -> void:
	time_value = v
	hooks.set_time(v)
	if panel:
		panel.sync()


func set_sun(height: float, turn: float) -> void:
	sun_height = height
	sun_turn = turn
	hooks.set_sun(height, turn)


## The crop for the chosen aspect, in 0..1 of the screen.
func crop_rect(screen: Vector2) -> Rect2:
	var want := float(ASPECTS.get(aspect_name, 0.0))
	if want <= 0.0:
		return Rect2(0, 0, 1, 1)
	var have := screen.x / screen.y
	if want > have:
		var h := have / want
		return Rect2(0, (1.0 - h) * 0.5, 1, h)
	var w := want / have
	return Rect2((1.0 - w) * 0.5, 0, w, 1)


# -------------------------------------------------------------- photos

## Takes a photo at photo_scale (or `scale`) and saves it; returns the path
## ("" on failure). Rendered in scale x scale tiles, each one the screen's size.
func take_photo(scale := 0) -> String:
	if busy or camera == null:
		return ""
	busy = true
	if scale <= 0:
		scale = photo_scale
	var img := await capture(scale)
	var path := ""
	if img:
		var dir := str(setting("save_dir", "user://photos"))
		DirAccess.make_dir_recursive_absolute(dir)
		var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
		path = "%s/photo_%s.png" % [dir, stamp]
		var n := 2
		while FileAccess.file_exists(path):
			path = "%s/photo_%s_%d.png" % [dir, stamp, n]
			n += 1
		if img.save_png(path) != OK:
			path = ""
	busy = false
	last_photo = path
	if panel:
		panel.saved(path, img.get_size() if img else Vector2i.ZERO)
	if path != "":
		photo_saved.emit(path)
	return path


## Renders the view at `scale` times the screen, cropped to the aspect, as an
## RGB8 image. The panel and guides are hidden meanwhile.
func capture(scale := 1) -> Image:
	scale = clampi(scale, 1, 8)
	var vp := camera.get_viewport()
	var ui_was := not _ui_hidden
	set_ui_hidden(true)
	var m := _fx.material as ShaderMaterial
	var a := camera.attributes as CameraAttributesPractical
	var blur_was := a.dof_blur_amount if a else 0.0
	var tile_size := screen_px()
	var full := Image.create(tile_size.x * scale, tile_size.y * scale, false, Image.FORMAT_RGB8)
	if scale > 1:
		camera.projection = Camera3D.PROJECTION_FRUSTUM
		var h := 2.0 * camera.near * tan(deg_to_rad(camera.fov) * 0.5)
		var w := h * float(tile_size.x) / float(tile_size.y)
		camera.size = h / scale
		# Depth-of-field blur is sized to the screen: as big again per tile.
		if a and dof:
			a.dof_blur_amount = minf(blur * scale, 1.0)
		for j in scale:
			for i in scale:
				camera.frustum_offset = Vector2(((i + 0.5) / scale - 0.5) * w, (0.5 - (j + 0.5) / scale) * h)
				m.set_shader_parameter("tile_origin", Vector2(i, j) / scale)
				m.set_shader_parameter("tile_scale", 1.0 / scale)
				for f in SETTLE_FRAMES:
					await RenderingServer.frame_post_draw
				var tile := vp.get_texture().get_image()
				tile.convert(Image.FORMAT_RGB8)
				if tile.get_size() != tile_size:
					tile.resize(tile_size.x, tile_size.y, Image.INTERPOLATE_BILINEAR)
				full.blit_rect(tile, Rect2i(Vector2i.ZERO, tile_size), Vector2i(i * tile_size.x, j * tile_size.y))
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.frustum_offset = Vector2.ZERO
		m.set_shader_parameter("tile_origin", Vector2.ZERO)
		m.set_shader_parameter("tile_scale", 1.0)
		if a:
			a.dof_blur_amount = blur_was
	else:
		for f in 3:
			await RenderingServer.frame_post_draw
		var shot := vp.get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		full = shot
	var c := crop_rect(Vector2(full.get_size()))
	if c.size != Vector2.ONE:
		var r := Rect2i(Vector2i((c.position * Vector2(full.get_size())).round()), Vector2i((c.size * Vector2(full.get_size())).round()))
		full = full.get_region(r)
	set_ui_hidden(not ui_was)
	return full


## The screen's size in pixels (ViewportTexture.get_size() is in stretched
## canvas units under the canvas_items stretch mode).
func screen_px() -> Vector2i:
	var vp := get_viewport()
	if vp is Window:
		return (vp as Window).size
	if vp is SubViewport:
		return (vp as SubViewport).size
	return Vector2i(vp.get_visible_rect().size)


func open_photo_folder() -> void:
	var dir := str(setting("save_dir", "user://photos"))
	DirAccess.make_dir_recursive_absolute(dir)
	OS.shell_open(ProjectSettings.globalize_path(dir))


# -------------------------------------------------------------- prefs

func _save_prefs() -> void:
	var c := ConfigFile.new()
	c.set_value("look", "name", look_name)
	for k in look:
		c.set_value("look", k, look[k])
	for k in ["focus_depth", "blur", "aspect_name", "thirds", "photo_scale"]:
		c.set_value("photo", k, get(k))
	c.save(PREFS)


func _load_prefs() -> void:
	var c := ConfigFile.new()
	if c.load(PREFS) != OK:
		return
	look_name = str(c.get_value("look", "name", "None"))
	for k in look:
		look[k] = float(c.get_value("look", k, look[k]))
	for k in ["focus_depth", "blur", "aspect_name", "thirds", "photo_scale"]:
		if c.has_section_key("photo", k):
			set(k, c.get_value("photo", k))
