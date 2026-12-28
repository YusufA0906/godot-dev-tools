@tool
class_name AssetAudit
extends RefCounted
## The asset audit (like Unreal's Data Validation, Reference Viewer and Size
## Map): AssetAudit.scan() walks the project and returns a report:
##   errors    broken references: a scene's / resource's ext_resource, a
##             script's preload("..."), a shader's #include, a .gltf's uri
##             pointing at a file that isn't there
##   warnings  load("...") / other res:// strings that point nowhere, moved
##             files only found by uid, textures over the size cap, import
##             settings that break asset_rules.cfg, assets with no licence or
##             an "unconfirmed" one (asset_licences.cfg)
##   unused    files nothing reaches from the roots (main scene, autoloads,
##             enabled add-ons, project.godot, the roots setting)
##   dev_only  files only the dev_roots reach (tests, playgrounds): they ship
##             in an export but the game never loads them
##   dups      files with the same content
##   graph     uses / used_by for every file, disk size, VRAM estimate
## Uses are found in text: res:// and uid:// strings, class_name names, a
## .gltf's relative uris; binary resources through
## ResourceLoader.get_dependencies. Files loaded by a path built at run time
## look unused: list their folder in the roots setting ("res://audio/sfx/"
## = everything under it). No editor API: runs headless (tools/check_assets).

const TEXT_EXT := ["gd", "tscn", "tres", "gdshader", "gdshaderinc", "cfg", "json", "godot", "gltf", "import", "dlg", "txt", "md", "csv", "cs", "gdextension"]
## Never listed as unused: notes, folder markers, build leftovers.
const NOT_UNUSED := ["md", "txt", "gdignore", "gitkeep", "gitignore", "gdextension", "cfg", "uid", "pdb", "exp", "lib", "ilk"]
const TEXTURE_EXT := ["png", "jpg", "jpeg", "webp", "tga", "bmp", "exr", "hdr", "svg", "ktx", "dds"]
const CODE_EXT := ["gd", "gdshader", "gdshaderinc", "cs", "uid", "import", "cfg", "godot", "md", "txt", "json", "csv", "gdextension", "dll", "so", "dylib", "pdb", "exp", "lib", "py", "ps1", "sh", "bat"]
## Files every Godot project has or that the engine finds by itself.
const ALWAYS_USED := ["res://project.godot", "res://export_presets.cfg", "res://default_bus_layout.tres", "res://icon.svg"]

static var _res_re: RegEx
static var _uid_re: RegEx
static var _pre_re: RegEx
static var _load_re: RegEx
static var _ext_re: RegEx
static var _ext_uid_re: RegEx
static var _ext_path_re: RegEx
static var _inc_re: RegEx
static var _uri_re: RegEx


static func setting(key: String, default: Variant) -> Variant:
	return ProjectSettings.get_setting("asset_audit/" + key, default)


static func _init_re() -> void:
	if _res_re:
		return
	_res_re = RegEx.create_from_string("res://[^\"'\\s)\\]}>,;`|*]+")
	_uid_re = RegEx.create_from_string("uid://[a-z0-9]+")
	_pre_re = RegEx.create_from_string("preload\\(\\s*\"(res://[^\"]+)\"")
	_load_re = RegEx.create_from_string("(?<!pre)load\\(\\s*\"(res://[^\"]+\\.[a-z0-9]+)\"")
	_ext_re = RegEx.create_from_string("\\[ext_resource[^\\]\\n]*\\]")
	_ext_uid_re = RegEx.create_from_string("uid=\"(uid://[a-z0-9]+)\"")
	_ext_path_re = RegEx.create_from_string("path=\"(res://[^\"]+)\"")
	_inc_re = RegEx.create_from_string("#include\\s+\"([^\"]+)\"")
	_uri_re = RegEx.create_from_string("\"uri\"\\s*:\\s*\"([^\"]+)\"")


## Every file under dir (not .import / .uid), skipping skip patterns
## (globs on the path after res://) and folders holding a .gdignore.
static func files(dir := "res://", skip: PackedStringArray = []) -> PackedStringArray:
	var out := PackedStringArray()
	_walk(dir, skip, out)
	return out


static func _skipped(path: String, skip: PackedStringArray) -> bool:
	var rel := path.trim_prefix("res://").trim_suffix("/")
	for s in skip:
		if rel == s or rel.begins_with(s + "/") or rel.match(s):
			return true
	return false


