class_name AudioMixerPanel
extends CanvasLayer
## The audio mixer and debugger (README.md): Shift+F11,
## or Mixer in the F11 inspector. Runs from the project only, like the inspector.
##   Buses    a strip per bus: live meter, trim (saved), mute / solo (not saved)
##   Levels   every level in the levels file (SoundLevels)
##   Sounds   every sound by name: a trim (saved) and a play button
##   Playing  what plays now: sound, bus, level, distance, occlusion; markers
##            in the world (a dot and the name; the selected one's reach)
## Changes are heard at once. Save shows the lines of levels.cfg that will
## change, then writes only those. Game hooks: DevToolsHooks.

const KEY := KEY_F11
const PANEL_H := 340.0
const ORANGE := Color(1.0, 0.62, 0.3)
const DIM := Color(0.55, 0.55, 0.55)
const MUTE_ON := Color(1.0, 0.62, 0.12)    # M lit: amber
const SOLO_ON := Color(0.3, 0.86, 1.0)     # S lit: cyan
const PILL := Color(15 / 255.0, 18 / 255.0, 22 / 255.0, 0.78)   # behind marker labels
const DIRTY_ROW := Color(1.0, 0.62, 0.3, 0.09)
const STEP_DB := 0.5        # − / +  (Shift: 0.1)
const METER_FX := "MixerMeter"  # the capture effect the RMS meters read (added once per bus)
const RMS_WINDOW := 0.3     # s
const PEAK_HOLD := 1.5      # s
## Strip groups, in signal-flow order (left to right): what each tints.
const GROUP_TINT := {&"leaf": Color(1, 1, 1, 0.025), &"sub": Color(0.45, 0.65, 1.0, 0.06), &"master": Color(1.0, 0.62, 0.3, 0.07)}
const GROUP_NAME := {&"leaf": "BUSES", &"sub": "SUB-MIXES", &"master": "MASTER"}
const LIST_EVERY := 0.25
const MAX_SOUND_ROWS := 150
const BUS_COLORS := {&"Body": Color(0.5, 0.8, 1.0), &"World": Color(0.6, 1.0, 0.6), &"Weather": Color(0.7, 0.7, 1.0),
	&"Ambience": Color(0.4, 0.9, 0.8), &"Suit": Color(1.0, 0.8, 0.5), &"UI": Color(1, 1, 1), &"Music": Color(1.0, 0.6, 0.9),
	&"Radio": Color(1.0, 0.9, 0.4), &"Static": Color(1.0, 0.9, 0.4), &"Far": Color(0.8, 0.6, 1.0)}

static var is_open := false
static var _inst: AudioMixerPanel

## The file Save writes (checks point it at a copy).
var file := SoundLevels.FILE
## Unsaved changes: "section/key" -> {section, key, old (in the file), new}.
var changes := {}
## What plays now (refreshed every LIST_EVERY s while open): dictionaries
## {node, name, bus, db, pos (or null), dist, reach, unit, occ}.
var playing: Array = []
var selected_player: Node
var markers := true

var _mouse_before := Input.MOUSE_MODE_VISIBLE
var _list_t := 0.0
var _muted := {}   # bus -> true (ours)
var _solo := {}    # bus -> true
var _root: Control
var _tabs: TabContainer
var _strips: Array = []    # {bus, meter, slider, value, vol, m, s, name, col, peak}
var _level_rows: Array = []  # {sec, key, spin, slider, label, panel, reset, play}
var _falloff: Control
var _pill: StyleBoxFlat
## The Levels tab's audition: one level playing (▶), at its level as it changes.
var audition_key := ""     # "section/key" or ""
var _aud_player: AudioStreamPlayer
var _aud_sound := {}
var _aud_t := 0.0
var _level_box: VBoxContainer
var _level_filter: LineEdit
var _sound_box: VBoxContainer
var _sound_filter: LineEdit
var _sound_rows: Array = []
var _play_tree: Tree
var _play_info: Label
var _play_head: Label
var _status: Label
var _save_btn: Button
var _dialog: PanelContainer
var _dialog_text: RichTextLabel
var _pending_text := ""
var _overlay: Control
var _ring: MeshInstance3D
var _ring_mesh: ImmediateMesh
var _setting := false


static func ensure() -> void:
	if _inst and is_instance_valid(_inst):
		return
	if not OS.has_feature("editor"):
		return
	_inst = AudioMixerPanel.new()
	_inst.name = "AudioMixer"
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_inst)


static func instance() -> AudioMixerPanel:
	return _inst if _inst and is_instance_valid(_inst) else null


func _ready() -> void:
	layer = 98
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func _exit_tree() -> void:
	if is_open:
		close()


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY and ev.shift_pressed and not ev.ctrl_pressed:
			toggle()
			get_viewport().set_input_as_handled()
			return
		if is_open and ev.keycode == KEY_ESCAPE:
			if _dialog.visible:
				_dialog.visible = false
			elif get_viewport().gui_get_focus_owner() is LineEdit:
				get_viewport().gui_release_focus()
			else:
				close()
			get_viewport().set_input_as_handled()
	elif is_open and markers and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		if get_viewport().gui_get_hovered_control() == null:
			var best: Node = null
			var bd := 24.0
			for e in playing:
				var sp = _screen(e)
				if sp != null and (sp as Vector2).distance_to(ev.position) < bd:
					bd = (sp as Vector2).distance_to(ev.position)
					best = e["node"]
			if best:
				select_player(best)
				_tabs.current_tab = 3
			get_viewport().set_input_as_handled()


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	if is_open:
		return
	var li := LiveInspector.instance()
	if li and LiveInspector.is_open:
		li.close()
	is_open = true
	_root.visible = true
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	DevToolsHooks.set_open(true)
	_fill_levels()
	_fill_sounds()
	_sync_strips()
	_meters_on(true)
	_gather()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_root.visible = false
	_dialog.visible = false
	_ring.visible = false
	audition("")
	_meters_on(false)
	DevToolsHooks.set_open(false)
	Input.mouse_mode = _mouse_before
	# mute / solo are for listening while it's open
	_solo.clear()
	_apply_mutes()


func _process(delta: float) -> void:
	if not is_open:
		return
	_update_meters(delta)
	_update_audition(delta)
	_list_t -= delta
	if _list_t <= 0.0:
		_list_t = LIST_EVERY
		_gather()
	_overlay.queue_redraw()
	_draw_ring()


# ------------------------------------------------------------------ changes

