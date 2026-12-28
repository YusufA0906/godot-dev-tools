@tool
extends VBoxContainer
## The Assets dock (bottom panel): Scan runs AssetAudit.scan(); tabs show the
## problems (broken references red, warnings amber), unused files,
## duplicates, licences (with Export credits), the reference viewer (what a
## file uses, what uses it, disk and VRAM) and the size map. Double-click a
## path to look it up; "Show in FileSystem" jumps there in the editor.
## No editor API: the plugin hands in selected_path / show_in_files.

const RED := Color(1.0, 0.45, 0.4)
const AMBER := Color(1.0, 0.75, 0.35)
const DIM := Color(0.62, 0.64, 0.68)

var report := {}
var selected_path := Callable() # () -> String: the FileSystem's selection
var show_in_files := Callable() # (path) -> void

var _status: Label
var _tabs: TabContainer
var _problems: Tree
var _unused: Tree
var _dups: Tree
var _lic: Tree
var _sizes: Tree
var _ref_path: LineEdit
var _ref: Tree
var _ref_info: Label


func _ready() -> void:
	custom_minimum_size = Vector2(0, 280)
	var bar := HBoxContainer.new()
	add_child(bar)
	var b := Button.new()
	b.text = "Scan"
	b.pressed.connect(scan)
	bar.add_child(b)
	var c := Button.new()
	c.text = "Export credits"
	c.tooltip_text = "Writes %s from the licences file" % AssetAudit.setting("credits_file", "res://CREDITS.txt")
	c.pressed.connect(func():
		if report.is_empty():
			scan()
		var p := AssetAudit.export_credits(report)
		_status.text = ("Wrote " + p) if p != "" else "Couldn't write the credits file")
	bar.add_child(c)
	_status = Label.new()
	_status.text = "Scan the project: broken references, unused files, duplicates, sizes, import rules, licences."
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	bar.add_child(_status)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)
	_problems = _tree("Problems", ["Problem", "File", "Detail"], [false, true, true])
	_unused = _tree("Unused", ["File", "Size"])
	_dups = _tree("Duplicates", ["Same content", "Size"])
	_lic = _tree("Licences", ["File / folder", "Licence", "Source", "Note"])
	var refs := VBoxContainer.new()
	refs.name = "References"
	_tabs.add_child(refs)
	var rb := HBoxContainer.new()
	refs.add_child(rb)
	_ref_path = LineEdit.new()
	_ref_path.placeholder_text = "res://path/to/file (or pick it in the FileSystem and press Selected)"
	_ref_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ref_path.text_submitted.connect(func(t): look_up(t))
	rb.add_child(_ref_path)
	var sel := Button.new()
	sel.text = "Selected"
	sel.pressed.connect(func(): look_up(selected_path.call() if selected_path.is_valid() else _ref_path.text))
	rb.add_child(sel)
	var go := Button.new()
	go.text = "Show in FileSystem"
	go.pressed.connect(func(): if show_in_files.is_valid() and _ref_path.text != "": show_in_files.call(_ref_path.text))
	rb.add_child(go)
	_ref_info = Label.new()
	refs.add_child(_ref_info)
	_ref = Tree.new()
	_ref.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ref.hide_root = true
	_ref.item_activated.connect(func(): _open(_ref))
	refs.add_child(_ref)
	_sizes = _tree("Size map", ["Folder", "Files", "Disk MB", "VRAM MB (textures)", ""])


func _tree(title: String, cols: Array, expand := []) -> Tree:
	var t := Tree.new()
	t.name = title
	t.columns = cols.size()
	t.column_titles_visible = true
	t.hide_root = true
	for i in cols.size():
		t.set_column_title(i, cols[i])
		t.set_column_expand(i, expand[i] if i < expand.size() else (i == 0 or (cols.size() > 2 and i == cols.size() - 1)))
		if i > 0 or not t.is_column_expanding(i):
			t.set_column_custom_minimum_width(i, 150)
	t.item_activated.connect(func(): _open(t))
	_tabs.add_child(t)
	return t