static func _walk(dir: String, skip: PackedStringArray, out: PackedStringArray) -> void:
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		var p := dir.path_join(f)
		if not _skipped(p, skip):
			out.append(p)
	for d in DirAccess.get_directories_at(dir):
		if d.begins_with("."):
			continue
		var p := dir.path_join(d)
		if not _skipped(p, skip):
			_walk(p, skip, out)


static func _exists(p: String) -> bool:
	return FileAccess.file_exists(p) or DirAccess.dir_exists_absolute(p)


static func _clean(p: String) -> String:
	# strip a ::sub-resource or :line suffix and trailing punctuation
	var i := p.find("::")
	if i >= 0:
		p = p.left(i)
	return p.rstrip(".:")


## A string built at run time ("res://audio/%s.ogg", "res://a/" + name):
## not a reference that can be checked.
static func _dynamic(p: String) -> bool:
	return p.contains("%") or p.contains("{") or p.contains("$") or p.contains("<") or p.ends_with("_") or p.ends_with("-")


## What one file refers to: [[path, kind, line]], kind "strict" (must exist),
## "loose" (should) or "class". The "class" kind and uid:// are resolved here.
static func uses_of(path: String, classes: Dictionary, class_re: RegEx) -> Array:
	_init_re()
	var ext := path.get_extension().to_lower()
	var out: Array = []
	if ext in TEXT_EXT:
		var text := FileAccess.get_file_as_string(path)
		if text.length() > 8_000_000:
			return out
		if path == "res://project.godot": # the audit's own settings name folders without using them
			var a := text.find("\n[asset_audit]")
			if a >= 0:
				var b := text.find("\n[", a + 5)
				text = text.left(a) + (text.substr(b) if b >= 0 else "")
		var strict := {}
		if ext in ["tscn", "tres"]:
			for m in _ext_re.search_all(text):
				var pm := _ext_path_re.search(m.get_string())
				if pm == null:
					continue
				var target := pm.get_string(1)
				var um := _ext_uid_re.search(m.get_string())
				var uid := um.get_string(1) if um else ""
				if not _exists(target) and uid != "" and ResourceUID.has_id(ResourceUID.text_to_id(uid)):
					out.append([ResourceUID.get_id_path(ResourceUID.text_to_id(uid)), "moved", target])
				else:
					out.append([target, "strict", ""])
				strict[target] = true
		if ext == "gd":
			for m in _pre_re.search_all(text):
				var target := _clean(m.get_string(1))
				if not _dynamic(target):
					out.append([target, "strict", ""])
					strict[target] = true
			for m in _load_re.search_all(text):
				var target := _clean(m.get_string(1))
				if not _dynamic(target) and not strict.has(target):
					out.append([target, "load", ""])
					strict[target] = true
		if path.get_file() == "plugin.cfg":
			var cf := ConfigFile.new()
			if cf.parse(text) == OK and cf.has_section_key("plugin", "script"):
				out.append([path.get_base_dir().path_join(str(cf.get_value("plugin", "script"))), "strict", ""])
		if ext in ["gdshader", "gdshaderinc"]:
			for m in _inc_re.search_all(text):
				var target := m.get_string(1)
				if not target.begins_with("res://"):
					target = path.get_base_dir().path_join(target).simplify_path()
				out.append([target, "strict", ""])
				strict[target] = true
		if ext == "gltf":
			for m in _uri_re.search_all(text):
				var u := m.get_string(1)
				if u.begins_with("data:"):
					continue
				out.append([path.get_base_dir().path_join(u.uri_decode()).simplify_path(), "strict", ""])
		if ext != "import":
			for m in _res_re.search_all(text):
				var target := _clean(m.get_string())
				if strict.has(target) or _dynamic(target) or target == "res://":
					continue
				strict[target] = true
				out.append([target, "loose", ""])
			for m in _uid_re.search_all(text):
				var id := ResourceUID.text_to_id(m.get_string())
				if ResourceUID.has_id(id):
					out.append([ResourceUID.get_id_path(id), "uid", ""])
		if class_re and ext in ["gd", "tscn", "tres", "cs"]:
			var seen := {}
			for m in class_re.search_all(text):
				var c := m.get_string(1)
				if not seen.has(c):
					seen[c] = true
					if classes[c] != path:
						out.append([classes[c], "class", ""])
	elif FileAccess.file_exists(path + ".import") or ext in ["res", "scn"]:
		for d in ResourceLoader.get_dependencies(path):
			var target := str(d).get_slice("::", 2) if str(d).contains("::") else str(d)
			if target == "":
				var id := ResourceUID.text_to_id(str(d).get_slice("::", 0))
				target = ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else ""
			if target != "":
				out.append([target, "strict", ""])
	return out


