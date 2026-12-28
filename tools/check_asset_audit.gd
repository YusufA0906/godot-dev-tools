extends SceneTree
## The Asset Audit add-on in a plain project:
##   godot --headless --path . --script res://tools/check_asset_audit.gd
## Writes a small folder (then deletes it): a scene pointing at a deleted
## texture fails the scan, a 2100 px texture warns, a file nothing uses is
## listed as unused, and the credits come out of the licences file.

const DIR := "res://_audit_demo"
var fails := 0


func ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var big := Image.create(2100, 4, false, Image.FORMAT_RGBA8)
	big.save_png(DIR + "/big.png")
	_write(DIR + "/big.png.import", '[remap]\nimporter="texture"\n[params]\ncompress/mode=0\nmipmaps/generate=false\nprocess/size_limit=0\n')
	_write(DIR + "/orphan.txt.json", "{}")
	_write(DIR + "/level.tscn", '[gd_scene format=3]\n\n[ext_resource type="Texture2D" path="%s/big.png" id="1"]\n[ext_resource type="Texture2D" path="%s/deleted.png" id="2"]\n\n[node name="Level" type="Node"]\n' % [DIR, DIR])
	var lic := ConfigFile.new()
	lic.set_value(DIR + "/", "licence", "CC-BY-4.0")
	lic.set_value(DIR + "/", "source", "Demo Art")
	lic.save(DIR + "/licences.cfg")
	var r := AssetAudit.scan({"dir": DIR, "skip": PackedStringArray(), "roots": PackedStringArray([DIR + "/level.tscn"]), "dev_roots": PackedStringArray(), "rules": "", "licences": DIR + "/licences.cfg"})
	ok(r["errors"].size() == 1 and r["errors"][0]["detail"].contains("deleted.png"), "a scene pointing at a deleted texture: an error")
	ok(r["big"] == [DIR + "/big.png"], "a 2100 px texture: over the cap")
	ok(Array(r["unused"]) == [DIR + "/orphan.txt.json"], "an unreferenced file: unused (%s)" % [r["unused"]])
	var c := AssetAudit.export_credits(r, DIR + "/CREDITS.txt", DIR + "/licences.cfg")
	ok(FileAccess.get_file_as_string(c).contains("Demo Art: CC-BY-4.0"), "credits written")
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)
	print("RESULT %s (%d failed)" % ["OK" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)


func _write(p: String, t: String) -> void:
	FileAccess.open(p, FileAccess.WRITE).store_string(t)
