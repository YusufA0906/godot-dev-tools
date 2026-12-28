class_name InspectorSaver
## Where a live edit can be saved, and saving it (docs/engineering/live_inspector.md#saving).
## Only the inspector's own edits go into a file, as text: each edited
## property's line in its [node] / [sub_resource] / [resource] section is
## replaced (or added); nothing else in the file changes (Godot's own saver
## would rewrite ids, defaults and float digits all over a hand-made file).
## The new text is loaded back and every edited value checked before it's
## offered. Values the game changed while running never leak into files.
##   target_of(obj)    {file, path, kind ("scene" / "resource" / ""), why}
##   settings_from(n)  the resource files a node or its parents take settings from
##   plan(changes)     per file: {file, text, old, diff, error}; nothing written
##   write(plan)       writes the files a plan made, then refreshes the cache
## A change is {obj, prop, value}.

const TMP_DIR := "user://inspector_tmp"


## Where an object's properties live in a file.
##  - a node placed in a saved scene: that scene (`path` = the node's path in it)
##  - the root of a scene made by code: its own scene file (path ".")
##  - a resource with its own file, or one built into a .tres / .tscn
##  - anything else was made at run time: kind "" and why says by what.
static func target_of(obj: Object) -> Dictionary:
	if obj is Node:
		var n := obj as Node
		if n.owner and n.owner.scene_file_path != "":
			return {"file": n.owner.scene_file_path, "path": str(n.owner.get_path_to(n)), "kind": "scene", "why": ""}
		if n.scene_file_path != "":
			return {"file": n.scene_file_path, "path": ".", "kind": "scene", "why": ""}
		return {"file": "", "path": "", "kind": "", "why": "made at run time" + _made_by(n)}
	if obj is Resource:
		var r := obj as Resource
		var p := r.resource_path
		if p == "":
			return {"file": "", "path": "", "kind": "", "why": "made at run time (or a copy of a file's resource)"}
		if p.contains("::"):
			return {"file": p.get_slice("::", 0), "path": "::" + p.get_slice("::", 1), "kind": "resource", "why": ""}
		return {"file": p, "path": "", "kind": "resource", "why": ""}
	return {"file": "", "path": "", "kind": "", "why": "not a node or resource"}


static func _made_by(n: Node) -> String:
	var p := n.get_parent()
	while p:
		var s := p.get_script() as Script
		if s and s.resource_path != "":
			return " by %s (%s)" % [s.resource_path.get_file(), p.name]
		p = p.get_parent()
	return ""


## The resource files a node and its parents use (planet presets, biomes,
## weather sets…): where to change what a node made at run time looks like.
static func settings_from(n: Node, limit := 12) -> Array[Resource]:
	var out: Array[Resource] = []
	var seen := {}
	var at := n
	while at and out.size() < limit:
		for p in at.get_property_list():
			if p["type"] != TYPE_OBJECT or not (p["usage"] & PROPERTY_USAGE_STORAGE):
				continue
			var v = at.get(p["name"])
			if v is Resource and not v is Script and not v is PackedScene:
				var path: String = (v as Resource).resource_path
				if path != "" and not path.contains("::") and not seen.has(path):
					seen[path] = true
					out.append(v)
		at = at.get_parent()
	return out


## What saving these changes would write: one entry per file, with the new
## text, the old text and the changed lines. Writes only to user://.
static func plan(changes: Array) -> Array[Dictionary]:
	var by_file := {}
	var out: Array[Dictionary] = []
	for c in changes:
		var t := target_of(c["obj"])
		if t["kind"] == "":
			out.append({"file": "", "error": "%s.%s can't be saved: %s" % [_label(c["obj"]), c["prop"], t["why"]]})
			continue
		if not by_file.has(t["file"]):
			by_file[t["file"]] = []
		by_file[t["file"]].append({"t": t, "c": c})
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	var i := 0
	for file in by_file:
		i += 1
		var e := _plan_file(file, by_file[file], "%s/%d.%s" % [TMP_DIR, i, file.get_extension()])
		out.append(e)
	return out


## Node3D properties stored in its `transform` line.
const TRANSFORM_PARTS := ["position", "rotation", "rotation_degrees", "scale", "quaternion", "basis", "transform"]