## Effective size of a texture (after the import's size limit) and VRAM.
static func texture_info(path: String) -> Dictionary:
	var wh := image_size(path)
	if wh == Vector2i.ZERO:
		return {}
	var imp := import_params(path)
	var limit := int(imp.get("process/size_limit", 0))
	var eff := wh
	if limit > 0 and maxi(wh.x, wh.y) > limit:
		var k := float(limit) / maxi(wh.x, wh.y)
		eff = Vector2i(maxi(int(wh.x * k), 1), maxi(int(wh.y * k), 1))
	var mode := int(imp.get("compress/mode", 0))
	var bpp := 1.0 if mode in [2, 4] else 4.0 # BC7/DXT5/ASTC ~1 byte a pixel; else RGBA8
	if imp.get("_importer", "") == "font_data_dynamic":
		return {}
	var mips := bool(imp.get("mipmaps/generate", mode == 2))
	var vram := eff.x * eff.y * bpp * (4.0 / 3.0 if mips else 1.0)
	return {"source": wh, "size": eff, "vram": int(vram), "mipmaps": mips, "mode": mode}


## Width and height read from a PNG / JPEG / WebP / BMP header (no loading);
## other formats are loaded.
static func image_size(path: String) -> Vector2i:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return Vector2i.ZERO
	f.big_endian = true
	var head := f.get_buffer(30)
	if head.size() >= 24 and head[0] == 0x89 and head[1] == 0x50: # PNG
		return Vector2i(head[16] << 24 | head[17] << 16 | head[18] << 8 | head[19], head[20] << 24 | head[21] << 16 | head[22] << 8 | head[23])
	if head.size() >= 4 and head[0] == 0xFF and head[1] == 0xD8: # JPEG: find a SOF marker
		f.seek(2)
		while f.get_position() < f.get_length() - 9:
			if f.get_8() != 0xFF:
				continue
			var m := f.get_8()
			while m == 0xFF:
				m = f.get_8()
			if m in [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]:
				f.get_16()
				f.get_8()
				var h := f.get_16()
				var w := f.get_16()
				return Vector2i(w, h)
			if m == 0xD8 or m == 0x01 or (m >= 0xD0 and m <= 0xD7):
				continue
			var len := f.get_16()
			f.seek(f.get_position() + len - 2)
		return Vector2i.ZERO
	if head.size() >= 30 and head.slice(0, 4).get_string_from_ascii() == "RIFF" and head.slice(8, 12).get_string_from_ascii() == "WEBP":
		var kind := head.slice(12, 16).get_string_from_ascii()
		if kind == "VP8X":
			return Vector2i(1 + (head[24] | head[25] << 8 | head[26] << 16), 1 + (head[27] | head[28] << 8 | head[29] << 16))
		if kind == "VP8L":
			var b := head.decode_u32(21)
			return Vector2i(1 + (b & 0x3FFF), 1 + ((b >> 14) & 0x3FFF))
		if kind == "VP8 ":
			return Vector2i(head.decode_u16(26) & 0x3FFF, head.decode_u16(28) & 0x3FFF)
	if head.size() >= 26 and head[0] == 0x42 and head[1] == 0x4D: # BMP
		return Vector2i(head.decode_s32(18), absi(head.decode_s32(22)))
	var img := Image.load_from_file(path) if path.get_extension().to_lower() != "svg" else null
	return img.get_size() if img else Vector2i.ZERO


## The [params] of a file's .import (plus "_importer"); {} if none.
static func import_params(path: String) -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load(path + ".import") != OK:
		return {}
	var out := {"_importer": cf.get_value("remap", "importer", "")}
	if cf.has_section("params"):
		for k in cf.get_section_keys("params"):
			out[k] = cf.get_value("params", k)
	return out


## The licence entry for a path: the exact path's section, else the longest
## matching glob, else the longest folder section that contains it ({} if none). Adds "_key": the section.
static func licence_for(path: String, lic: ConfigFile) -> Dictionary:
	var best := ""
	var rank := -1 # folder: its length; glob: 100000 + length; the file: wins
	for s in lic.get_sections():
		var r := -1
		if s == path:
			best = s
			break
		elif s.contains("*") and path.match(s):
			r = 100000 + s.length()
		elif s.ends_with("/") and path.begins_with(s):
			r = s.length()
		if r > rank:
			rank = r
			best = s
	if best == "":
		return {}
	var out := {"_key": best}
	for k in lic.get_section_keys(best):
		out[k] = lic.get_value(best, k)
	return out


