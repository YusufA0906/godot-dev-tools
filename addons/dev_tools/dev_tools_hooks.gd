class_name DevToolsHooks
extends RefCounted
## How a game plugs into the dev tools (all optional; see README.md).
##
## Input: while a tool is open, Engine meta "dev_tools_open" is true. Have
## your player / camera input ignore input then, e.g.
##     if Engine.get_meta(&"dev_tools_open", false): return
##
## Sounds (the mixer's Sounds and Playing tabs). Name a player by setting meta
## "sfx_name" on it (else its stream's file name is shown). Set these
## Callables at startup if your game has a sound bank:
##   sound_names   () -> Array of every sound name    (default: names seen
##                 in the levels file's [sound] section)
##   play_sound    (name) -> void, one play to audition (default: none)
##   voices        () -> Vector2i(busy, max) of a voice pool (default: none)
##   played        (name) -> int, plays this run (default: none)
##   level_sound   (section, key) -> Dictionary: what a level of the levels
##                 file plays, for the Levels tab's ▶ audition:
##                 {stream: AudioStream, bus: StringName, db: extra dB
##                 (optional), loop: bool (optional)}; {} for a level that
##                 isn't one sound (▶ off). Called again for each replay, so
##                 it may pick a new take. (default: none)
## Apply [sound] trims in your own play code: SoundLevels.trim(name) dB.

static var sound_names := Callable()
static var play_sound := Callable()
static var voices := Callable()
static var played := Callable()
static var level_sound := Callable()


## Makes the tools (once), in runs from the project only.
static func start() -> void:
	if not OS.has_feature("editor"):
		return
	LiveInspector.ensure()
	AudioMixerPanel.ensure()


static func set_open(on: bool) -> void:
	Engine.set_meta(&"dev_tools_open", on)


static func is_open() -> bool:
	return bool(Engine.get_meta(&"dev_tools_open", false))