## Sets a level live and remembers it for Save.
func set_level(sec: StringName, key: StringName, v: float) -> void:
	v = snappedf(v, 0.1)
	var k := "%s/%s" % [sec, key]
	var was := SoundLevels.get_or(sec, key, 0.0)
	if not changes.has(k):
		changes[k] = {"section": sec, "key": key, "old": was, "had": SoundLevels.has(sec, key), "new": v}
	changes[k]["new"] = v
	if is_equal_approx(float(changes[k]["old"]), v):
		changes.erase(k)
	SoundLevels.set_db(sec, key, v)
	_update_save()
	_mark_rows()


func revert(sec: StringName, key: StringName) -> void:
	var k := "%s/%s" % [sec, key]
	if changes.has(k):
		SoundLevels.set_db(sec, key, float(changes[k]["old"]))
		changes.erase(k)
	_update_save()
	_sync_all()


func revert_all() -> void:
	for k in changes.keys():
		var c: Dictionary = changes[k]
		SoundLevels.set_db(c["section"], c["key"], float(c["old"]))
	changes.clear()
	_update_save()
	_sync_all()


func _update_save() -> void:
	_save_btn.text = "Save (%d)" % changes.size()
	_save_btn.disabled = changes.is_empty()


## levels.cfg's text with every change written: each changed line replaced,
## new ones added at their section's end; a [sound] trim back to 0 removed.
func planned_text() -> String:
	var text := FileAccess.get_file_as_string(file)
	for k in changes:
		var c: Dictionary = changes[k]
		var rm: bool = c["section"] == &"sound" and is_zero_approx(float(c["new"]))
		text = set_cfg_line(text, String(c["section"]), String(c["key"]), float(c["new"]), rm)
	return text


func save_preview() -> void:
	if changes.is_empty():
		return
	var old := FileAccess.get_file_as_string(file)
	_pending_text = planned_text()
	var lines := InspectorSaver.diff(old, _pending_text)
	var t := "[color=#ffa050]Save: these lines will change[/color]\n[b]%s[/b]  (%d lines)\n" % [file, lines.size()]
	for l in lines:
		t += "[color=%s]%s[/color]\n" % ["#ff7070" if l.begins_with("-") else "#80e080", l.replace("[", "[lb]")]
	_dialog_text.text = t
	_dialog.visible = true


func save_write() -> bool:
	if _pending_text == "":
		_pending_text = planned_text()
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		_say("Can't write %s" % file)
		return false
	f.store_string(_pending_text)
	f.close()
	_pending_text = ""
	_dialog.visible = false
	_say("Saved %d level%s to %s" % [changes.size(), "" if changes.size() == 1 else "s", file.get_file()])
	changes.clear()
	_update_save()
	_mark_rows()
	return true


static func _fmt(v: float) -> String:
	return var_to_str(snappedf(v, 0.01))


## `text` (a ConfigFile) with `key=value` set in [section] (or removed); a
## missing section is added at the end. Nothing else changes.
static func set_cfg_line(text: String, sec: String, key: String, value: float, remove := false) -> String:
	var lines := text.split("\n")
	var start := -1
	for i in lines.size():
		if lines[i].strip_edges() == "[%s]" % sec:
			start = i
			break
	if start == -1:
		if remove:
			return text
		return text.rstrip("\n") + "\n\n[%s]\n\n%s=%s\n" % [sec, key, _fmt(value)]
	var end := lines.size()
	for i in range(start + 1, lines.size()):
		if lines[i].begins_with("["):
			end = i
			break
	for i in range(start + 1, end):
		var l := lines[i]
		var eq := l.find("=")
		if eq > 0 and not l.begins_with(";") and l.substr(0, eq).strip_edges() == key:
			if remove:
				lines.remove_at(i)
			else:
				lines[i] = key + "=" + _fmt(value)
			return "\n".join(lines)
	if remove:
		return text
	# after the section's last value (its trailing blank lines and the next
	# section's comments stay where they are)
	var at := end
	while at > start + 1 and (lines[at - 1].strip_edges() == "" or lines[at - 1].begins_with(";")):
		at -= 1
	if at == start + 1 and at < end and lines[at].strip_edges() == "":
		at += 1
	lines.insert(at, key + "=" + _fmt(value))
	return "\n".join(lines)


# ------------------------------------------------------------------ buses

func _apply_mutes() -> void:
	var keep := {}
	for b in _solo:
		var i := AudioServer.get_bus_index(b)
		# the soloed bus, where it sends (up to Master) and what sends into it
		var up := i
		while up >= 0:
			keep[AudioServer.get_bus_name(up)] = true
			up = AudioServer.get_bus_index(AudioServer.get_bus_send(up)) if up > 0 else -1
		for j in AudioServer.bus_count:
			var k := j
			while k > 0:
				if k == i:
					keep[AudioServer.get_bus_name(j)] = true
					break
				k = AudioServer.get_bus_index(AudioServer.get_bus_send(k))
	for s in _strips:
		var b: StringName = s["bus"]
		var i := AudioServer.get_bus_index(b)
		if i < 0:
			continue
		var mute: bool = (s["m"] as Button).button_pressed and is_open
		if not _solo.is_empty() and not keep.has(String(b)):
			mute = true
		AudioServer.set_bus_mute(i, mute)
		# silenced by someone else's solo: the strip dims
		(s["col"] as Control).modulate.a = 0.45 if mute and not (s["m"] as Button).button_pressed else 1.0
		if not is_open:
			(s["m"] as Button).set_pressed_no_signal(false)
			(s["s"] as Button).set_pressed_no_signal(false)
			(s["col"] as Control).modulate.a = 1.0


func _sync_strips() -> void:
	_setting = true
	for s in _strips:
		var v := SoundLevels.bus_trim(s["bus"])
		(s["slider"] as VSlider).value = v
		(s["value"] as Label).text = "trim %+.1f" % v
	_setting = false


## The RMS meters read each bus through a capture effect at the end of its
## chain: added once (so other effects' places never move), on only while the
## mixer is open. Off, it costs nothing.
func _meters_on(on: bool) -> void:
	for s in _strips:
		var i := AudioServer.get_bus_index(s["bus"])
		if i < 0:
			continue
		var at := -1
		for k in AudioServer.get_bus_effect_count(i):
			if AudioServer.get_bus_effect(i, k).resource_name == METER_FX:
				at = k
		if at < 0:
			if not on:
				continue
			var cap := AudioEffectCapture.new()
			cap.resource_name = METER_FX
			cap.buffer_length = 0.1
			AudioServer.add_bus_effect(i, cap)
			at = AudioServer.get_bus_effect_count(i) - 1
		var c := AudioServer.get_bus_effect(i, at) as AudioEffectCapture
		c.clear_buffer()
		AudioServer.set_bus_effect_enabled(i, at, on)
		s["cap"] = c
		s["cap_i"] = at
		(s["meter"] as BusMeter).reset()


