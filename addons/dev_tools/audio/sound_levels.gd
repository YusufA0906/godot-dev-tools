class_name SoundLevels
extends RefCounted
## A game's sound levels, in one ConfigFile (project setting
## dev_tools/audio/levels_file, default res://audio/levels.cfg). Scripts read
## their levels from here, so the dev tools' mixer (Shift+F11) can tune them
## live and save them. Works in exported games too (reading only).
##   db(section, key)       a level (dB). A missing one is an error (0 dB).
##   get_or(section, key, d)  a level, or d where the file has none.
##   trim(sound)            the [sound] section: extra dB for one sound by its
##                          name (Sfx adds it to every play of that sound; 0
##                          for sounds the file doesn't name).
##   bus_trim(bus)          the [bus] section: extra dB on a bus, after the
##                          volume settings, Acoustics and ducks (a "Trim"
##                          amplify effect, added only when not 0).
##   set_db(section, key, v)  changes a level now (not saved: the mixer saves).
## Sections and keys are StringNames; the file keeps its comments and order
## (the mixer writes only the lines that changed).

const SETTING := "dev_tools/audio/levels_file"
const DEFAULT_FILE := "res://audio/levels.cfg"
static var FILE: String:
	get: return String(ProjectSettings.get_setting(SETTING, DEFAULT_FILE))
const TRIM_EFFECT := "Trim"

static var _v := {}            # section -> {key -> dB}
static var _loaded := false
static var _missing := {}      # "section/key" -> true (reported once)
## Bumped on every change (live or loaded), for whoever caches levels.
static var version := 0


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if not FileAccess.file_exists(FILE):
		return # no levels yet: every level 0 dB, nothing trimmed
	var err := cf.load(FILE)
	if err != OK:
		push_error("SoundLevels: can't read %s (%s)" % [FILE, error_string(err)])
		return
	for sec in cf.get_sections():
		var d := {}
		for key in cf.get_section_keys(sec):
			d[StringName(key)] = float(cf.get_value(sec, key))
		_v[StringName(sec)] = d
	version += 1
	apply_buses()


## Reads the file again (after the mixer wrote it, or by hand).
static func reload() -> void:
	_loaded = false
	_v.clear()
	_load()


static func db(section: StringName, key: StringName) -> float:
	_load()
	var s: Dictionary = _v.get(section, {})
	if not s.has(key):
		var k := "%s/%s" % [section, key]
		if not _missing.has(k):
			_missing[k] = true
			push_error("SoundLevels: %s has no [%s] %s" % [FILE, section, key])
		return 0.0
	return s[key]


static func get_or(section: StringName, key: StringName, d: float) -> float:
	_load()
	return float((_v.get(section, {}) as Dictionary).get(key, d))


static func has(section: StringName, key: StringName) -> bool:
	_load()
	return (_v.get(section, {}) as Dictionary).has(key)


static func trim(sound: String) -> float:
	if not _loaded:
		_load()
	var s: Dictionary = _v.get(&"sound", {})
	return 0.0 if s.is_empty() else float(s.get(StringName(sound), 0.0))


static func bus_trim(bus: StringName) -> float:
	return get_or(&"bus", bus, 0.0)


static func set_db(section: StringName, key: StringName, v: float) -> void:
	_load()
	if not _v.has(section):
		_v[section] = {}
	_v[section][key] = v
	version += 1
	if section == &"bus":
		apply_buses()


static func sections() -> Array:
	_load()
	return _v.keys()


static func keys(section: StringName) -> Array:
	_load()
	return (_v.get(section, {}) as Dictionary).keys()


## Each bus's trim as a "Trim" amplify effect at the end of its chain (made
## only for a trim that isn't 0; one at 0 stays, at 0 dB).
static func apply_buses() -> void:
	var s: Dictionary = _v.get(&"bus", {})
	for i in AudioServer.bus_count:
		var name := AudioServer.get_bus_name(i)
		var want := float(s.get(StringName(name), 0.0))
		var amp: AudioEffectAmplify = null
		for k in AudioServer.get_bus_effect_count(i):
			var e := AudioServer.get_bus_effect(i, k)
			if e is AudioEffectAmplify and e.resource_name == TRIM_EFFECT:
				amp = e
				break
		if amp == null:
			if want == 0.0:
				continue
			amp = AudioEffectAmplify.new()
			amp.resource_name = TRIM_EFFECT
			AudioServer.add_bus_effect(i, amp)
		amp.volume_db = want
