extends SceneTree
## Pictures of Frame Budget, Bug Report, Asset Audit and Test Runner in this
## plain project, windowed, for the showcase page:
##   godot --path . --script res://tools/shot_more.gd -- <out_dir> <which>
## which: budget | bug | audit | checks

const BUDGET := """[frame]
label="Frame (120 fps)"
budget=8.3
source="frame"

[cpu_process]
label="Scripts: _process"
budget=3.0
source="process"

[cpu_physics]
label="Scripts: _physics_process"
budget=1.5
source="physics"

[gpu]
label="GPU total"
budget=4.0
source="gpu_total"

[ai]
label="AI"
budget=1.0

[pathfinding]
label="Pathfinding"
budget=0.8

[audio]
label="Audio"
budget=0.5
"""

## Stands in for a game's systems: busy loops between markers, so the bars
## have something to show (Pathfinding goes over its budget, Audio is close).
const WORK := """extends Node
func _spin(ms: float) -> void:
	var t := Time.get_ticks_usec() + int(ms * 1000.0)
	while Time.get_ticks_usec() < t:
		pass
func _process(_d: float) -> void:
	FrameBudget.begin(&"ai"); _spin(0.55 + randf() * 0.1); FrameBudget.end(&"ai")
	FrameBudget.begin(&"pathfinding"); _spin(1.0 + randf() * 0.2); FrameBudget.end(&"pathfinding")
	FrameBudget.begin(&"audio"); _spin(0.42); FrameBudget.end(&"audio")
"""

var out := "user://"
var which := "budget"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	if args.size() > 1:
		which = args[1]
	root.size = Vector2i(1600, 900)
	if which in ["budget", "bug"]:
		var main := (load("res://main.tscn") as PackedScene).instantiate()
		root.add_child(main)
		current_scene = main
	_run.call_deferred()


func _save(nm: String, frames := 10) -> void:
	for i in frames:
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(nm))
	print("SHOT ", out.path_join(nm))


func _dock_backdrop() -> void:
	var bg := Panel.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.14, 0.17)
	bg.add_theme_stylebox_override("panel", sb)
	root.add_child(bg)


func _dock(script_path: String) -> Control:
	_dock_backdrop()
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	root.add_child(m)
	var d: Control = (load(script_path) as Script).new()
	m.add_child(d)
	return d


func _run() -> void:
	for i in 5:
		await process_frame
	match which:
		"budget": await _budget()
		"bug": await _bug()
		"audit": await _audit()
		"checks": await _checks()
	quit()


func _budget() -> void:
	var f := FileAccess.open("user://shot_budget.cfg", FileAccess.WRITE)
	f.store_string(BUDGET)
	f.close()
	ProjectSettings.set_setting("frame_budget/budget_file", "user://shot_budget.cfg")
	var s := GDScript.new()
	s.source_code = WORK
	s.reload()
	var w := Node.new()
	w.set_script(s)
	root.add_child(w)
	var fb := root.get_node("BudgetOverlay")
	fb.show_overlay(true)
	await _save("demo_frame_budget.png", 240)


func _bug() -> void:
	var br := root.get_node("BugReport")
	for note in ["Box clips into the floor after a hard landing", "Shadow flickers when the camera orbits fast"]:
		await br.report(note)
		await create_timer(1.1).timeout
	br.open()
	for i in 20:
		await process_frame
	br._note.text = "Camera jitters for a frame when the orbit loops back to the start"
	br._note.set_caret_column(br._note.text.length())
	await _save("demo_bug_report.png")
	br.show_list(true)
	await _save("demo_bug_report_list.png")


func _audit() -> void:
	# A small staged folder with problems to find (deleted afterwards): a
	# level pointing at a deleted texture and a missing sound, a 2100 px
	# texture, two copies of one image, a file nothing uses, and a licences
	# file that covers only some of it.
	const D := "res://levels"
	for sub in ["", "/textures", "/sounds"]:
		DirAccess.make_dir_recursive_absolute(D + sub)
	var big := Image.create(2100, 2100, false, Image.FORMAT_RGBA8)
	big.fill(Color(0.4, 0.3, 0.2))
	big.save_png(D + "/textures/bark.png")
	var leaf := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	leaf.fill(Color(0.2, 0.5, 0.2))
	leaf.save_png(D + "/textures/leaves.png")
	leaf.save_png(D + "/textures/leaves_old.png")
	for t in ["bark", "leaves", "leaves_old"]:
		_write(D + "/textures/%s.png.import" % t, '[remap]\nimporter="texture"\n[params]\ncompress/mode=0\nmipmaps/generate=false\nprocess/size_limit=0\n')
	_write(D + "/sounds/wind_unused.ogg", "x")
	_write(D + "/forest.tscn", ('[gd_scene format=3]\n\n[ext_resource type="Texture2D" path="{d}/textures/bark.png" id="1"]\n'
		+ '[ext_resource type="Texture2D" path="{d}/textures/leaves.png" id="2"]\n[ext_resource type="Texture2D" path="{d}/textures/rock.png" id="3"]\n'
		+ '[ext_resource type="AudioStream" path="{d}/sounds/footstep.wav" id="4"]\n\n[node name="Forest" type="Node3D"]\n').format({"d": D}))
	var lic := ConfigFile.new()
	lic.set_value(D + "/textures/", "licence", "CC0")
	lic.set_value(D + "/textures/", "source", "Texture pack")
	lic.save(D + "/licences.cfg")
	root.size = Vector2i(1600, 300)
	var d := _dock("res://addons/asset_audit/audit_dock.gd")
	await process_frame
	d.report = AssetAudit.scan({"dir": D, "skip": PackedStringArray(), "roots": PackedStringArray([D + "/forest.tscn"]),
		"dev_roots": PackedStringArray(), "licences": D + "/licences.cfg"})
	d._fill()
	var it: TreeItem = d._problems.get_root()
	while it:
		it.collapsed = false
		it = it.get_next_in_tree()
	d._tabs.current_tab = 0
	await _save("demo_asset_audit.png", 6)
	for sub in ["/textures", "/sounds", ""]:
		for f in DirAccess.get_files_at(D + sub):
			DirAccess.remove_absolute(D + sub + "/" + f)
	for sub in ["/textures", "/sounds", ""]:
		DirAccess.remove_absolute(D + sub)


func _write(p: String, t: String) -> void:
	FileAccess.open(p, FileAccess.WRITE).store_string(t)


func _checks() -> void:
	root.size = Vector2i(1600, 620)
	var d := _dock("res://addons/test_runner/test_runner_dock.gd")
	await process_frame
	d.run_shown()
	var t0 := Time.get_ticks_msec()
	while d.runner.busy() and Time.get_ticks_msec() - t0 < 240000:
		await create_timer(0.5).timeout
	for k in d._items:
		if str(k).contains("cinema"):
			d._tree.set_selected(d._items[k], 0)
			d._show_log(k)
	# The capture's own Godot processes would count as "other Godot
	# running" here; that note isn't about the checks.
	d._status.remove_meta(&"warn")
	d._status_line()
	await _save("demo_test_runner.png")