## Peak (the bus's own, after its fader) and RMS (the capture's frames over
## RMS_WINDOW, plus the bus volume, as the capture sits before it).
func _update_meters(delta: float) -> void:
	var k := 1.0 - exp(-delta / RMS_WINDOW)
	for s in _strips:
		var i := AudioServer.get_bus_index(s["bus"])
		if i < 0:
			continue
		var m := s["meter"] as BusMeter
		var peak := maxf(AudioServer.get_bus_peak_volume_left_db(i, 0), AudioServer.get_bus_peak_volume_right_db(i, 0))
		var pw := 0.0
		var cap := s.get("cap") as AudioEffectCapture
		if cap:
			var n := cap.get_frames_available()
			if n > 0:
				var buf := cap.get_buffer(n)
				var stride := maxi(1, n / 256)
				var sum := 0.0
				var cnt := 0
				for j in range(0, n, stride):
					var f := buf[j]
					sum += (f.x * f.x + f.y * f.y) * 0.5
					cnt += 1
				pw = sum / cnt
		m.power = lerpf(m.power, pw, k)
		# a bus trim added after the capture (one set first while open) counts too
		var post := AudioServer.get_bus_volume_db(i)
		for e in range(int(s.get("cap_i", 999)) + 1, AudioServer.get_bus_effect_count(i)):
			var fx := AudioServer.get_bus_effect(i, e)
			if fx is AudioEffectAmplify and fx.resource_name == SoundLevels.TRIM_EFFECT and AudioServer.is_bus_effect_enabled(i, e):
				post += (fx as AudioEffectAmplify).volume_db
		var rms := linear_to_db(sqrt(m.power)) + post if m.power > 1e-12 else -200.0
		if AudioServer.is_bus_mute(i):
			rms = -200.0
		m.set_levels(peak, rms, delta)
		var pl := s["peak"] as Label
		pl.text = "%.1f" % m.hold_db if m.hold_db > -60.0 else "−∞"
		pl.add_theme_color_override("font_color", BusMeter.color_at(m.hold_db) if m.hold_db > -60.0 else DIM)
		(s["vol"] as Label).text = "vol %+.1f" % AudioServer.get_bus_volume_db(i)


# ------------------------------------------------------------------ playing

## Every playing AudioStreamPlayer / 3D, with what the list and markers show.
func _gather() -> void:
	playing.clear()
	var cam := get_viewport().get_camera_3d()
	for n in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		var p := n as AudioStreamPlayer3D
		if not p.playing or not p.is_inside_tree():
			continue
		playing.append({"node": p, "name": sound_name(p), "bus": p.bus, "db": p.volume_db, "pos": p.global_position,
			"dist": cam.global_position.distance_to(p.global_position) if cam else 0.0,
			"reach": p.max_distance, "unit": p.unit_size, "occ": float(p.get_meta(&"occ", 0.0))})
	for n in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		var p := n as AudioStreamPlayer
		if not p.playing:
			continue
		playing.append({"node": p, "name": sound_name(p), "bus": p.bus, "db": p.volume_db, "pos": null,
			"dist": 0.0, "reach": 0.0, "unit": 0.0, "occ": 0.0})
	playing.sort_custom(func(a, b): return a["db"] > b["db"])
	if selected_player and (not is_instance_valid(selected_player) or not selected_player.get("playing")):
		selected_player = null
	_fill_playing()


## A player's sound name: Sfx's, else its stream's file, else the node's name.
static func sound_name(p: Node) -> String:
	if p.has_meta(&"sfx_name"):
		return String(p.get_meta(&"sfx_name"))
	var s := p.get("stream") as AudioStream
	if s and s.resource_path != "" and not s.resource_path.contains("::"):
		return s.resource_path.get_file().get_basename()
	return String(p.name)


func _fill_playing() -> void:
	var n3 := 0
	for e in playing:
		if e["pos"] != null:
			n3 += 1
	_play_head.text = "%d playing (%d in 3D, %d flat)" % [playing.size(), n3, playing.size() - n3]
	if DevToolsHooks.voices.is_valid():
		var vc: Vector2i = DevToolsHooks.voices.call()
		_play_head.text += "   voices %d / %d" % [vc.x, vc.y]
	_play_tree.clear()
	var root := _play_tree.create_item()
	var sel: TreeItem = null
	for e in playing:
		var it := _play_tree.create_item(root)
		it.set_text(0, e["name"])
		it.set_text(1, String(e["bus"]))
		it.set_text(2, "%.1f" % e["db"])
		it.set_text(3, "%.0f m" % e["dist"] if e["pos"] != null else "flat")
		it.set_text(4, "%d%%" % roundi(e["occ"] * 100.0) if e["occ"] > 0.005 else "")
		it.set_custom_color(1, BUS_COLORS.get(e["bus"], Color.WHITE))
		it.set_metadata(0, e["node"])
		if e["node"] == selected_player:
			sel = it
	if sel:
		sel.select(0)
	_show_player()


func select_player(p: Node) -> void:
	selected_player = p
	_fill_playing()


func _show_player() -> void:
	var p := selected_player
	if p == null:
		_play_info.text = "Pick a row, or click a marker in the world."
		_falloff.visible = false
		return
	var chain := []
	var i := AudioServer.get_bus_index(p.get("bus"))
	while i >= 0:
		chain.append(AudioServer.get_bus_name(i))
		i = AudioServer.get_bus_index(AudioServer.get_bus_send(i)) if i > 0 else -1
	var nm := sound_name(p)
	var t := "%s   %s\nBus: %s\nLevel %.1f dB (its trim %+.1f)" % [nm, p.get_path(), " → ".join(chain),
		p.get("volume_db"), SoundLevels.trim(nm)]
	if p is AudioStreamPlayer3D:
		var a := p as AudioStreamPlayer3D
		t += "   ·   full within %.1f m, heard to %s   ·   occluded %d%%" % [a.unit_size,
			"%.0f m" % a.max_distance if a.max_distance > 0.0 else "any distance", roundi(float(a.get_meta(&"occ", 0.0)) * 100.0)]
	var s := p.get("stream") as AudioStream
	if s:
		t += "\nStream: %s (%.1f s)" % [s.resource_path if s.resource_path != "" else s.get_class(), s.get_length()]
	_play_info.text = t
	_falloff.visible = p is AudioStreamPlayer3D
	_falloff.queue_redraw()


