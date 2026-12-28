# Dev Tools (Godot 4.8 add-on)

In-game tools for runs from the project, in the style of the UE5 / Unity editors:

- **Live inspector (F11):** the scene tree with search, click-to-pick in the world, every property of a node or resource in Godot-like sections, live edits with undo, and **Save** back into the `.tscn` / `.tres` the value comes from (only the edited lines change; previewed, read back and checked first). Nodes made at run time show which script made them and the resource files they take settings from.
- **Audio mixer and debugger (Shift+F11):** a strip per bus in signal-flow groups (peak / RMS meter with clip lamp, trim with a 0 dB notch, mute / solo), every level in a levels file, a trim per sound, and what plays now (sound, bus, level, distance, occlusion) with markers and reach rings in the world. **Save** writes only the changed lines of the levels file.

They exist only when `OS.has_feature("editor")` (the editor, or the editor binary running the project). Exported games never make them; `SoundLevels` (reading the levels file) works in exported games too.

## Install

Copy `addons/dev_tools/` into the project (or use `dev_tools.ps1 push <project>` from the master folder, which also turns it on), then **Project → Project Settings → Plugins → Dev Tools: On**. That adds the `DevTools` autoload, which starts the tools. Nothing else is needed for the inspector and the bus strips.

## Hooking a game in (optional)

| What | How |
|---|---|
| **Game input while a tool is open** | the tools free the mouse; Engine meta `dev_tools_open` is true while one is open. Have your player / camera ignore input then: `if Engine.get_meta(&"dev_tools_open", false): return` |
| **Sound names** | set meta `sfx_name` on an AudioStreamPlayer / 3D to show its name in Playing (else the stream's file name) |
| **Your sound bank** | set `DevToolsHooks.sound_names` (→ Array of names), `play_sound` (name → plays it once), `played` (name → plays this run), `voices` (→ `Vector2i(busy, max)`), `level_sound` (section, key → `{stream, bus, db, loop}` or `{}`: what a level plays, for ▶ in Levels) at startup; without them the Sounds tab lists names from the levels file and from what played, without ▶ |
| **Levels** | keep your levels in the levels file and read them with `SoundLevels.db(&"section", &"key")` (or `get_or`); the mixer's Levels tab lists every section |
| **Per-sound trims** | add `SoundLevels.trim(name)` to your play level (dB); the mixer sets them in `[sound]` |
| **Bus trims** | automatic: a `Trim` amplify effect at the end of the bus (only when not 0), from `[bus]` |

## The levels file

A ConfigFile at the project setting `dev_tools/audio/levels_file` (default `res://audio/levels.cfg`). Sections: `[bus]` (bus trims), `[sound]` (per-sound trims), and any of your own. Comments (`;`) and order are kept: the mixer only replaces, adds or removes the lines it changed. No file yet: every level reads 0 dB; the first Save makes it.

## Files

| File | What |
|---|---|
| `plugin.cfg`, `plugin.gd` | the add-on: turning it on adds the `DevTools` autoload |
| `dev_tools.gd` | the autoload: starts the tools |
| `dev_tools_hooks.gd` (`DevToolsHooks`) | game hooks; `dev_tools_open` |
| `inspector/live_inspector.gd` (`LiveInspector`), `inspector/inspector_saver.gd` (`InspectorSaver`) | the inspector and its saving |
| `mixer/audio_mixer.gd` (`AudioMixerPanel`) | the mixer and debugger |
| `audio/sound_levels.gd` (`SoundLevels`) | reads the levels file; bus trims |

## Keys

F11 inspector · Shift+F11 mixer (each has a button for the other) · Esc closes · in the inspector: Ctrl+Z / Ctrl+Y, mouse wheel over a number nudges it (Shift ×10, Ctrl ÷10), right-click a name puts the value back.