## Licences that ask for credit (or a notice) in the game.
static func needs_credit(entry: Dictionary) -> bool:
	if entry.has("credit"):
		return bool(entry["credit"])
	var l := str(entry.get("licence", "")).to_upper()
	return l.begins_with("CC-BY") or l.begins_with("CC BY") or l.begins_with("MIT") or l.begins_with("OFL") or l.begins_with("SIL") or l.begins_with("APACHE") or l.begins_with("BSD")


## Is this file an asset that needs a licence entry (art, audio, fonts)?
static func is_media(path: String) -> bool:
	var ext := path.get_extension().to_lower()
	return ext in Array(setting("licence_exts", PackedStringArray(["png", "jpg", "jpeg", "webp", "tga", "exr", "hdr", "svg", "glb", "gltf", "fbx", "obj", "blend", "ogg", "wav", "mp3", "ttf", "otf", "woff", "woff2"])))


## The roots: the main scene, autoloads, enabled add-ons' plugin.cfg,
## project.godot and the roots setting (a folder = every file in it, a *
## pattern = every match). key "dev_roots" lists the dev ones instead.
static func roots(all: PackedStringArray, key := "roots") -> PackedStringArray:
	if key != "roots":
		return _expand(setting(key, PackedStringArray()), all)
	var out := PackedStringArray(ALWAYS_USED)
	var main := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	if main.begins_with("uid://"):
		main = ResourceUID.get_id_path(ResourceUID.text_to_id(main))
	if main != "":
		out.append(main)
	for p in ProjectSettings.get_property_list():
		var n: String = p["name"]
		if n.begins_with("autoload/"):
			out.append(str(ProjectSettings.get_setting(n)).trim_prefix("*"))
	for cfg in ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray()):
		out.append(cfg)
	for f in all: # the engine loads every GDExtension
		if f.get_extension() == "gdextension":
			out.append(f)
	out.append_array(_expand(setting("roots", PackedStringArray()), all))
	return out