## A 3D player's level from distance alone (dB), as the engine works it out
## (AudioStreamPlayer3D's attenuation models; capped at its max_db); -INF past
## its max distance.
static func distance_db(p: AudioStreamPlayer3D, d: float) -> float:
	if p.max_distance > 0.0 and d > p.max_distance:
		return -INF
	var r := d / maxf(p.unit_size, 0.001)
	var att := 0.0
	match p.attenuation_model:
		AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE:
			att = linear_to_db(1.0 / (r + 0.00001))
		AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE:
			att = linear_to_db(1.0 / (r * r + 0.00001))
		AudioStreamPlayer3D.ATTENUATION_LOGARITHMIC:
			att = -20.0 * log(r + 0.00001)
	return minf(att, p.max_db - p.volume_db)


## The selected 3D sound's fall-off as a bar: full level within its unit size,
## fading to its max distance, silent past it; where the listener is now.
func _draw_falloff() -> void:
	var p := selected_player as AudioStreamPlayer3D
	if p == null or not is_instance_valid(p):
		return
	var c := _falloff
	var font := ThemeDB.fallback_font
	var cam := get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(p.global_position) if cam else 0.0
	var unit := p.unit_size
	var reach := p.max_distance
	var span := maxf(maxf(reach * 1.12, d * 1.06), unit * 4.0) if reach > 0.0 else maxf(d * 1.3, unit * 12.0)
	var w := c.size.x - 16.0
	var x0 := 8.0
	var y := 18.0
	var h := 9.0
	var X := func(m: float) -> float: return x0 + clampf(m / span, 0.0, 1.0) * w
	var full := Color(0.45, 0.95, 0.45)
	var fade := Color(1.0, 0.62, 0.3, 0.55)
	c.draw_rect(Rect2(x0, y, w, h), Color(0.2, 0.2, 0.22))     # silent
	var xu: float = X.call(unit)
	var xr: float = X.call(reach) if reach > 0.0 else x0 + w
	c.draw_rect(Rect2(x0, y, xu - x0, h), full)
	# the roll-off, fading out
	if xr > xu:
		c.draw_polygon(PackedVector2Array([Vector2(xu, y), Vector2(xr, y), Vector2(xr, y + h), Vector2(xu, y + h)]),
			PackedColorArray([full, fade, fade, full]))
	var small := 11
	c.draw_string(font, Vector2(xu - 6, y + h + 13), "%.0f m" % unit, HORIZONTAL_ALIGNMENT_LEFT, -1, small, DIM)
	if reach > 0.0:
		c.draw_string(font, Vector2(xr - 12, y + h + 13), "%.0f m" % reach, HORIZONTAL_ALIGNMENT_LEFT, -1, small, DIM)
	# the listener
	var xl: float = X.call(d)
	var lvl := distance_db(p, d)
	var out := is_inf(lvl)
	var lc := Color(1.0, 0.4, 0.35) if out else Color.WHITE
	c.draw_line(Vector2(xl, y - 3), Vector2(xl, y + h + 2), lc, 2.0)
	c.draw_colored_polygon(PackedVector2Array([Vector2(xl - 4, y - 8), Vector2(xl + 4, y - 8), Vector2(xl, y - 3)]), lc)
	var say := "you %.0f m: %s" % [d, "out of reach, silent" if out else "%+.1f dB from distance" % lvl]
	var tw := font.get_string_size(say, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	c.draw_string(font, Vector2(clampf(xl - tw * 0.5, 0.0, c.size.x - tw), y - 10), say, HORIZONTAL_ALIGNMENT_LEFT, -1, small, lc)


func _screen(e: Dictionary) -> Variant:
	if e["pos"] == null:
		return null
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(e["pos"]):
		return null
	return cam.unproject_position(e["pos"])


func _draw_markers() -> void:
	if not markers:
		return
	var font := ThemeDB.fallback_font
	for e in playing:
		var sp = _screen(e)
		if sp == null:
			continue
		var sel: bool = e["node"] == selected_player
		var c: Color = ORANGE if sel else BUS_COLORS.get(e["bus"], Color.WHITE)
		_overlay.draw_circle(sp, 7.0 if sel else 4.0, c)
		_overlay.draw_arc(sp, 9.0 if sel else 6.0, 0.0, TAU, 20, Color(0, 0, 0, 0.6), 1.5)
		var label := "%s  %.0f dB  %.0f m" % [e["name"], e["db"], e["dist"]]
		# a dark pill behind the text: readable over sky, cloud or lava
		var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var at: Vector2 = sp + Vector2(13, 4)
		_overlay.draw_style_box(_pill, Rect2(at + Vector2(-6, -ts.y + 1), ts + Vector2(12, 5)))
		_overlay.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, c)


## The selected 3D sound's reach in the world: full level within its unit
## size (inner), heard to its max distance (outer), three rings each.
func _draw_ring() -> void:
	var p := selected_player as AudioStreamPlayer3D
	_ring.visible = markers and p != null and is_instance_valid(p)
	if not _ring.visible:
		return
	_ring.global_position = p.global_position
	_ring_mesh.clear_surfaces()
	_ring_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for r in [p.unit_size, p.max_distance]:
		if r <= 0.0:
			continue
		for axes in [[Vector3.RIGHT, Vector3.UP], [Vector3.RIGHT, Vector3.BACK], [Vector3.UP, Vector3.BACK]]:
			for k in 48:
				var a0 := k * TAU / 48.0
				var a1 := (k + 1) * TAU / 48.0
				_ring_mesh.surface_add_vertex((axes[0] * cos(a0) + axes[1] * sin(a0)) * r)
				_ring_mesh.surface_add_vertex((axes[0] * cos(a1) + axes[1] * sin(a1)) * r)
	_ring_mesh.surface_end()


# ------------------------------------------------------------------ audition

## What a level plays, from the game (DevToolsHooks.level_sound): {stream,
## bus, db (extra, default 0)}; {} for levels that aren't one sound.
func _level_sound(sec: StringName, key: StringName) -> Dictionary:
	if not DevToolsHooks.level_sound.is_valid():
		return {}
	var d = DevToolsHooks.level_sound.call(sec, key)
	return d if d is Dictionary and d.get("stream") is AudioStream else {}