func _open(t: Tree) -> void:
	var it := t.get_selected()
	if it == null:
		return
	var p = it.get_metadata(0)
	if p is String and p.begins_with("res://") and FileAccess.file_exists(p):
		look_up(p)
	elif it.get_child_count() > 0:
		it.collapsed = not it.collapsed


static func mb(b: int) -> String:
	return "%.1f" % (b / 1048576.0)


func scan() -> void:
	report = AssetAudit.scan()
	_fill()


func _fill() -> void:
	var r := report
	var kinds := {}
	for w in r["warnings"]:
		kinds[w["kind"]] = kinds.get(w["kind"], 0) + 1
	_status.text = "%d files in %.1f s · %d broken · %s · %d unused (+%d dev only) · %d duplicate sets · %d without licence, %d unconfirmed" % [
		r["files"].size(), r["time_ms"] / 1000.0, r["errors"].size(), ", ".join(kinds.keys().filter(func(k): return not k in ["no licence", "unconfirmed"]).map(func(k): return "%d %s" % [kinds[k], k])),
		r["unused"].size(), r.get("dev_only", []).size(), r["dups"].size(), r["no_licence"].size(), r["unconfirmed"].size()]
	# problems, grouped by kind
	_problems.clear()
	var root := _problems.create_item()
	var groups := {}
	for e in r["errors"].map(func(x): return [x, true]) + r["warnings"].filter(func(w): return not w["kind"] in ["no licence", "unconfirmed"]).map(func(x): return [x, false]):
		var k: String = e[0]["kind"]
		if not groups.has(k):
			groups[k] = _problems.create_item(root)
			groups[k].set_custom_color(0, RED if e[1] else AMBER)
			groups[k].collapsed = not e[1]
		var it := _problems.create_item(groups[k])
		it.set_text(1, e[0]["path"])
		it.set_metadata(0, e[0]["path"])
		it.set_text(2, e[0]["detail"])
		it.set_tooltip_text(2, e[0]["detail"])
	for k in groups:
		groups[k].set_text(0, "%s (%d)" % [k, groups[k].get_child_count()])
	_tabs.set_tab_title(0, "Problems (%d)" % (r["errors"].size() + r["warnings"].size() - r["no_licence"].size() - r["unconfirmed"].size()))
	# unused, by folder; then the files only dev scenes and tools reach
	_unused.clear()
	root = _unused.create_item()
	for part in [["Nothing uses these", r["unused"], AMBER], ["Only tests, tools and dev scenes use these (they still ship)", r.get("dev_only", []), DIM]]:
		var g := _unused.create_item(root)
		g.set_custom_color(0, part[2])
		var dirs := {}
		var total := 0
		for f in part[1]:
			var d: String = f.get_base_dir()
			if not dirs.has(d):
				dirs[d] = _unused.create_item(g)
				dirs[d].collapsed = true
				dirs[d].set_metadata(1, 0)
			var it := _unused.create_item(dirs[d])
			it.set_text(0, f.get_file())
			it.set_metadata(0, f)
			it.set_text(1, mb(r["sizes"][f]) + " MB")
			dirs[d].set_metadata(1, int(dirs[d].get_metadata(1)) + int(r["sizes"][f]))
			total += int(r["sizes"][f])
		for d in dirs:
			dirs[d].set_text(0, "%s (%d)" % [d, dirs[d].get_child_count()])
			dirs[d].set_text(1, mb(dirs[d].get_metadata(1)) + " MB")
		g.set_text(0, "%s (%d)" % [part[0], part[1].size()])
		g.set_text(1, mb(total) + " MB")
	_tabs.set_tab_title(1, "Unused (%d)" % r["unused"].size())
	# duplicates
	_dups.clear()
	root = _dups.create_item()
	for set in r["dups"]:
		var g := _dups.create_item(root)
		g.set_text(0, "%d files the same: %s" % [set.size(), set[0].get_file()])
		g.set_text(1, mb(r["sizes"][set[0]]) + " MB each")
		for f in set:
			var it := _dups.create_item(g)
			it.set_text(0, f)
			it.set_metadata(0, f)
	_tabs.set_tab_title(2, "Duplicates (%d)" % r["dups"].size())
	# licences: the missing and unconfirmed first, then every entry
	_lic.clear()
	root = _lic.create_item()
	var lic := ConfigFile.new()
	lic.load(AssetAudit.setting("licences_file", "res://asset_licences.cfg"))
	for part in [["No licence", r["no_licence"], RED], ["Unconfirmed", r["unconfirmed"], AMBER]]:
		var g := _lic.create_item(root)
		g.set_text(0, "%s (%d)" % [part[0], part[1].size()])
		g.set_custom_color(0, part[2])
		g.collapsed = part[1].size() > 30
		var by := {}
		for f in part[1]:
			var e := AssetAudit.licence_for(f, lic)
			var k: String = e.get("_key", f.get_base_dir() + "/")
			if not by.has(k):
				by[k] = _lic.create_item(g)
				by[k].set_text(1, e.get("licence", "—"))
				by[k].set_text(2, e.get("source", ""))
				by[k].set_text(3, e.get("note", ""))
				by[k].set_tooltip_text(3, e.get("note", ""))
				by[k].collapsed = true
			var it := _lic.create_item(by[k])
			it.set_text(0, f)
			it.set_metadata(0, f)
		for k in by:
			by[k].set_text(0, "%s (%d)" % [k, by[k].get_child_count()])
	var all := _lic.create_item(root)
	all.set_text(0, "Every entry in %s (%d)" % [AssetAudit.setting("licences_file", "res://asset_licences.cfg"), lic.get_sections().size()])
	all.collapsed = true
	for s in lic.get_sections():
		var it := _lic.create_item(all)
		it.set_text(0, s)
		it.set_text(1, str(lic.get_value(s, "licence", "")))
		it.set_text(2, str(lic.get_value(s, "source", "")))
		it.set_text(3, str(lic.get_value(s, "note", "")))
	_tabs.set_tab_title(3, "Licences (%d to settle)" % (r["no_licence"].size() + r["unconfirmed"].size()))
	# the size map: top folders, each opens to its subfolders
	_sizes.clear()
	root = _sizes.create_item()
	var top := AssetAudit.size_map(r, 1)
	var most := maxi(top[0]["disk"], 1) if not top.is_empty() else 1
	var deeper := AssetAudit.size_map(r, 3)
	for m in top:
		var it := _size_row(root, m, most)
		it.collapsed = true
		for d in deeper:
			if d["dir"].begins_with(m["dir"] + "/"):
				_size_row(it, d, most)
	if not _ref_path.text.is_empty():
		look_up(_ref_path.text)


