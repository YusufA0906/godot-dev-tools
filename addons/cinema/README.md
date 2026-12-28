# Cinema (Godot 4.8 add-on)

A sequencer for trailers and cutscenes, in the running game: shots are AnimationPlayer tracks, an in-game editor (F8) lays them out like Unreal's Sequencer, and Movie Maker records them to video, with a render queue.

Works in any project with a 3D scene. A game adds its own world (moving frames, a clock, vehicles, events) by extending the director: see "Plugging a game in".

## Install

1. Copy `addons/cinema/` into the project (or `dev_tools.ps1 push <project>` from the master copy).
2. Project Settings → Plugins → turn **Cinema** on. That adds the `Cinema` autoload and the settings below.
3. Run the project from the editor and press **F8** in any 3D scene.

The tools only open in runs from the project (`OS.has_feature("editor")`); exported games never show them, but a game can still play sequences with a `CinemaDirector` (`play()`).

## Using it

- **F8** opens the panel on the running scene. Hold the **right mouse button** over the view to fly (mouse look, WASD, Space / Ctrl up and down, Shift fast).
- **K** keys the camera at the playhead; **+** on a track keys it from the view; **Insert** adds a shot. Every change is saved to the sequence file at once; **Ctrl+Z / Ctrl+Y** undo and redo (100 steps).
- Tracks: camera, field of view, focus (depth of field), look-at (a point, or a game's targets), camera mode (free / orbit round the target), orbit angle, height and distance, dolly zoom, handheld shake, fade, events.
- **Curves** swaps the rows for a curve editor (bezier handles); the details' **Ease** sets how a key's track leaves it.
- **Record** makes a take: 3-2-1, fly the camera, the shot's other tracks play, F8 stops; the samples are thinned to keys and kept as Take 1, 2... (any can be picked again).
- Each shot's **Blend in**: cut, crossfade, dip to black or white. **View**: letterbox 2.39:1, rule of thirds, safe frames, the camera path in 3D.
- **Space / Enter** previews the shot, **Shift+Space** plays on from it.
- A shot's positions are in its **frame**: the shot's `body` meta names a Node3D of the scene (empty = the world), so a shot on a moving object stays on it.

## Recording

**Render** in the panel queues jobs (4K 60, 1080p 60 / 30, PNG + WAV, motion blur on or off); **Render when I quit** starts the runner in a console window once the game closes. From a shell:

```bash
GODOT=/path/to/godot.console.exe bash addons/cinema/record/record_cinematic.sh res://cinematics/x.tres recordings/x.mp4 1920x1080 60 8 mp4
```

```bash
GODOT=/path/to/godot.console.exe bash addons/cinema/record/render_queue.sh
```

- Needs a window (not headless) and ffmpeg (on PATH or `C:/ffmpeg/bin`), and bash (Git Bash on Windows).
- Motion blur (180° shutter, sub-frames averaged in linear light) and dropping the loading frames come from the add-on's own small native library, `CinemaFrameWriter` (`bin/cinema_blur.*.dll`, Windows x64, loaded by `cinema_blur.gdextension`; Godot 4.7 or later). On other platforms, or without the DLLs, Godot's own PNG writer is used: no motion blur, and the frames before the sequence starts are cut off afterwards.
- Rebuilding the library (Visual Studio C++, CMake, Python, and a godot-cpp checkout; Godot closed): `powershell -ExecutionPolicy Bypass -File addons/cinema/native/build.ps1 -GodotCpp <godot-cpp folder>`. Sources: `native/src/` (the folder has a `.gdignore`).
- `--realtime` (record_cinematic.gd) plays the sequence as the game would and prints the frame times.

## Settings (Project Settings → cinema/)

| Setting | Default | What |
|---|---|---|
| `sequences_dir` | `res://cinematics` | where sequences (AnimationLibrary `.tres`) and `render_queue.txt` live |
| `director_scene` | `res://addons/cinema/cinema_director.tscn` | the director F8 and the recorder make (a game's own subclass scene) |
| `record_scene` | (the main scene) | the scene the recorder loads |
| `record_setup` | (none) | a script with `static before_load(recording)` and `static after_load(scene, director, recording)` (may await): readies the game for a recording |
| `f8_anywhere` | `true` | F8 opens the sequencer on any scene; `false` for a game that makes its own editor |

## Plugging a game in

Extend `CinemaDirector` (a scene inheriting `cinema_director.tscn` with your script) and override its hooks (all listed at the end of `cinema_director.gd`, each with a plain default):

| Hook | What |
|---|---|
| `frame_node(name)`, `default_frame_name()`, `new_shot_frame()`, `frame_name_of(node)` | which nodes shots are framed on |
| `camera()` | the camera shots drive (default: the director's own, starting at the scene camera) |
| `local_up(p)`, `world_up(b, p)` | which way is up (orbits, look-at); default +Y |
| `play_blocked()`, `stage_begin(saved)`, `stage_end(saved)` | save and put back the game around a sequence |
| `use_frame(b)`, `rebase()`, `prepare_cut(b, p)`, `settle_view()` | floating origins, loading ground before a cut, building it fully while recording |
| `apply_world(a, b)`, `apply_actors(a, b, skip)`, `reset_defaults()` | the game's own tracks: exported properties on your subclass (e.g. `clock`, `ship_pos`) are tracks like the camera's |
| `target_world(id, b)`, `target_from_tracks(a, t, id)`, `look_items()`, `target_name(id)` | look-at targets beyond a point |
| `rumble(a, cam)` | extra camera shake |
| `pose_save`, `pose_restore`, `edit_frame` | the editor's scrub moving actors |
| `input_blocked()`, `edit_compact()`, `edit_begin()`, `edit_end()`, `compact_begin()`, `compact_end()` | opening the editor (and a small take bar, e.g. from a vehicle seat) |
| `flies_camera()`, `fly_input(ev)`, `fly(delta)` | the editor's flight (return false from `flies_camera()` if the game flies its own camera) |
| `extra_rows()`, `events()`, `key_defaults()`, `key_row(ed, a, id)`, `extra_keys()`, `prop_info(prop)`, `path_props()` | the editor's extra rows, events menu, keys and buttons |
| `take_sources()`, `take_blocked(src, compact)`, `take_camera(src)`, `sample_take(src, inv, samples, t)` | extra take sources |
| `focus_hit()` | the world point in the middle of the view (focus, look-at point); default: a physics ray |
| `keeps_layer(l)` | UI layers left showing while previewing |

Events are methods on the director (method-call tracks on `.`); add yours to the subclass and list them in `events()`.

## Files

| File | What |
|---|---|
| `cinema_director.gd` / `.tscn` (`CinemaDirector`) | plays sequences; key helpers; the hooks |
| `cinema_editor.gd` (`CinemaEditor`) | the F8 panel |
| `cinema_timeline.gd`, `cinema_curves.gd`, `cinema_guides.gd` | timeline, curve editor, framing guides |
| `cinema_takes.gd` (`CinemaTakes`) | takes |
| `cinema_render.gd` (`CinemaRender`) | the render queue panel |
| `cinema.gd` | the autoload (F8 anywhere) |
| `record/` | `record_cinematic.gd` / `.sh`, `render_queue.sh`, `probe_writer.gd` |
| `cinema_blur.gdextension`, `bin/`, `native/` | the motion-blur Movie Maker writer: the extension file, the DLLs, the C++ sources and build script |