## Plays one level ("section/key"; "" stops): a loop keeps playing, a one-shot
## plays again every moment (a new take each time), at the level as it is
## now, so moving its slider is heard at once.
func audition(k: String) -> void:
	audition_key = k
	_aud_sound = {}
	_aud_t = 0.0
	if _aud_player:
		_aud_player.stop()
	for r in _level_rows:
		if is_instance_valid(r["play"]):
			_play_look(r["play"], "%s/%s" % [r["sec"], r["key"]] == k)
	if k != "":
		_update_audition(0.0)


func _update_audition(delta: float) -> void:
	if audition_key == "":
		return
	var sk := audition_key.split("/")
	var sec := StringName(sk[0])
	var key := StringName(sk[1])
	_aud_t -= delta
	if _aud_sound.is_empty() or (_aud_t <= 0.0 and not _aud_sound.get("loop", false)):
		_aud_sound = _level_sound(sec, key)
		if _aud_sound.is_empty():
			audition("")
			return
		var st := _aud_sound["stream"] as AudioStream
		_aud_sound["loop"] = bool(_aud_sound.get("loop", false)) or st.get_length() <= 0.0 or st.get("loop") == true or (st is AudioStreamWAV and (st as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED)
		_aud_player.stream = st
		_aud_player.bus = _aud_sound.get("bus", &"Master")
		_aud_player.volume_db = SoundLevels.db(sec, key) + float(_aud_sound.get("db", 0.0))
		_aud_player.play()
		_aud_t = maxf(st.get_length() + 0.35, 0.7)
	_aud_player.volume_db = SoundLevels.db(sec, key) + float(_aud_sound.get("db", 0.0))


# ------------------------------------------------------------------ lists

func _fill_levels() -> void:
	for c in _level_box.get_children():
		c.queue_free()
	_level_rows.clear()
	var f := _level_filter.text.strip_edges().to_lower()
	for sec in SoundLevels.sections():
		if sec == &"bus" or sec == &"sound":
			continue
		var keys := SoundLevels.keys(sec).filter(func(k): return f == "" or String(sec).contains(f) or String(k).contains(f))
		if keys.is_empty():
			continue
		var h := Label.new()
		h.text = String(sec)
		h.add_theme_color_override("font_color", ORANGE)
		_level_box.add_child(h)
		for k in keys:
			_level_rows.append(_level_row(sec, k))
	_mark_rows()


func _level_row(sec: StringName, key: StringName) -> Dictionary:
	var row := _row_box(_level_box)
	var play := Button.new()
	play.text = "▶"
	play.flat = true
	play.toggle_mode = true
	play.focus_mode = Control.FOCUS_NONE
	play.custom_minimum_size.x = 26
	var snd := _level_sound(sec, key)
	play.disabled = snd.is_empty()
	play.tooltip_text = ("Audition: plays at this level while you change it (again to stop)" if not snd.is_empty()
		else "Nothing to audition: a mix amount, not one sound")
	play.toggled.connect(func(on): audition("%s/%s" % [sec, key] if on else ""))
	row.add_child(play)
	var l := Label.new()
	l.text = String(key)
	l.custom_minimum_size.x = 190
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.tooltip_text = "Right-click: back to the file's value"
	l.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT: revert(sec, key))
	row.add_child(l)
	var sl := HSlider.new()
	sl.min_value = -60.0
	sl.max_value = 20.0
	sl.step = 0.1
	sl.allow_greater = true
	sl.allow_lesser = true
	sl.custom_minimum_size.x = 260
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sl)
	var sp := DbField.new()
	row.add_child(sp)
	var rs := _reset_button(func(): revert(sec, key))
	row.add_child(rs)
	var r := {"sec": sec, "key": key, "spin": sp, "slider": sl, "label": l, "panel": row.get_parent(), "reset": rs, "play": play}
	var apply := func(v: float):
		if _setting:
			return
		set_level(sec, key, v)
		_setting = true
		sl.value = v
		sp.value = v
		_setting = false
	sl.value_changed.connect(apply)
	sp.value_changed.connect(apply)
	_setting = true
	sl.value = SoundLevels.db(sec, key)
	sp.value = sl.value
	_setting = false
	_play_look(play, audition_key == "%s/%s" % [sec, key])
	return r


## ▶ idle, ■ (orange) while it auditions.
func _play_look(b: Button, on: bool) -> void:
	b.set_pressed_no_signal(on)
	b.text = "■" if on else "▶"
	b.add_theme_color_override("font_color", ORANGE if on else Color(0.9, 0.9, 0.9))
	b.add_theme_color_override("font_pressed_color", ORANGE)
	b.add_theme_color_override("font_hover_pressed_color", ORANGE)


## A row in a tinted panel (amber while it holds an unsaved change).
func _row_box(parent: Control) -> HBoxContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	pc.add_theme_stylebox_override("panel", sb)
	parent.add_child(pc)
	var row := HBoxContainer.new()
	pc.add_child(row)
	return row


func _reset_button(cb: Callable) -> Button:
	var b := Button.new()
	b.text = "↺"
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "Back to the file's value"
	b.add_theme_color_override("font_color", ORANGE)
	b.modulate.a = 0.0   # shown only on a changed row (keeps its room)
	b.disabled = true
	b.pressed.connect(cb)
	return b


