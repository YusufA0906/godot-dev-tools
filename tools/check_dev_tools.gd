extends SceneTree
## The dev tools add-on in a plain project (no game around it):
##   godot --headless --path . --script res://tools/check_dev_tools.gd

var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	create_timer(60).timeout.connect(func(): print("RESULT FAIL (timeout)"); quit(1))
	root.add_child((load("res://main.tscn") as PackedScene).instantiate())
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var md5 := FileAccess.get_md5("res://main.tscn")
	await _frames(3)
	var li := LiveInspector.instance()
	var mx := AudioMixerPanel.instance()
	ok(root.has_node("DevTools") and li != null and mx != null, "the DevTools autoload made the inspector and the mixer")
	ok(not ClassDB.class_exists("GameSettings") and not ResourceLoader.exists("res://scenes"), "(a plain project: no game classes or folders)")
	var key := InputEventKey.new()
	key.keycode = KEY_F11
	key.pressed = true
	Input.parse_input_event(key)
	await _frames(2)
	ok(LiveInspector.is_open and DevToolsHooks.is_open() and bool(Engine.get_meta(&"dev_tools_open")), "F11 opens the inspector; dev_tools_open is set")
	var box := root.get_node("Main/Box") as Node3D
	var n := li.pick_at(root.get_visible_rect().size * 0.5)
	ok(n == box or (n and box.is_ancestor_of(n)), "clicking the middle picks the box (%s)" % [n])
	li.select(box)
	li.edit(box, "position", Vector3(0.5, 1, 0))
	var plan := InspectorSaver.plan(li.changes.values())
	ok(plan.size() == 1 and plan[0]["error"] == "" and plan[0]["file"] == "res://main.tscn" and plan[0]["diff"] == PackedStringArray(["- transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 0)", "+ transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0.5, 1, 0)"]),
		"Save changes the box's transform line, nothing else %s" % [plan[0]["diff"] if plan.size() else []])
	li.revert_all()
	li.close()
	ok(not DevToolsHooks.is_open(), "closing clears dev_tools_open")
	# --- the mixer with no hooks and no levels file
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(22050 * 2)
	for i in 22050:
		data.encode_s16(i * 2, int(sin(i * 0.1) * 8000.0))
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = 22050
	var p := AudioStreamPlayer3D.new()
	p.stream = w
	p.set_meta(&"sfx_name", "beep")
	p.position = Vector3(0, 1, -2)
	root.get_node("Main").add_child(p)
	p.play()
	key.shift_pressed = true
	Input.parse_input_event(key)
	await _frames(3)
	ok(AudioMixerPanel.is_open, "Shift+F11 opens the mixer")
	ok(not FileAccess.file_exists(SoundLevels.FILE) and SoundLevels.get_or(&"bus", &"Master", 0.0) == 0.0, "no levels file: levels read 0 dB")
	mx._gather()
	var found := mx.playing.filter(func(e): return e["node"] == p)
	ok(found.size() == 1 and found[0]["name"] == "beep" and absf(found[0]["dist"] - 6.0) < 0.1, "Playing lists the sound by its sfx_name, 6 m off")
	ok(mx._strips.size() == AudioServer.bus_count, "a strip per bus (%d)" % mx._strips.size())
	mx._fill_sounds()
	ok(mx._sound_rows.size() == 1 and mx._sound_rows[0]["key"] == &"beep", "Sounds lists what played when the game gives no sound bank")
	mx.file = "user://check_levels.cfg"
	DirAccess.remove_absolute(mx.file)
	mx.set_level(&"bus", &"Master", 1.5)
	mx.set_level(&"sound", &"beep", -3.0)
	ok(mx.save_write(), "Save makes a levels file")
	var cf := ConfigFile.new()
	ok(cf.load(mx.file) == OK and cf.get_value("bus", "Master") == 1.5 and cf.get_value("sound", "beep") == -3.0, "it reads back ([bus] Master 1.5, [sound] beep -3)")
	mx.revert_all()
	mx.close()
	ok(FileAccess.get_md5("res://main.tscn") == md5, "main.tscn not written")
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
