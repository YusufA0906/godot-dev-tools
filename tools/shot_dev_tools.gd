extends SceneTree
## Pictures of the add-on in this plain project, windowed:
##   godot --path . --script res://tools/shot_dev_tools.gd -- <out_dir>

var out := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://main.tscn") as PackedScene).instantiate())
	_run.call_deferred()


func _save(nm: String) -> void:
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(nm))
	print("SHOT ", out.path_join(nm))


func _run() -> void:
	for i in 5:
		await process_frame
	var li := LiveInspector.instance()
	li.open()
	li.select(root.get_node("Main/Box"))
	await _save("demo_inspector.png")
	li.close()
	var p := AudioStreamPlayer3D.new()
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(44100)
	for i in 22050:
		data.encode_s16(i * 2, int(sin(i * 0.12) * 6000.0))
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = 22050
	p.stream = w
	p.max_distance = 3.0
	p.set_meta(&"sfx_name", "hum")
	p.position = Vector3(-1.5, 1.6, -0.5)
	root.get_node("Main").add_child(p)
	p.play()
	var mx := AudioMixerPanel.instance()
	mx.open()
	mx._tabs.current_tab = 3
	mx._gather()
	mx.select_player(p)
	await _save("demo_mixer.png")
	mx.close()
	quit()