func _fill_sounds() -> void:
	for c in _sound_box.get_children():
		c.queue_free()
	_sound_rows.clear()
	var names := {}
	if DevToolsHooks.sound_names.is_valid():
		for n in DevToolsHooks.sound_names.call():
			names[String(n)] = true
	for e in playing:
		names[String(e["name"])] = true
	for n in SoundLevels.keys(&"sound"):
		names[String(n)] = true
	var f := _sound_filter.text.strip_edges().to_lower()
	var list := names.keys().filter(func(n): return f == "" or n.contains(f))
	list.sort()
	var shown := 0
	for n in list:
		if shown >= MAX_SOUND_ROWS:
			var more := Label.new()
			more.text = "… %d more: type to filter" % (list.size() - shown)
			more.add_theme_color_override("font_color", DIM)
			_sound_box.add_child(more)
			break
		shown += 1
		var row := _row_box(_sound_box)
		var play := Button.new()
		play.text = "▶"
		play.flat = true
		play.tooltip_text = "Play it once (with its trim)"
		play.pressed.connect(func(): DevToolsHooks.play_sound.call(n))
		play.disabled = not DevToolsHooks.play_sound.is_valid()
		row.add_child(play)
		var l := Label.new()
		l.text = n
		l.custom_minimum_size.x = 230
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT: revert(&"sound", StringName(n)))
		row.add_child(l)
		var sp := DbField.new()
		sp.value = SoundLevels.trim(n)
		sp.value_changed.connect(func(v): if not _setting: set_level(&"sound", StringName(n), v))
		row.add_child(sp)
		var rs := _reset_button(func(): revert(&"sound", StringName(n)))
		row.add_child(rs)
		var c := Label.new()
		var times := int(DevToolsHooks.played.call(n)) if DevToolsHooks.played.is_valid() else 0
		c.text = "played %d×" % times if times > 0 else ""
		c.add_theme_color_override("font_color", DIM)
		row.add_child(c)
		_sound_rows.append({"sec": &"sound", "key": StringName(n), "spin": sp, "label": l, "panel": row.get_parent(), "reset": rs})
	_mark_rows()


func _mark_rows() -> void:
	for r in _level_rows + _sound_rows:
		if not is_instance_valid(r["label"]):
			continue
		var on := changes.has("%s/%s" % [r["sec"], r["key"]])
		(r["label"] as Label).add_theme_color_override("font_color", ORANGE if on else Color(0.9, 0.9, 0.9))
		((r["panel"] as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat).bg_color = DIRTY_ROW if on else Color(0, 0, 0, 0)
		(r["reset"] as Button).modulate.a = 1.0 if on else 0.0
		(r["reset"] as Button).disabled = not on
	for s in _strips:
		var on := changes.has("bus/%s" % s["bus"])
		(s["name"] as Label).add_theme_color_override("font_color", ORANGE if on else Color(0.9, 0.9, 0.9))


func _sync_all() -> void:
	_setting = true
	for r in _level_rows:
		if is_instance_valid(r["spin"]):
			var v := SoundLevels.db(r["sec"], r["key"])
			r["spin"].value = v
			r["slider"].value = v
	for r in _sound_rows:
		if is_instance_valid(r["spin"]):
			r["spin"].value = SoundLevels.trim(String(r["key"]))
	_setting = false
	_sync_strips()
	_mark_rows()


## Shows a sound in the Sounds tab.
func show_sound(n: String) -> void:
	_tabs.current_tab = 2
	_sound_filter.text = n
	_fill_sounds()


# ------------------------------------------------------------------ UI

func _say(s: String) -> void:
	_status.text = s


func _flat(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.pressed.connect(cb)
	return b


func _panel_style(alpha := 0.96) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.11, 0.11, 0.12, alpha)
	s.border_color = Color(0.28, 0.28, 0.3)
	s.set_border_width_all(1)
	s.set_content_margin_all(8)
	return s


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var th := Theme.new()
	th.default_font_size = 13
	_root.theme = th
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_markers)
	_root.add_child(_overlay)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_top = -PANEL_H
	_root.add_child(panel)
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var t := Label.new()
	t.text = "MIXER"
	t.add_theme_color_override("font_color", ORANGE)
	top.add_child(t)
	_status = Label.new()
	_status.add_theme_color_override("font_color", DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	top.add_child(_status)
	var mk := CheckBox.new()
	mk.text = "Markers"
	mk.button_pressed = true
	mk.tooltip_text = "Playing sounds in the world: a dot and the name; the selected one's reach"
	mk.toggled.connect(func(on): markers = on)
	top.add_child(mk)
	top.add_child(_flat("Inspector", func():
		close()
		var li := LiveInspector.instance()
		if li:
			li.open()))
	top.add_child(_flat("Revert all", revert_all))
	_save_btn = _flat("Save (0)", save_preview)
	_save_btn.disabled = true
	top.add_child(_save_btn)
	top.add_child(_flat("✕", close))
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	_build_buses()
	_build_levels()
	_build_sounds()
	_build_playing()
	# the save preview
	_dialog = PanelContainer.new()
	var ds := _panel_style(1.0)
	ds.border_color = ORANGE.darkened(0.3)
	_dialog.add_theme_stylebox_override("panel", ds)
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_dialog.custom_minimum_size = Vector2(620, 300)
	_dialog.offset_left = -310
	_dialog.offset_top = -150
	_dialog.visible = false
	_root.add_child(_dialog)
	var dv := VBoxContainer.new()
	_dialog.add_child(dv)
	_dialog_text = RichTextLabel.new()
	_dialog_text.bbcode_enabled = true
	_dialog_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(_dialog_text)
	var db := HBoxContainer.new()
	db.alignment = BoxContainer.ALIGNMENT_END
	dv.add_child(db)
	db.add_child(_flat("Cancel", func(): _dialog.visible = false))
	db.add_child(_flat("Write", save_write))
	_pill = StyleBoxFlat.new()
	_pill.bg_color = PILL
	_pill.set_corner_radius_all(9)
	_aud_player = AudioStreamPlayer.new()
	_aud_player.name = "Audition"
	add_child(_aud_player)
	_ring_mesh = ImmediateMesh.new()
	_ring = MeshInstance3D.new()
	_ring.mesh = _ring_mesh
	_ring.top_level = true
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = ORANGE
	m.no_depth_test = true
	_ring.material_override = m
	_ring.visible = false
	add_child(_ring)


## A bus's place in the routing: Master, a sub-mix (others send into it) or
## a leaf.
static func bus_group(i: int) -> StringName:
	if i == 0:
		return &"master"
	var name := AudioServer.get_bus_name(i)
	for j in AudioServer.bus_count:
		if j > 0 and AudioServer.get_bus_send(j) == StringName(name):
			return &"sub"
	return &"leaf"


static func _bus_depth(i: int) -> int:
	var d := 0
	while i > 0 and d < 32:
		i = AudioServer.get_bus_index(AudioServer.get_bus_send(i))
		d += 1
	return d


## Strips in signal-flow order, like a console: the buses, then the
## sub-mixes (deepest first: Room before Game), then Master on the right.
func _build_buses() -> void:
	var sc := ScrollContainer.new()
	sc.name = "Buses"
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(sc)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	sc.add_child(h)
	var groups := {&"leaf": [], &"sub": [], &"master": []}
	for i in AudioServer.bus_count:
		groups[bus_group(i)].append(i)
	groups[&"sub"].sort_custom(func(a, b): return _bus_depth(a) > _bus_depth(b))
	for g in [&"leaf", &"sub", &"master"]:
		if groups[g].is_empty():
			continue
		var pc := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = GROUP_TINT[g]
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(4)
		pc.add_theme_stylebox_override("panel", sb)
		h.add_child(pc)
		var gv := VBoxContainer.new()
		gv.add_theme_constant_override("separation", 0)
		pc.add_child(gv)
		var gl := Label.new()
		gl.text = GROUP_NAME[g]
		gl.add_theme_font_size_override("font_size", 10)
		gl.add_theme_color_override("font_color", DIM)
		gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gv.add_child(gl)
		var gh := HBoxContainer.new()
		gh.add_theme_constant_override("separation", 4)
		gh.size_flags_vertical = Control.SIZE_EXPAND_FILL
		gv.add_child(gh)
		for i in groups[g]:
			_bus_strip(gh, i)


func _bus_strip(parent: Control, i: int) -> void:
	var b := AudioServer.get_bus_name(i)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 70
	col.add_theme_constant_override("separation", 1)
	parent.add_child(col)
	var name := Label.new()
	name.text = b
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.tooltip_text = "Right-click: back to the file's trim"
	name.mouse_filter = Control.MOUSE_FILTER_STOP
	name.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT: revert(&"bus", StringName(b)))
	col.add_child(name)
	var to := Label.new()
	to.text = "→ %s" % AudioServer.get_bus_send(i) if i > 0 else "out"
	to.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	to.add_theme_font_size_override("font_size", 10)
	to.add_theme_color_override("font_color", DIM)
	to.tooltip_text = "Where it sends"
	to.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(to)
	var pk := Label.new()
	pk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pk.add_theme_font_size_override("font_size", 11)
	pk.tooltip_text = "Peak held (dB)"
	col.add_child(pk)
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 2)
	col.add_child(mid)
	var meter := BusMeter.new()
	meter.custom_minimum_size = Vector2(12, 118)
	meter.tooltip_text = "Peak (light) and RMS (solid), dB; the line holds the peak.\nThe lamp on top stays red after anything above 0 dB: click to clear."
	mid.add_child(meter)
	var sl := VSlider.new()
	sl.min_value = -30.0
	sl.max_value = 12.0
	sl.step = 0.1
	sl.tooltip_text = "Trim (dB, saved): after the volume settings. Double-click: 0 dB"
	sl.custom_minimum_size = Vector2(0, 118)
	sl.draw.connect(func(): _draw_unity(sl))
	sl.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.double_click and ev.button_index == MOUSE_BUTTON_LEFT:
			sl.value = 0.0
			sl.accept_event())
	mid.add_child(sl)
	var val := Label.new()
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.tooltip_text = "Trim (dB, saved)"
	val.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(val)
	var vol := Label.new()
	vol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vol.add_theme_color_override("font_color", DIM)
	vol.add_theme_font_size_override("font_size", 10)
	vol.tooltip_text = "The bus's volume now (settings, Acoustics, ducks)"
	vol.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(vol)
	var ms := HBoxContainer.new()
	ms.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(ms)
	var mb := _lamp_button("M", MUTE_ON, "Mute (while the mixer is open)")
	ms.add_child(mb)
	var sb := _lamp_button("S", SOLO_ON, "Solo (while the mixer is open)")
	ms.add_child(sb)
	var s := {"bus": StringName(b), "meter": meter, "slider": sl, "value": val, "vol": vol, "m": mb, "s": sb, "name": name, "col": col, "peak": pk}
	_strips.append(s)
	sl.value_changed.connect(func(x):
		val.text = "trim %+.1f" % x
		if not _setting:
			set_level(&"bus", StringName(b), x))
	mb.toggled.connect(func(_on): _apply_mutes())
	sb.toggled.connect(func(on):
		if on:
			_solo[StringName(b)] = true
		else:
			_solo.erase(StringName(b))
		_apply_mutes())