static func _plan_file(file: String, items: Array, tmp: String) -> Dictionary:
	var old := FileAccess.get_file_as_string(file)
	var e := {"file": file, "error": "", "text": "", "old": old, "diff": PackedStringArray()}
	if old == "":
		e["error"] = "can't read %s" % file
		return e
	var text := old
	# A 3D node's position, rotation and scale are kept in its `transform`
	# line: those edits are made on a fresh copy of the scene's node and
	# written as its transform (one line, as Godot writes it).
	var fresh: Node = null
	for it in items:
		var t: Dictionary = it["t"]
		var c: Dictionary = it["c"]
		var prop: String = c["prop"]
		var value = c["value"]
		if c["obj"] is Node3D and TRANSFORM_PARTS.has(prop) and file.get_extension() == "tscn":
			if fresh == null:
				var ps := ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
				fresh = ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) if ps else null
			var n := fresh.get_node_or_null(NodePath(t["path"])) as Node3D if fresh else null
			if n == null:
				e["error"] = "%s isn't in %s (made at run time, or inside another scene)" % [t["path"], file]
				break
			n.set(prop, value)
			prop = "transform"
			value = n.transform
		var vt := value_text(value)
		if vt == "":
			e["error"] = "%s: a %s can't be written here (set it in the Godot editor)" % [c["prop"], type_string(typeof(c["value"]))]
			break
		var section := section_of(t["path"], file.get_extension() == "tscn")
		var out := set_line(text, section, prop, vt)
		if out == "":
			e["error"] = "%s isn't in %s (made at run time, or inside another scene)" % [t["path"] if t["path"] != "" else "its [resource]", file]
			break
		text = out
	if fresh:
		fresh.free()
	if e["error"] != "":
		return e
	# Read it back: every edited value must come out of the new text as set.
	# (the copy without the file's uid, so it doesn't pose as the file)
	var first := text.get_slice("\n", 0)
	var uid_at := first.find(" uid=\"")
	var copy := text
	if uid_at != -1:
		copy = first.substr(0, uid_at) + first.substr(first.find("\"", uid_at + 6) + 1) + text.substr(first.length())
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(copy)
	f.close()
	var back: Resource = ResourceLoader.load(tmp, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	var inst: Node = null
	var roots: Array = [back]
	if back is PackedScene:
		inst = (back as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		roots = [inst]
	for it in items:
		var t: Dictionary = it["t"]
		var c: Dictionary = it["c"]
		var target: Object = null
		if back == null:
			break
		if t["path"].begins_with("::"):
			target = _find_sub(roots, t["path"].trim_prefix("::"))
		elif inst:
			target = inst.get_node_or_null(NodePath(t["path"]))
		else:
			target = back
		if target == null or not same(target.get(c["prop"]), c["value"]):
			e["error"] = "%s: the edited file doesn't read back as set (not written)" % c["prop"]
			break
	if back == null:
		e["error"] = "the edited %s doesn't load (not written)" % file
	if inst:
		inst.free()
	if e["error"] == "":
		e["text"] = text
		e["diff"] = diff(old, text)
	return e


## How a value is written in a .tscn / .tres ("" if it can't be: objects).
static func value_text(v) -> String:
	if v == null:
		return "null"
	if typeof(v) == TYPE_OBJECT:
		return ""
	return var_to_str(v)


static func same(a, b) -> bool:
	if typeof(a) in [TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION] and typeof(a) == typeof(b):
		return a.is_equal_approx(b) if typeof(a) != TYPE_FLOAT else is_equal_approx(a, b)
	return typeof(a) == typeof(b) and a == b


## Which [section] holds a target: a node by its path in the scene, a
## built-in resource by id ("::id"), else the file's own [resource].
static func section_of(path: String, scene: bool) -> Dictionary:
	if path.begins_with("::"):
		return {"kind": "sub_resource", "id": path.trim_prefix("::")}
	if not scene:
		return {"kind": "resource"}
	if path == "." or path == "":
		return {"kind": "node", "name": "", "parent": ""}
	var parts := path.split("/")
	var parent := "." if parts.size() == 1 else "/".join(parts.slice(0, parts.size() - 1))
	return {"kind": "node", "name": parts[-1], "parent": parent}


static func _attr(header: String, key: String) -> String:
	var at := header.find(" %s=\"" % key)
	if at == -1:
		return ""
	var from := at + key.length() + 3
	return header.substr(from, header.find("\"", from) - from)


static func _is_section(header: String, sec: Dictionary) -> bool:
	match sec["kind"]:
		"resource":
			return header.begins_with("[resource]")
		"sub_resource":
			return header.begins_with("[sub_resource ") and _attr(header, "id") == sec["id"]
		"node":
			if not header.begins_with("[node "):
				return false
			if sec["name"] == "":
				return _attr(header, "parent") == "" and not header.contains(" parent=")
			return _attr(header, "name") == sec["name"] and _attr(header, "parent") == sec["parent"]
	return false


## The file's text with `prop = value` set in one section: the property's
## line (and the lines its value runs on) replaced, or a line added at the
## section's end. "" if the section isn't there. Nothing else changes.
static func set_line(text: String, sec: Dictionary, prop: String, value: String) -> String:
	var lines := text.split("\n")
	var start := -1
	for i in lines.size():
		if lines[i].begins_with("[") and _is_section(lines[i], sec):
			start = i
			break
	if start == -1:
		if sec["kind"] == "node" and sec["name"] != "":
			# A node from an instanced or inherited scene that this file
			# doesn't override yet: an override section, as Godot writes it.
			var t := text.rstrip("\r\n")
			var nl := "\r\n" if text.contains("\r\n") else "\n"
			return t + nl + nl + "[node name=\"%s\" parent=\"%s\"]%s%s%s" % [sec["name"], sec["parent"], nl, key_line(prop, value), nl]
		return ""
	var end := lines.size()
	for i in range(start + 1, lines.size()):
		if lines[i].begins_with("["):
			end = i
			break
	var cr := "\r" if lines[start].ends_with("\r") else ""
	var key := prop + " = "
	for i in range(start + 1, end):
		if lines[i].begins_with(key):
			var j := i + 1
			while j < end and not _starts_property(lines[j]) and lines[j].strip_edges() != "":
				j += 1
			var head := lines.slice(0, i)
			var tail := lines.slice(j)
			head.append(key + value + cr)
			head.append_array(tail)
			return "\n".join(head)
	# Not there yet: after the section's last line (before its blank lines).
	var at := end
	while at > start + 1 and lines[at - 1].strip_edges() == "":
		at -= 1
	lines.insert(at, key + value + cr)
	return "\n".join(lines)


static func key_line(prop: String, value: String) -> String:
	return prop + " = " + value


static func _starts_property(l: String) -> bool:
	if l.begins_with("["):
		return true
	var eq := l.find(" = ")
	if eq <= 0:
		return false
	var name := l.substr(0, eq)
	return not name.begins_with("\"") and not name.contains(" ") and not name.begins_with("\t")


## A resource built into a file, by its id there (the part after "::").
static func _find_sub(roots: Array, id: String) -> Resource:
	var stack: Array = roots.duplicate()
	var seen := {}
	while not stack.is_empty():
		var o = stack.pop_back()
		if o == null or seen.has(o.get_instance_id()):
			continue
		seen[o.get_instance_id()] = true
		if o is Resource and (o as Resource).resource_scene_unique_id == id and not o is PackedScene:
			return o
		if o is Node:
			for ch in (o as Node).get_children():
				stack.append(ch)
		for p in o.get_property_list():
			if not (p["usage"] & PROPERTY_USAGE_STORAGE):
				continue
			var v = o.get(p["name"])
			if v is Resource and not v is Script:
				stack.append(v)
			elif v is Array:
				for x in v:
					if x is Resource:
						stack.append(x)
			elif v is Dictionary:
				for x in v.values():
					if x is Resource:
						stack.append(x)
	return null


## Lines removed (-) and added (+).
static func diff(old: String, new: String) -> PackedStringArray:
	var a := old.replace("\r", "").split("\n")
	var b := new.replace("\r", "").split("\n")
	if a.size() > 0:
		a.remove_at(0)
	if b.size() > 0:
		b.remove_at(0)
	var count := {}
	for l in a:
		count[l] = count.get(l, 0) + 1
	var added := PackedStringArray()
	for l in b:
		if count.get(l, 0) > 0:
			count[l] -= 1
		else:
			added.append("+ " + l)
	var removed := PackedStringArray()
	for l in count:
		for k in count[l]:
			if l.strip_edges() != "":
				removed.append("- " + l)
	removed.append_array(added)
	return removed


## Writes what plan() made (entries with errors are skipped): the previewed
## text itself. Then the game's copy of each file takes the file's values (in
## place), so things made from it later get them too. Returns the files written.
static func write(p: Array) -> PackedStringArray:
	var done := PackedStringArray()
	for e in p:
		if e["error"] != "" or e["text"] == "":
			continue
		var f := FileAccess.open(e["file"], FileAccess.WRITE)
		if f == null:
			continue
		f.store_string(e["text"])
		f.close()
		done.append(e["file"])
		if ResourceLoader.has_cached(e["file"]):
			ResourceLoader.load(e["file"], "", ResourceLoader.CACHE_MODE_REPLACE)
	return done


static func _label(o: Object) -> String:
	if o is Node:
		return str((o as Node).name)
	if o is Resource:
		var r := o as Resource
		return r.resource_path.get_file() if r.resource_path != "" else r.get_class()
	return o.get_class()
