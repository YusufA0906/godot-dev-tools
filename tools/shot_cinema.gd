extends SceneTree
## A picture of the Cinema add-on's sequencer in this plain project, windowed:
##   godot --path . --script res://tools/shot_cinema.gd -- <out_dir>

var out := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	root.size = Vector2i(1600, 900)
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_run.call_deferred()


func _run() -> void:
	for i in 5:
		await process_frame
	var cin: Node = root.get_node("Cinema")
	cin.toggle()
	var ed: CinemaEditor = cin.editor
	var d: CinemaDirector = cin.director
	d.load_sequence("res://cinematics/demo_orbit.tres")
	ed.pick_shot(0)
	ed.seek(2.0)
	# a step back from the shot, so the 3D path shows
	d.camera().global_transform = Transform3D(Basis.looking_at(Vector3(-6, -5, -9)), Vector3(6, 6, 10))
	ed.show_path = true
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join("demo_cinema.png"))
	print("SHOT ", out.path_join("demo_cinema.png"))
	quit()