## A toggle that lights up in `lit` when on (M amber, S cyan).
func _lamp_button(text: String, lit: Color, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(26, 0)
	var on := StyleBoxFlat.new()
	on.bg_color = lit
	on.set_corner_radius_all(3)
	on.set_content_margin_all(3)
	var on_hover := on.duplicate() as StyleBoxFlat
	on_hover.bg_color = lit.lightened(0.15)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on_hover)
	var ink := Color(0.08, 0.08, 0.09)
	b.add_theme_color_override("font_pressed_color", ink)
	b.add_theme_color_override("font_hover_pressed_color", ink)
	return b


## The 0 dB notch on a trim fader (both sides of its track).
func _draw_unity(sl: VSlider) -> void:
	var gh := float(sl.get_theme_icon("grabber").get_height())
	var ratio := (0.0 - sl.min_value) / (sl.max_value - sl.min_value)
	var y := (1.0 - ratio) * (sl.size.y - gh) + gh * 0.5
	var cx := sl.size.x * 0.5
	var c := Color(1, 1, 1, 0.45)
	sl.draw_line(Vector2(cx - 11, y), Vector2(cx - 4, y), c, 1.0)
	sl.draw_line(Vector2(cx + 4, y), Vector2(cx + 11, y), c, 1.0)


func _build_levels() -> void:
	var v := VBoxContainer.new()
	v.name = "Levels"
	_tabs.add_child(v)
	_level_filter = LineEdit.new()
	_level_filter.placeholder_text = "Filter levels (section or name)…"
	_level_filter.clear_button_enabled = true
	_level_filter.text_changed.connect(func(_s): _fill_levels())
	v.add_child(_level_filter)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_level_box = VBoxContainer.new()
	_level_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_level_box)


func _build_sounds() -> void:
	var v := VBoxContainer.new()
	v.name = "Sounds"
	_tabs.add_child(v)
	_sound_filter = LineEdit.new()
	_sound_filter.placeholder_text = "Filter sounds by name…  (a trim is added to every play of that sound)"
	_sound_filter.clear_button_enabled = true
	_sound_filter.text_changed.connect(func(_s): _fill_sounds())
	v.add_child(_sound_filter)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_sound_box = VBoxContainer.new()
	sc.add_child(_sound_box)