func _size_row(parent: TreeItem, m: Dictionary, most: int) -> TreeItem:
	var it := _sizes.create_item(parent)
	it.set_text(0, m["dir"])
	it.set_text(1, str(m["files"]))
	it.set_text(2, mb(m["disk"]))
	it.set_text(3, mb(m["vram"]) if m["vram"] > 0 else "")
	it.set_text(4, "█".repeat(maxi(int(30.0 * m["disk"] / most), 1 if m["disk"] > 0 else 0)))
	return it


## The reference viewer: what path uses, what uses it, its size and VRAM.
func look_up(path: String) -> void:
	if path == "":
		return
	if report.is_empty():
		scan()
	_ref_path.text = path
	_tabs.current_tab = 4
	_ref.clear()
	var root := _ref.create_item()
	var r := report
	var vram: int = r["vram"].get(path, 0)
	_ref_info.text = "%s · %s MB on disk%s%s" % [path.get_file(), mb(r["sizes"].get(path, 0)), (" · ~%s MB VRAM" % mb(vram)) if vram > 0 else "",
		" · UNUSED" if path in r["unused"] else (" · only tests / dev scenes use it" if path in r.get("dev_only", []) else (" · a root" if path in r["roots"] else ""))]
	for part in [["Uses", r["uses"].get(path, PackedStringArray())], ["Used by", r["used_by"].get(path, PackedStringArray())]]:
		var g := _ref.create_item(root)
		g.set_text(0, "%s (%d)" % [part[0], part[1].size()])
		for f in part[1]:
			var it := _ref.create_item(g)
			it.set_text(0, f)
			it.set_metadata(0, f)