static func _expand(list: PackedStringArray, all: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for r in list:
		if str(r).ends_with("/"):
			for f in all:
				if f.begins_with(r):
					out.append(f)
		elif str(r).contains("*"):
			for f in all:
				if f.match(r):
					out.append(f)
		else:
			out.append(r)
	return out


## Scans the project (or opts.dir) and returns the report described at the
## top. opts: dir, skip, roots (replace the roots), max_texture, rules,
## dev_roots, licences (ConfigFile or path), duplicates (bool, default true).
static func scan(opts := {}) -> Dictionary:
	_init_re()
	var t0 := Time.get_ticks_msec()
	var skip: PackedStringArray = opts.get("skip", setting("skip", PackedStringArray([".godot", ".git"])))
	var all := files(opts.get("dir", "res://"), skip)
	var known := {}
	for f in all:
		known[f] = true
	# class_name -> script
	var classes := {}
	for c in ProjectSettings.get_global_class_list():
		if known.has(c["path"]):
			classes[c["class"]] = c["path"]
	var class_re: RegEx = null
	if not classes.is_empty():
		var names := classes.keys()
		names.sort_custom(func(a, b): return a.length() > b.length())
		class_re = RegEx.create_from_string("\\b(" + "|".join(names) + ")\\b")
	var errors: Array = []
	var warnings: Array = []
	var uses := {}
	var used_by := {}
	# the audit's own files name folders without using them
	var own := [opts.get("rules", setting("rules_file", "res://asset_rules.cfg")), setting("credits_file", "res://CREDITS.txt"),
		opts.get("licences") if opts.get("licences") is String else setting("licences_file", "res://asset_licences.cfg")]
	for f in all:
		var list := PackedStringArray()
		for u in ([] if f in own else uses_of(f, classes, class_re)):
			var target: String = u[0]
			match u[1]:
				"strict":
					if not _exists(target):
						errors.append({"kind": "broken", "path": f, "detail": "points at %s, which isn't there" % target})
						continue
				"moved":
					warnings.append({"kind": "moved", "path": f, "detail": "%s moved to %s (found by uid; re-save the scene)" % [u[2], target]})
				"load":
					if not _exists(target):
						warnings.append({"kind": "missing", "path": f, "detail": "load(\"%s\"): not there" % target})
						continue
				"loose":
					if not _exists(target):
						continue
			if target == f or not known.has(target):
				if DirAccess.dir_exists_absolute(target):
					for g in all:
						if g.begins_with(target.trim_suffix("/") + "/") and not g in list:
							list.append(g)
				continue
			if not target in list:
				list.append(target)
		uses[f] = list
		for t in list:
			if not used_by.has(t):
				used_by[t] = PackedStringArray()
			used_by[t].append(f)
	# reachable from the roots (md / txt files don't keep things alive)
	var root_list: PackedStringArray = opts.get("roots", roots(all))
	var dev_list: PackedStringArray = opts.get("dev_roots", roots(all, "dev_roots"))
	var reached := _reach(root_list, uses, known, {})
	var dev_reached := _reach(dev_list, uses, known, reached)
	var unused := PackedStringArray()
	var dev_only := PackedStringArray()
	for f in all:
		if reached.has(f) or f.get_extension() in NOT_UNUSED or f.get_file().begins_with("."):
			continue
		if dev_reached.has(f):
			if not f.get_extension() in ["gd", "tscn", "gdshader", "gdshaderinc"] and not f in dev_list: # their own scripts and scenes are the point
				dev_only.append(f)
		else:
			unused.append(f)
	# sizes, textures, import rules
	var sizes := {}
	var vram := {}
	var big: Array = []
	var cap := int(opts.get("max_texture", setting("max_texture", 2048)))
	var rules := ConfigFile.new()
	var rules_path: String = opts.get("rules", setting("rules_file", "res://asset_rules.cfg"))
	var has_rules := rules.load(rules_path) == OK
	var rule_dirs: Array = rules.get_sections() if has_rules else []
	rule_dirs.sort_custom(func(a, b): return a.length() < b.length())
	for f in all:
		var fa := FileAccess.open(f, FileAccess.READ)
		sizes[f] = fa.get_length() if fa else 0
		var ext := f.get_extension().to_lower()
		if ext in TEXTURE_EXT and FileAccess.file_exists(f + ".import"):
			var ti := texture_info(f)
			if not ti.is_empty():
				vram[f] = ti["vram"]
				var s: Vector2i = ti["size"]
				if maxi(s.x, s.y) > cap:
					big.append(f)
					warnings.append({"kind": "too big", "path": f, "detail": "%d×%d imported (cap %d; set process/size_limit or shrink it)" % [s.x, s.y, cap]})
		if has_rules and FileAccess.file_exists(f + ".import"):
			var want := {}
			for d in rule_dirs:
				if f.begins_with(d) or f.match(d):
					for k in rules.get_section_keys(d):
						want[k] = rules.get_value(d, k)
			if not want.is_empty():
				var have := import_params(f)
				for k in want:
					if k == "max_size":
						var ti: Dictionary = texture_info(f) if ext in TEXTURE_EXT else {}
						if not ti.is_empty() and maxi(ti["size"].x, ti["size"].y) > int(want[k]):
							warnings.append({"kind": "rule", "path": f, "detail": "%d px, this folder's rule is at most %d" % [maxi(ti["size"].x, ti["size"].y), int(want[k])]})
					elif k == "importer":
						if have.get("_importer", "") != want[k]:
							warnings.append({"kind": "rule", "path": f, "detail": "imported as %s, the rule says %s" % [have.get("_importer", "?"), want[k]]})
					elif have.has(k) and str(have[k]) != str(want[k]):
						warnings.append({"kind": "rule", "path": f, "detail": "%s = %s, the rule says %s" % [k, have[k], want[k]]})
	# duplicates: same size, then same MD5
	var dups: Array = []
	if opts.get("duplicates", true):
		var by_size := {}
		for f in all:
			if sizes[f] >= 256 and not f.get_extension() in CODE_EXT:
				if not by_size.has(sizes[f]):
					by_size[sizes[f]] = []
				by_size[sizes[f]].append(f)
		for s in by_size:
			if by_size[s].size() < 2:
				continue
			var by_hash := {}
			for f in by_size[s]:
				var h := FileAccess.get_md5(f)
				if not by_hash.has(h):
					by_hash[h] = []
				by_hash[h].append(f)
			for h in by_hash:
				if by_hash[h].size() > 1:
					dups.append(by_hash[h])
	# licences
	var lic: ConfigFile = opts.get("licences") if opts.get("licences") is ConfigFile else ConfigFile.new()
	if not opts.get("licences") is ConfigFile:
		lic.load(opts.get("licences", setting("licences_file", "res://asset_licences.cfg")))
	var no_licence := PackedStringArray()
	var unconfirmed := PackedStringArray()
	for f in all:
		if not is_media(f):
			continue
		var e := licence_for(f, lic)
		if e.is_empty() or str(e.get("licence", "")) == "":
			no_licence.append(f)
		elif str(e["licence"]).to_lower() == "unconfirmed":
			unconfirmed.append(f)
	for f in no_licence:
		warnings.append({"kind": "no licence", "path": f, "detail": "no entry in the licences file"})
	for f in unconfirmed:
		warnings.append({"kind": "unconfirmed", "path": f, "detail": "licence unconfirmed: %s" % licence_for(f, lic).get("note", licence_for(f, lic).get("source", ""))})
	return {"files": all, "errors": errors, "warnings": warnings, "unused": unused, "dev_only": dev_only, "dups": dups, "big": big,
		"no_licence": no_licence, "unconfirmed": unconfirmed, "uses": uses, "used_by": used_by,
		"sizes": sizes, "vram": vram, "roots": root_list, "time_ms": Time.get_ticks_msec() - t0}


## Files reachable from roots, not counting those already in skip_set.
## Notes (md / txt) don't keep anything alive.
static func _reach(root_list: PackedStringArray, uses: Dictionary, known: Dictionary, skip_set: Dictionary) -> Dictionary:
	var reached := {}
	var stack: Array = []
	for r in root_list:
		if known.has(r) and not reached.has(r) and not skip_set.has(r):
			reached[r] = true
			stack.append(r)
	while not stack.is_empty():
		var f: String = stack.pop_back()
		if f.get_extension() in ["md", "txt"]:
			continue
		for t in uses.get(f, []):
			if not reached.has(t) and not skip_set.has(t):
				reached[t] = true
				stack.append(t)
	return reached


## Disk and VRAM per folder, depth levels below res:// (a size map):
## [{dir, files, disk, vram}] largest first.
static func size_map(report: Dictionary, depth := 2) -> Array:
	var by := {}
	for f in report["files"]:
		var parts: PackedStringArray = f.trim_prefix("res://").split("/")
		var d := "res://" + "/".join(parts.slice(0, mini(depth, parts.size() - 1)))
		if not by.has(d):
			by[d] = {"dir": d, "files": 0, "disk": 0, "vram": 0}
		by[d]["files"] += 1
		by[d]["disk"] += int(report["sizes"].get(f, 0))
		by[d]["vram"] += int(report["vram"].get(f, 0))
	var out := by.values()
	out.sort_custom(func(a, b): return a["disk"] > b["disk"])
	return out


## Writes the credits text: entries that need credit first, then the rest,
## each once with how many files use it. Returns the path.
static func export_credits(report: Dictionary, path := "", lic_path := "") -> String:
	if path == "":
		path = setting("credits_file", "res://CREDITS.txt")
	var lic := ConfigFile.new()
	lic.load(lic_path if lic_path != "" else setting("licences_file", "res://asset_licences.cfg"))
	var groups := {}
	for f in report["files"]:
		if not is_media(f):
			continue
		var e := licence_for(f, lic)
		if e.is_empty() or str(e.get("licence", "")).to_lower() in ["", "unconfirmed"] or bool(e.get("own", false)):
			continue
		var k: String = e["_key"]
		if not groups.has(k):
			groups[k] = {"e": e, "n": 0}
		groups[k]["n"] += 1
	var need: Array = []
	var rest: Array = []
	for k in groups:
		(need if needs_credit(groups[k]["e"]) else rest).append(groups[k])
	var lines := PackedStringArray(["Credits", "", "Written by the asset audit (%s) from %s." % [Time.get_date_string_from_system(), setting("licences_file", "res://asset_licences.cfg")], ""])
	for part in [["Third-party assets that ask for credit", need], ["Also used (no credit required, thank you)", rest]]:
		if part[1].is_empty():
			continue
		lines.append(part[0])
		lines.append("")
		part[1].sort_custom(func(a, b): return str(a["e"].get("source", "")) < str(b["e"].get("source", "")))
		for g in part[1]:
			var e: Dictionary = g["e"]
			var who := str(e.get("author", ""))
			lines.append("- %s%s: %s%s (%d file%s)" % [e.get("source", e["_key"]), (" by " + who) if who != "" else "", e.get("licence", ""),
				("  " + str(e["url"])) if e.has("url") else "", g["n"], "" if g["n"] == 1 else "s"])
		lines.append("")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string("\n".join(lines))
	return path