func _build_playing() -> void:
	var h := HBoxContainer.new()
	h.name = "Playing"
	_tabs.add_child(h)
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(lv)
	_play_head = Label.new()
	_play_head.add_theme_color_override("font_color", DIM)
	lv.add_child(_play_head)
	_play_tree = Tree.new()
	_play_tree.columns = 5
	_play_tree.column_titles_visible = true
	for c in 5:
		_play_tree.set_column_title(c, ["Sound", "Bus", "dB", "Distance", "Occluded"][c])
		_play_tree.set_column_expand(c, c == 0)
		if c > 0:
			_play_tree.set_column_custom_minimum_width(c, 80)
	_play_tree.hide_root = true
	_play_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_play_tree.item_selected.connect(func():
		var it := _play_tree.get_selected()
		if it:
			selected_player = it.get_metadata(0)
			_show_player())
	lv.add_child(_play_tree)
	var rv := VBoxContainer.new()
	rv.custom_minimum_size.x = 430
	h.add_child(rv)
	_play_info = Label.new()
	_play_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_play_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_play_info)
	_falloff = Control.new()
	_falloff.custom_minimum_size.y = 44
	_falloff.tooltip_text = "Full level within its unit size (green), fading to its max distance, silent past it; ▼ is you"
	_falloff.mouse_filter = Control.MOUSE_FILTER_PASS
	_falloff.visible = false
	_falloff.draw.connect(_draw_falloff)
	rv.add_child(_falloff)
	var bb := HBoxContainer.new()
	rv.add_child(bb)
	bb.add_child(_flat("Trim this sound", func(): if selected_player: show_sound(sound_name(selected_player))))
	bb.add_child(_flat("Inspect its node", func():
		if selected_player == null:
			return
		var p := selected_player
		close()
		var li := LiveInspector.instance()
		if li:
			li.open()
			li.select(p)))


# ------------------------------------------------------------------ widgets

## A bus meter: peak (light) and RMS (solid) bars, green / yellow / red, a
## held peak line, a 0 dB notch and a clip lamp (latched; click clears it).
class BusMeter extends Control:
	const LO := -60.0
	const HI := 6.0
	const LAMP := 5.0
	var peak_db := -200.0
	var rms_db := -200.0
	var hold_db := -200.0
	var power := 0.0      # RMS: smoothed mean square (the mixer keeps it)
	var clipped := false
	var _hold_t := 0.0

	static func color_at(db: float) -> Color:
		if db > 0.0:
			return Color(1.0, 0.25, 0.2)
		if db > -12.0:
			return Color(1.0, 0.85, 0.25)
		return Color(0.35, 0.9, 0.4)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				clipped = false
				hold_db = -200.0
				queue_redraw())

	func reset() -> void:
		peak_db = -200.0
		rms_db = -200.0
		hold_db = -200.0
		power = 0.0
		clipped = false
		queue_redraw()

	func set_levels(peak: float, rms: float, delta: float) -> void:
		# peaks fall at ~24 dB/s between frames, like a console's ballistics
		peak_db = maxf(peak, peak_db - 24.0 * delta)
		rms_db = rms
		_hold_t -= delta
		if peak >= hold_db or _hold_t <= 0.0:
			hold_db = peak
			_hold_t = PEAK_HOLD
		if peak > 0.0:
			clipped = true
		queue_redraw()

	func _y(db: float) -> float:
		var h := size.y - LAMP - 2.0
		return LAMP + 2.0 + h * (1.0 - clampf((db - LO) / (HI - LO), 0.0, 1.0))

	## A bar from the floor to `db`, coloured by zone.
	func _bar(db: float, x: float, w: float, a: float) -> void:
		if db <= LO:
			return
		var bottom := size.y
		for z in [[LO, -12.0], [-12.0, 0.0], [0.0, HI]]:
			if db <= z[0]:
				break
			var top := _y(minf(db, z[1]))
			var from := _y(z[0])
			var c := color_at((z[0] + z[1]) * 0.5)
			c.a = a
			draw_rect(Rect2(x, top, w, minf(from, bottom) - top), c)

	func _draw() -> void:
		draw_rect(Rect2(0, LAMP + 2.0, size.x, size.y - LAMP - 2.0), Color(0.06, 0.06, 0.07))
		_bar(peak_db, 0.0, size.x, 0.35)
		_bar(rms_db, 2.0, size.x - 4.0, 1.0)
		if hold_db > LO:
			var hc := color_at(hold_db)
			draw_line(Vector2(0, _y(hold_db)), Vector2(size.x, _y(hold_db)), hc, 2.0)
		var z := _y(0.0)
		draw_line(Vector2(-3, z), Vector2(size.x + 3, z), Color(1, 1, 1, 0.55), 1.0)
		draw_rect(Rect2(0, 0, size.x, LAMP), Color(1.0, 0.2, 0.15) if clipped else Color(0.2, 0.08, 0.08))


## A level in dB: − and + (STEP_DB; Shift: 0.1), a typed number, the wheel.
## Like a SpinBox (value, value_changed), without its cramped arrows.
class DbField extends HBoxContainer:
	signal value_changed(v: float)
	var value := 0.0:
		set(v):
			value = snappedf(v, 0.1)
			if _edit:
				_edit.text = "%+.1f dB" % value
	var _edit: LineEdit

	func _init() -> void:
		add_theme_constant_override("separation", 0)
		var minus := _step_button("−", -1.0)
		add_child(minus)
		_edit = LineEdit.new()
		_edit.custom_minimum_size.x = 76
		_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_edit.select_all_on_focus = true
		_edit.tooltip_text = "Type a level (dB), or the mouse wheel over it"
		_edit.text_submitted.connect(func(_t): _take())
		_edit.focus_exited.connect(_take)
		_edit.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				_step(1.0 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
				_edit.accept_event())
		add_child(_edit)
		add_child(_step_button("+", 1.0))
		value = value

	func _step_button(t: String, dir: float) -> Button:
		var b := Button.new()
		b.text = t
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(24, 0)
		b.tooltip_text = "%s0.5 dB (Shift: 0.1)" % ("+" if dir > 0 else "−")
		b.pressed.connect(func(): _step(dir))
		return b

	func _step(dir: float) -> void:
		set_value(value + dir * (0.1 if Input.is_key_pressed(KEY_SHIFT) else STEP_DB))

	func _take() -> void:
		var t := _edit.text.to_lower().replace("db", "").replace("−", "-").strip_edges()
		if t.is_valid_float():
			set_value(float(t))
		else:
			value = value

	## Sets it as if by hand (emits value_changed).
	func set_value(v: float) -> void:
		var was := value
		value = v
		if not is_equal_approx(was, value):
			value_changed.emit(value)
