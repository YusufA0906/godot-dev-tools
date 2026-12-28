# Planned add-ons: spec

**Status (2026-12-10):** phases 0 (Dev State, DevLog, `dev_tools.ps1` per add-on, Ctrl on the old F-keys), 1 (Bug Report), 2 (Play From Here), 3 (Hand Tests), 4 (Test Runner), 5 (Frame Budget), 6 (trace profiler), 7 (Asset Audit), 8 (Planet Place) and 9 (Input Replay) built; phase 10 (Music director) paused by the user on 2026-12-10 before anything was built; phase 11 not started. The space game moved to `Desktop/Development/Github/godot-games/space-game` on 2026-12-18; this repo stayed in `godot-projects`, so pull and push with the game's full path. Ten add-ons plus two shared pieces, built in 12 phases (0–11) with an OK between each. Written for the space game (`../space-game`), but each add-on is game-agnostic like Dev Tools, Cinema and Photo Mode: the game plugs in through a hooks class.

Picked on 2026-12-10 from two idea rounds: the first six for this project's gaps (open hand tests, round-planet editing, bug repros, perf), then four from what Unreal and Unity have that Godot lacks (trace profiler, asset audit, play from here, test runner) and one game feature (music director).

| # | Add-on | Folder | Runs in | Phase |
|---|---|---|---|---|
| — | DevState (shared) | `addons/dev_state/` | game | 0 |
| — | Log capture (shared) | `addons/dev_state/` | game | 0 |
| 1 | Bug report | `addons/bug_report/` | game (dev) | 1 |
| 2 | Play from here | `addons/play_here/` | editor | 2 |
| 3 | Hand tests | `addons/hand_tests/` | game (dev) | 3 |
| 4 | Test runner dock | `addons/test_runner/` | editor | 4 (**done 2026-12-10**: all at once up to one per CPU thread, not cores/2, to match `run_checks.sh`'s speed; splits from a `variants` setting; a fresh-file variable for the game's settings) |
| 5 | Budget overlay | `addons/frame_budget/` | game (dev) | 5 (**done 2026-12-10**: markers are a static class `FrameBudget` (the autoload is `BudgetOverlay`: scripts compiled before autoloads can't name one); `process` / `physics` rows time every node's callbacks per frame, since the engine's `TIME_*` monitors hold one value a second; GPU passes from `GpuMark` effects added only while open) |
| 6 | Trace profiler | `addons/frame_budget/` | game (dev) + editor viewer | 6 (**done 2026-12-10**: traces keep the overlay's rows as counters, GPU passes included; `--trace=` works on any run, not only `perf_*`; frames kept in memory and written on stop, so recording costs ~0.06 ms) |
| 7 | Asset audit + licences | `addons/asset_audit/` | editor + headless check | 7 (**done 2026-12-10**: no hooks, only settings; adds `dev_roots` (files only tests and playgrounds use); config sections are unquoted, `[res://audio/freesound/]`, since ConfigFile keeps the quotes) |
| 8 | Planet placement tool | `addons/planet_place/` | editor | 8 (**done 2026-12-10**: `SurfaceHooks` lives in this add-on (play from here keeps its own nearest-body code); the game's hook marches `elevation_at` for every body, so MeshBody needs no built collision, only `ground_point` uses it when there) |
| 9 | Input recorder and replay | `addons/input_replay/` | game (dev) | 9 (**done 2026-12-10**: no game input changes were needed for keys: `parse_input_event` also sets `is_key_pressed`; a `ready()` hook waits for the restored landing; the pad's look stick is still not replayed) |
| 10 | Music director | `addons/music_director/` | game (shipped) | 10 |
| 11 | Playtest heatmaps | `addons/playtest_map/` | game (`--playtest`) + editor viewer | 11 |

Paths below are space-game's unless they start with `godot-dev-tools/`.

---

## Ground rules

These follow how the three existing add-ons are built ([dev_tools_addon.md](../../../Development/Github/godot-games/space-game/docs/engineering/dev_tools_addon.md)).

- **No game names in an add-on.** Each add-on with game-specific needs has a `<Name>Hooks extends RefCounted` class with working defaults. The game subclasses it and picks it with the project setting `<addon>/hooks_script`. This is the Photo Mode pattern: `addons/photo_mode/photo_hooks.gd` → `scenes/ui/photo/space_photo_hooks.gd`.
- **Settings and keys.** `plugin.gd` adds the autoload (if any) and the project settings, each only if missing, as `addons/photo_mode/plugin.gd` does. Every key is a project setting, never a constant.
- **Dev-only gate.** Dev add-ons run only in the editor, or in an exported build started with `--dev-console` (the same rule as `DevConsole.allowed()`, `scenes/ui/dev_console/dev_console.gd:111`). The music director ships to players. Heatmaps run only with `--playtest`.
- **Blocking game input.** An open panel sets Engine meta `<addon>_open`; the game reads it in `SettingsMenu.blocking()` (`scenes/ui/settings/settings_menu.gd`), as it does for `dev_tools_open` and `photo_mode_open`.
- **Free when off.** Closed or off, an add-on does no per-frame work (no `_process`, no `_input` beyond its key check).
- **Checks.** Each add-on gets `godot-dev-tools/demo/tools/check_<addon>.gd` (runs in the plain demo with none of the game around it) and a game-side `tools/check_<addon>.gd` added to `tools/run_checks.sh`.
- **Docs.** Each add-on gets its own `addons/<addon>/README.md` guide in the master, a row in `godot-dev-tools/README.md`, and a game-side doc section saying how the game plugs in.

### Keys

Taken today: F1 (HUD), F1–F8 inside `scenes/dev/` test scenes, F8 Cinema, F9 menu-shot tuner (`main_menu.gd:153`), F10 first-flight music reset (`ship_music.gd`), F11 inspector, Shift+F11 mixer, F12 photo mode, backtick and N (console), Home/Insert in Cinema.

Proposed defaults (all project settings):

| Key | Add-on |
|---|---|
| Ctrl+F9 | input replay: start / stop recording |
| Ctrl+F10 | budget overlay on / off; Ctrl+Shift+F10 capture a trace |
| Ctrl+F11 | hand tests panel |
| Ctrl+F12 | bug report |
| Ctrl+Alt+P (editor) | play from here (Ctrl+Shift+P is Godot's command palette) |

**Needed first (phase 0):** the existing F9–F12 handlers ignore Ctrl, so Ctrl+F11 would also open the inspector and Ctrl+F12 photo mode. Each gets a `not ev.ctrl_pressed` test: `live_inspector.gd` (line 94), `audio_mixer.gd` (line 109), `photo_mode.gd` (the `toggle_key` test, ~line 98; for the action path, check `ctrl_pressed` after `is_action_pressed`), `ship_music.gd` (`CLEAR_KEY`), `main_menu.gd:153`.

---

## Shared pieces (phase 0)

### `dev_tools.ps1` changes

- The `$addons` table now allows an add-on with no autoload (editor-only: `play_here`, `test_runner`, `asset_audit`, `planet_place`) and one with several autoloads. Proposed shape: `"planet_place" = @()`, `"dev_state" = @(@("DevState","res://addons/dev_state/dev_state.gd"))`.
- `status`, `push` and `pull` take an optional add-on name (`.\dev_tools.ps1 pull <project> bug_report`), so pulling one add-on doesn't sweep in another session's half-done edits to a different one. Without a name they act on all, as today.
- An add-on that needs another one (most need `dev_state`) lists it; `push` refuses to push it alone and says which to add.

### DevState: save and restore "where I am"

Today the console's `snapshot()` (`dev_console.gd:477`) saves only the world camera transform, which can't be restored under the floating origin, plus watch strings. Bug report, hand tests, play from here and replay all need a real restore.

**Add-on part** (`addons/dev_state/`, autoload `DevState`):
- `DevStateHooks extends RefCounted`: `capture() -> Dictionary`, `restore(d: Dictionary) -> bool` (may `await`; returns when the player is standing, ground built), `scene_path(d) -> String`.
- `DevState.capture()`, `DevState.restore(d)`, `DevState.save(path)`, `DevState.load_and_restore(path)`.
- JSON with `"dev_state": 1` (format version), `"scene"`, `"game": {…}` (whatever the hook wrote), `"time"` (wall clock).
- Start-up file: if `user://dev_state_start.json` exists at launch, `DevState` loads the scene it names (if different), restores, then deletes the file. Play from here and hand tests use this.
- Default hook (plain projects): saves the current camera's `global_transform` and the scene path.

**Game part** (`scenes/dev/space_dev_state.gd`, `SpaceDevState extends DevStateHooks`):
- Saves: scene; body name; `dir_local` (unit vector in the body's frame); altitude above ground; heading and pitch; mode (walk / fly / ship / orbit); velocity (zeroed on restore unless asked); `SolarSystem.current` `time`, `time_scale`, `paused`; forced weather events (kind, `dir_local`, seconds left); the console's preset lines (`DevConsole.save_preset` format, so toggles and sliders come back).
- Restores with code that exists: `planet_viewer.gd` `start_at()` (line 138) for the body, `SolarSystem.time` + `place()` for the clock, `land_at(dir)` (line 1273) or `fly_to(dir, altitude, heading, pitch)` (line 560) for the spot, `PlayerController.teleport()` (`player_controller.gd:574`) for the last metre, `WeatherSystem.force(kind, dir, seconds)` (`weather_system.gd:254`) for weather.
- First version restores only in the planet viewer (`scenes/dev/Planet.tscn`). `play_planet.tscn` / `play_asteroid.tscn` are an open question.

### Log capture

- `DevLog extends Logger`, added with `OS.add_logger()` by the `DevState` autoload in dev runs. Keeps the last 500 lines (messages, warnings, errors with their script and line) in a ring buffer.
- `DevLog.lines(n)`, `DevLog.text()`. Bug report writes it out; the console's output log can show its errors.

**Checks:** demo: capture → move the camera → restore gives the same transform; start-up file is consumed. Game (`check_dev_state`): in the planet viewer, capture on Terra at a known spot and time, start on Luna, restore, compare body, `dir_local` (< 0.5 m), clock time and a forced weather kind.

---

## 1. Bug report (`addons/bug_report/`)

**Purpose:** one key saves everything needed to see and reproduce a problem, so a report like "the arches look wrong here" comes with the exact spot.

**Use:** Ctrl+F12 → a small box: one note line, Enter saves, Esc cancels. Takes the screenshot *before* the box shows. A toast says where it went. The panel's second tab lists past reports with Restore and Open folder.

**Saves** `user://bug_reports/<YYYYMMDD_HHMMSS>/`:

| File | What |
|---|---|
| `shot.png` | the frame, no UI from the add-on |
| `state.json` | `DevState.capture()` |
| `log.txt` | `DevLog` last 500 lines |
| `perf.json` | fps, frame ms (avg and worst of the last 120), draw calls, memory, VRAM, physics ticks |
| `settings.json` | from the hook (here: `GameSettings` values, graphics preset) |
| `note.txt` | the note |

**Hooks:** `BugReportHooks`: `settings() -> Dictionary`, `extra() -> Dictionary` (here: the console's watch values), `hide_for_shot() -> Array[CanvasItem]`.

**Console:** `bug list`, `bug restore <id>`.

**Not in this spec:** uploading anywhere, a crash catcher (could reuse this folder later).

**Checks:** demo: Ctrl+F12 + Enter makes the folder with all six files; restore puts the camera back. Game: report on Terra, restore from Luna.

---

## 2. Play from here (`addons/play_here/`)

**Purpose:** Unreal's "play from here". Start the game standing where the editor camera is, instead of loading in and travelling.

**Use:** a toolbar button in the 3D editor, or Ctrl+Shift+P in the viewport. Options in its menu: clock = the editor's time / morning here; mode = auto / walk / fly / ship.

**How:**
1. From the editor camera, ask `SurfaceHooks.surface_at(cam_pos, -up)` (shared with the placement tool, §8) for the body under the camera and the ground point.
2. Build a DevState dictionary: body, `dir_local`, altitude, heading from the camera, the editor's `SolarSystem.time`.
3. Mode auto: walk if the camera is under 30 m above ground, fly otherwise.
4. Write `user://dev_state_start.json`, then `EditorInterface.play_custom_scene(hooks.scene_for(d))`.
5. In the game, `DevState` consumes the start-up file (shared piece).

**Hooks:** `PlayHereHooks`: `scene_for(d) -> String` (here: `res://scenes/dev/Planet.tscn`; `play_planet.tscn` later), `state_from_camera(cam: Transform3D) -> Dictionary`.

**Checks:** editor-only, so a headless check builds the state from a given camera transform and checks the start-up file; game: consuming that file lands on the right body.

---

## 3. Hand tests (`addons/hand_tests/`)

**Purpose:** many features wait for the user's hand test. Each should take two minutes: go to the right place set up the right way, try it, mark it, leave a note the agent can read.

**The list:** `res://hand_tests/hand_tests.cfg` (ConfigFile, one section per test, edited by hand or by the agent):

```ini
[jetpack_brake_warning]
title="Brake warning before a hard landing"
area="player"
doc="docs/player/jetpack.md#hud"
scene="res://scenes/dev/Planet.tscn"
state="res://hand_tests/states/jetpack_cliff.json"   ; a DevState file (optional)
setup=["wx clear", "time 10:00"]                   ; console lines (optional)
steps="Fly up 80 m, cut thrust, watch for BRAKE; brake before landing."
expect="BRAKE shows ~2 s before impact; no damage if you brake."
added="2026-12-09"
```

**Panel** (Ctrl+F11): open tests for this scene first, then the rest by area; each row has Go, Pass, Fail, Skip, a note box. Go loads the scene if needed, restores `state`, runs `setup` through the hook. Pass / Fail takes a screenshot.

**Results:** from the editor, appended to `res://hand_tests/results/<YYYY-MM-DD>.md` with screenshots beside it; in an exported build, `user://hand_tests/`. One line a test: id, result, note, screenshot, build date. The list doesn't change; the panel shows the latest result per test.

**Hooks:** `HandTestHooks`: `run_setup(lines: PackedStringArray)` (here: each line through `DevConsole.command()`, `dev_console.gd:752`), `scene_ready() -> bool`.

**First list:** seeded from the 🟡 rows in `docs/game_overview.md` and the "not hand-tested" notes in the docs (about 22): portals (4), jetpack feel, ground tracks, options, inventory, controllers, dev console, photo panel, mixer, cinema UI, seabed, visor water, birds, sea creature levels, weather loops, and so on.

**Checks:** demo: a two-test cfg, Go restores, Pass writes the results line. Game: the seeded cfg parses, every `scene` and `state` path exists, every `setup` line resolves (`DevConsole.resolve()`).

---

## 4. Test runner dock (`addons/test_runner/`)

**Purpose:** Unity's Test Runner: the check scripts in an editor panel instead of a terminal.

**Use:** a bottom dock "Checks". Lists scripts matching the setting `test_runner/pattern` (here `res://tools/check_*.gd`), grouped by folder prefix. Buttons: Run all, Run selected, Rerun failed, and a name filter (the "only my area" rule).

**How:** like `tools/run_checks.sh`: `OS.create_process(OS.get_executable_path(), ["--headless", "--fixed-fps", "60", "--path", <project>, "--script", <check>])`, N at once (setting, default cores / 2), stdout to `user://test_runs/<run>/<name>.log`. Reads the `RESULT` line for pass / fail; time per check; click a row to see its log.
- A check whose first lines contain `# windowed` runs without `--headless`, one at a time. That tag is added to the checks `docs/engineering/tools_and_tests.md` lists as windowed.
- Warns (doesn't block) if another Godot process is running, because of the timing rule.

**Not in this spec:** running `shot_*` or `perf_*` tools (could come later in the same dock).

**Checks:** demo: two tiny checks (one passes, one fails) show the right states; Rerun failed runs only the second.

---

## 5. Budget overlay (`addons/frame_budget/`)

**Purpose:** see, while playing, which system is over its share of the frame. Serves the 200 fps goal.

**Markers:** the game wraps its systems: `FrameBudget.begin(&"weather")` … `FrameBudget.end(&"weather")`, timed with `Time.get_ticks_usec()`. When the overlay and the profiler are off, `begin`/`end` return at once (one bool test). Totals also go to `Performance.add_custom_monitor("budget/<name>")`, so Godot's own monitors show them.

**Budgets:** `res://frame_budget.cfg`, seeded from `docs/engineering/performance.md` §"Frame budget targets" (line 147):

| Name | ms |
|---|---|
| gpu_terrain_water | 5 |
| gpu_atmos_clouds | 3 |
| gpu_ships_fx | 3 |
| gpu_post | 2 |
| cpu_planet_lod | 2 |
| cpu_physics | 2 |
| cpu_scripts | 3 |
| cpu_ui | 1 |
| frame | 8.3 (120 fps; a setting) |

**Overlay** (Ctrl+F10): one bar per marker, average over 60 frames with the worst as a tick; amber above 80 % of budget, red above. GPU frame total from `RenderingServer.viewport_get_measured_render_time_gpu()`; per-pass GPU only where compositor marks exist (`tools/perf_terra_gpu.gd` has them). A hitch counter (frames over 33 ms, and over 2× the average) and "Dump last 300 frames to CSV".

**Hooks:** `FrameBudgetHooks`: `gpu_passes() -> Dictionary` (optional), `labels() -> Dictionary`.

**Cost:** overlay on, ≤ 0.05 ms a frame.

**Checks:** demo: a marker around a 2 ms busy loop shows ~2 ms and goes red against a 1 ms budget; off, `begin`/`end` cost < 1 µs. Game: markers exist for each budget row.

---

## 6. Trace profiler (`addons/frame_budget/`, same add-on)

**Purpose:** Unreal Insights / Unity Profiler: a timeline you save and compare, instead of a new `perf_*` script per question.

**Capture:** Ctrl+Shift+F10 records the next N seconds (setting, default 10), or "around the next hitch" (keeps a rolling 2 s and saves 2 s before and after). Saved to `user://traces/<name>.trace` (JSON lines, one frame per line, compressed with `FileAccess.COMPRESSION_ZSTD`). Each frame: CPU markers with start/end per thread (worker jobs tagged with `FrameBudget.begin` inside the job), GPU total and passes, physics ticks, static memory, and game events from the hook (chunk built, weather change, scene load).

**Viewer:** an editor dock: one lane per thread, zoom and pan, click a marker for its stats; a frame list sorted by time; the slowest markers over the capture.

**Compare:** open two traces; per marker the average and worst for each and the difference. Only meaningful for traces from one run (the project's A/B rule), so `perf_*` tools that save two traces in one run label them A and B.

**Tools:** a `--trace=<name>` argument for `perf_*` tools and `perf_replay.gd` (§9).

**Cost:** off, nothing; capturing, ≤ 0.1 ms a frame.

**Not in this spec:** memory snapshot diff, a RenderDoc capture button (both could come later here).

**Checks:** demo: capture 60 frames with two markers on two threads; the file has 60 frames and both lanes; compare of a trace with itself shows zero difference.

---

## 7. Asset audit + licences (`addons/asset_audit/`)

**Purpose:** Unreal's Data Validation, Reference Viewer and Size Map, plus licence tracking before anything ships.

**Scan** (a dock button, and headless `tools/check_assets.gd`):
- missing or broken references in `.tscn` / `.tres` / scripts' `preload`;
- textures over the size cap (setting, 2048 here);
- import settings against per-folder rules (`res://asset_rules.cfg`: mipmaps, compression mode, max size);
- unused files: nothing reaches them from the roots (entry scenes, autoloads, a list of extra roots);
- duplicates by content hash.

**Reference viewer:** pick a file → what uses it, what it uses, disk size and VRAM estimate. A size map per folder.

**Licences:** `res://asset_licences.cfg`, keyed by path; a folder entry sets the default for everything under it.

```ini
[res://audio/freesound/]
source="Freesound"
licence="CC0"
[res://assets/creatures/sea_lurker.glb]
source="downloaded sculpt"
licence="unconfirmed"
```

- The scan lists assets with no licence or `unconfirmed`.
- "Export credits" writes a credits text file (CC-BY needs credit).
- Seeded from what's known: Freesound CC0, Pixabay, ElevenLabs, the user's Blender project, the sea creature sculpt (unconfirmed).

**Game check:** fails on a broken reference; sizes, rules, unused files and licences are warnings.

**Checks:** demo: a scene pointing at a deleted texture fails; an oversized texture warns; an unreferenced file shows as unused.

---

## 8. Planet placement tool (`addons/planet_place/`)

**Purpose:** on a round planet, "down" changes everywhere, and the stock editor has no help for it. Needed for Cole's relay base, the mission bases and props. This is the first add-on that is an editor tool (a dock plus `_forward_3d_gui_input`), not just an autoload.

**Hook** (shared with play from here): `SurfaceHooks.surface_at(from: Vector3, dir: Vector3) -> {point, up, body}`.
- Default: a physics ray; up = +Y; body = null.
- Game (`SpaceSurfaceHooks`): find the `Planet` the ray hits (sphere test), then `Planet.ground_point(dir_local)` (`planet.gd:676`) refined along the ray; up = from the centre to the point. `MeshBody.ground_point` (`mesh_body.gd:439`) uses a ray against collision, so in the editor it needs the body's collision built; if it isn't, fall back to `elevation_at` (height map) and say so in the dock.

**Tools:**
- **Drop:** click places the scene picked in the dock (or FileSystem selection), upright to `up`, random yaw (toggle).
- **Scatter brush:** count, radius, min spacing, scale range, max slope, seed; preview dots before placing.
- **Settle base:** samples 4–8 points under the selected node's footprint (its AABB), sinks it to the lowest and reports the biggest gap, so you know how tall a foundation must be.
- **Re-align:** turns the selection upright to the ground under it.
- Every action goes through `EditorUndoRedoManager`.
- Placed nodes become children of the body node, so they move with the planet as the clock turns.

**Not in this spec:** rule-based scatter over whole planets (Unreal's procedural content generation), merging parts into one mesh.

**Checks:** headless: with the game's hook, `surface_at` on Terra in an editor-like (`@tool`) setup returns a point within 0.5 m of `ground_point`; Settle base on a known slope reports the expected gap.

---

## 9. Input recorder and replay (`addons/input_replay/`)

**Purpose:** record a walk or a flight and play it back the same way: speed tests that follow the same path, and bugs that can be shown again.

**Record** (Ctrl+F9 starts, again stops): saves `DevState.capture()` first, then per physics tick:
- the input events seen by a root `_input` node (keys, mouse buttons, pad buttons and axes, actions from the Steam backend);
- the pressed state and strength of every InputMap action;
- the mouse motion summed over the tick.

File: `user://replays/<name>.replay` (JSON lines: a header with the DevState, then one line per tick that has changes).

**Replay:** restore the DevState, then each tick feed the events back with `Input.parse_input_event()` and set the actions with `Input.action_press()` / `action_release()`. Every 60 ticks the recording saved the player's transform; replay reports how far it drifted, with an option to snap back to each checkpoint.

**What the game must change:** input that skips the InputMap can't be replayed:
- `planet_viewer.gd` `_fly()` (line 1630) reads `Input.is_key_pressed(KEY_W …)` directly → read actions instead.
- `GamepadInput.look_vector()` (`scenes/input/gamepad_input.gd:247`) reads the stick directly → a hook the recorder can feed.

**Tool:** `tools/perf_replay.gd -- <replay>` plays a replay with `--fixed-fps 60` and prints the same numbers as `tools/profile_fps.gd` (and a trace with `--trace`). Two replays of one path in one run make a clean A/B.

**Not in this spec:** full determinism (physics and weather may drift; checkpoints keep it honest).

**Checks:** demo: record 120 ticks of scripted key presses moving a box, replay, the box ends within 1 cm. Game: a 10 s walk replays with drift under 0.5 m.

---

## 10. Music director (`addons/music_director/`)

**Purpose:** a game feature, so it ships. Music by mood, in stems that crossfade with what's happening, instead of one-off songs. Fits "wonder by default, dread in places".

**Built on Godot's own streams:** `AudioStreamSynchronized` (stems kept in sync) and `AudioStreamInteractive` (transitions between clips). No custom mixer.

**Data:** `MusicMood` resources: `id` (wonder, tension, dread, silence…), stems with levels, fade in / out times, min and max play time, a rest time after it ends.

**Asking for a mood:** `MusicDirector.want(&"dread", priority, seconds, source)` and `MusicDirector.release(source)`. The highest priority wins; when it ends or is released, the next one fades in. Most of the time the answer is silence.

**Game hook** (`SpaceMusicHooks`), highest first:

| Priority | When | Mood |
|---|---|---|
| 50 | sea creature encounter | dread |
| 40 | storm overhead | tension |
| 30 | deep water (below ~55 m) | dread, low stems only |
| 20 | inside a hidden base | tension |
| 10 | night, alone, far from the ship | wonder, sparse stems |
| 0 | otherwise, now and then | wonder, or silence |

- The first-flight song (`ship_music.gd`) comes first; the director goes quiet while it plays.
- A Music bus level and the mixer's existing ducks apply.
- The console shows the current mood, who asked and each stem's level.

**Open:** where the stems come from (the user's recordings, commissioned, or CC0). Stand-in stems until then.

**Checks:** demo: two moods with silent stems; priorities and releases pick the right one; fades take the set time. Game: each hook source asks for its mood in a staged scene.

---

## 11. Playtest heatmaps (`addons/playtest_map/`)

**Purpose:** once other people play the demo, see where they go, die, get stuck or give up.

**Recording:** off unless the build starts with `--playtest` or the setting is on, and it asks the player once before recording. Every 1 s: body and `dir_local` (via the hook). Events: death, respawn, quit, hint shown, ship launch, "stuck" (movement input held for 60 s with under 5 m moved). File: `user://playtest/<session>.jsonl`. Nothing is uploaded; the tester sends the folder.

**Viewer:** an editor dock: load one or many sessions; an equirectangular heat map per body with the events as icons; filter by event and session. Option: draw the points on the planet in the planet viewer.

**Hooks:** `PlaytestHooks`: `where() -> {body, dir_local}`, `events` signal hookup.

**Checks:** demo: a fake session draws the right cells; consent off means no file.

---

## Build phases (an OK between each)

| Phase | What | Why this order |
|---|---|---|
| 0 | `dev_tools.ps1` changes, DevState + log capture, Ctrl on the old F-key handlers | everything below needs them (**done 2026-12-10**: `addons/dev_state/`, demo check `check_dev_state.gd`) |
| 1 | Bug report | the smallest add-on that uses DevState end to end (**done 2026-12-10**: `addons/bug_report/`; perf is the frame at report time, not 120-frame history; no typed `bug` commands) |
| 2 | Play from here | cheap once DevState works; saves time every day (**done 2026-12-10**: `addons/play_here/`; Ctrl+Alt+P, not Ctrl+Shift+P (Godot's command palette); no ship start; body picked by the game hook itself, SurfaceHooks comes with phase 8) |
| 3 | Hand tests | clears the hand-test backlog; reuses the bug report's screenshot and state (**done 2026-12-10**: 30 tests seeded; setup lines run one after another, waiting for a landing; results kept in the project, `res://hand_tests/results/` with a `.gdignore`) |
| 4 | Test runner dock | small; runs checks from the editor |
| 5 | Budget overlay | serves the 200 fps goal |
| 6 | Trace profiler | builds on phase 5's markers |
| 7 | Asset audit + licences | settles licence questions before anything ships |
| 8 | Planet placement tool | before Cole's relay base and the mission bases |
| 9 | Input recorder and replay | the hardest (determinism); traces pair with it |
| 10 | Music director | game feature, independent; can move earlier; needs stems |
| 11 | Playtest heatmaps | only useful once outside players have the demo |

Each phase: build in space-game, game-side doc + `INDEX.md` + `changelog.md`, checks pass, then `dev_tools.ps1 pull <project> <addon>` into the master with its demo check and README.

## Open questions

- The default keys (Ctrl+F9 to Ctrl+F12, Ctrl+Alt+P).
- DevState restore in `play_planet.tscn` / `play_asteroid.tscn`, not only the planet viewer.
- ~~Whether hand-test results are kept in the project~~: kept in `res://hand_tests/results/` in runs from the editor (decided in phase 3), `user://` in exported builds.
- Music stems: source and who makes them.
- Heatmap consent wording, and where testers send the folder.

## Not in this spec

Offered but not picked on 2026-12-10: look-regression tests for the `shot_*` tools, a visual logger / rewind debugger, rule-based planet scatter, an impostor baker, a data-table editor, a crash catcher, keeping play-mode changes, camera bookmarks, gameplay tags, closed captions.
