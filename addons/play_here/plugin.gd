@tool
extends EditorPlugin
## Play From Here: a "Play here" menu in the 3D editor's toolbar and
## Ctrl+Alt+P (play_here/key with Ctrl+Alt) start the game where the editor
## camera is. The menu also sets the clock (the editor's time or morning
## there) and how you start (by height, walking or flying); the choices are
## kept per project. Editor-only: no autoload.

const SETTINGS := {
	"play_here/hooks_script": "",
	"play_here/key": KEY_P,
}
const ID_PLAY := 0
const ID_CLOCK_EDITOR := 10
const ID_CLOCK_MORNING := 11
const ID_MODE_AUTO := 20
const ID_MODE_WALK := 21
const ID_MODE_FLY := 22

var _menu: MenuButton


func _enable_plugin() -> void:
	for k in SETTINGS:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, SETTINGS[k])
		ProjectSettings.set_initial_value(k, SETTINGS[k])
	ProjectSettings.save()


func _enter_tree() -> void:
	_menu = MenuButton.new()
	_menu.text = "Play here"
	_menu.tooltip_text = "Start the game where this camera is (Ctrl+Alt+P)"
	_menu.flat = true
	var p := _menu.get_popup()
	p.add_item("Play from here   Ctrl+Alt+P", ID_PLAY)
	p.add_separator("Clock")
	p.add_radio_check_item("The editor's time", ID_CLOCK_EDITOR)
	p.add_radio_check_item("Morning there", ID_CLOCK_MORNING)
	p.add_separator("Start")
	p.add_radio_check_item("By height (walk under 30 m)", ID_MODE_AUTO)
	p.add_radio_check_item("Walking", ID_MODE_WALK)
	p.add_radio_check_item("Flying", ID_MODE_FLY)
	p.hide_on_checkable_item_selection = false
	p.id_pressed.connect(_on_id)
	_sync_checks()
	add_control_to_container(CONTAINER_SPATIAL_EDITOR_MENU, _menu)


func _exit_tree() -> void:
	if _menu:
		remove_control_from_container(CONTAINER_SPATIAL_EDITOR_MENU, _menu)
		_menu.queue_free()
		_menu = null


func _shortcut_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k and k.pressed and not k.echo and k.ctrl_pressed and k.alt_pressed and not k.shift_pressed \
			and (k.keycode == int(PlayHere.setting("key", KEY_P)) or k.physical_keycode == int(PlayHere.setting("key", KEY_P))):
		get_viewport().set_input_as_handled()
		play()


func options() -> Dictionary:
	var es := EditorInterface.get_editor_settings()
	return {"clock": es.get_project_metadata("play_here", "clock", "editor"),
		"mode": es.get_project_metadata("play_here", "mode", "auto")}


func _on_id(id: int) -> void:
	var es := EditorInterface.get_editor_settings()
	match id:
		ID_PLAY:
			play()
		ID_CLOCK_EDITOR, ID_CLOCK_MORNING:
			es.set_project_metadata("play_here", "clock", "editor" if id == ID_CLOCK_EDITOR else "morning")
		ID_MODE_AUTO, ID_MODE_WALK, ID_MODE_FLY:
			es.set_project_metadata("play_here", "mode", {ID_MODE_AUTO: "auto", ID_MODE_WALK: "walk", ID_MODE_FLY: "fly"}[id])
	_sync_checks()


func _sync_checks() -> void:
	var o := options()
	var p := _menu.get_popup()
	p.set_item_checked(p.get_item_index(ID_CLOCK_EDITOR), o["clock"] == "editor")
	p.set_item_checked(p.get_item_index(ID_CLOCK_MORNING), o["clock"] == "morning")
	p.set_item_checked(p.get_item_index(ID_MODE_AUTO), o["mode"] == "auto")
	p.set_item_checked(p.get_item_index(ID_MODE_WALK), o["mode"] == "walk")
	p.set_item_checked(p.get_item_index(ID_MODE_FLY), o["mode"] == "fly")


## Builds the state from the editor camera, writes the start-up file and plays.
func play() -> void:
	var root := EditorInterface.get_edited_scene_root()
	var vp := EditorInterface.get_editor_viewport_3d(0)
	var cam := vp.get_camera_3d() if vp else null
	if root == null or cam == null:
		push_warning("Play here: open a 3D scene first")
		return
	var hooks := PlayHere.make_hooks()
	var state := PlayHere.build_state(cam.global_transform, root, options(), hooks)
	if str(state["scene"]) == "":
		push_warning("Play here: save the scene first")
		return
	if PlayHere.write_start(state) == "":
		return
	print("Play here: %s, %s" % [state["scene"].get_file(), hooks.describe(state["game"])])
	EditorInterface.play_custom_scene(state["scene"])
