# Godot Dev Tools

Twelve add-ons for **Godot 4.8** that make building and testing a game faster: a live in-game inspector, a cutscene sequencer, a photo mode, one-key bug reports, input replay, a frame budget overlay, an asset audit and more. They're pure GDScript (Cinema also ships an optional native DLL), each one installs on its own, and every one has a headless check script.

**[See all the tools on the showcase page →](https://yusufa0906.github.io/godot-dev-tools/)**

![Godot Dev Tools: glowing blue hotkeys in front of a game editor showing a camera path around an orange cube](docs/banner.jpg)

## The add-ons

| Add-on | Key | What it does |
|---|---|---|
| [Dev Tools](addons/dev_tools/README.md) | F11 / Shift+F11 | A live inspector: edit anything in the running game and save it back into its `.tscn` / `.tres`. Also an audio mixer and debugger. |
| [Cinema](addons/cinema/README.md) | F8 | A sequencer for trailers and cutscenes: shots as animation tracks, curves, takes and blends, framing guides, Movie Maker recording with motion blur, and a render queue. |
| [Photo Mode](addons/photo_mode/README.md) | F12 | A photo mode for players: a free camera that walls block, a lens with depth of field, film looks, the sun or time of day, crops, and tiled photos up to 4× the screen. |
| [Dev State](addons/dev_state/README.md) | — | Saves and restores where you are in a running game and keeps the last log lines (`DevLog`). Several add-ons below build on it. |
| [Bug Report](addons/bug_report/README.md) | Ctrl+F12 | Type a note and get a folder with a screenshot, the saved state, recent logs, performance numbers and settings. **Restore** takes you back to that spot. |
| [Play From Here](addons/play_here/README.md) | Ctrl+Alt+P | Editor-only. Starts the game where the 3D editor camera is. |
| [Hand Tests](addons/hand_tests/README.md) | Ctrl+F11 | A checklist of manual tests. **Go** sets one up; Pass / Fail / Skip saves a note and a screenshot to a dated results file. |
| [Test Runner](addons/test_runner/README.md) | — | Editor-only. A Checks dock that runs the project's check scripts side by side, with pass / fail, times, live logs and **Rerun failed**. |
| [Frame Budget](addons/frame_budget/README.md) | Ctrl+F10 | Draws each system against its share of the frame (CPU markers, `_process` and `_physics_process`, GPU passes) and counts hitches. Ctrl+Shift+F10 records a trace for the editor's Traces dock. |
| [Asset Audit](addons/asset_audit/README.md) | — | Editor-only. Finds broken references, unused files, duplicates, oversized textures and import-rule breaks. Includes a reference viewer, a size map and licence tracking. |
| [Planet Place](addons/planet_place/README.md) | — | Editor-only. Places scenes on round worlds: drop upright to the local up, a scatter brush, base settling and re-aligning. Every step can be undone. |
| [Input Replay](addons/input_replay/README.md) | Ctrl+F9 | Records input from a saved Dev State and replays it tick by tick, with drift checkpoints. |

The dev-time add-ons stay out of shipped games: they run from the editor, and some can be turned on in an exported build with a launch flag (`--dev-console`). Each README has the details. Photo Mode is the exception: it's made for players and works in exported games.

## Install

**One add-on:** copy its folder from `addons/` into your project's `addons/`, then turn it on in **Project Settings → Plugins**. Bug Report, Play From Here, Hand Tests and Input Replay also need `addons/dev_state/`.

**With the script (Windows):** `dev_tools.ps1` copies add-ons into a project and turns them on in its `project.godot`. Close that project in the editor first.

```powershell
.\dev_tools.ps1 push C:\path\to\project              # every add-on
.\dev_tools.ps1 push C:\path\to\project cinema       # just one (plus what it needs)
.\dev_tools.ps1 status C:\path\to\project            # which files differ, and which side is newer
.\dev_tools.ps1 pull C:\path\to\project dev_state    # bring a fix made in a project back here
```

## The demo project

This repo is itself a small Godot project: a camera and a box on a floor, with every add-on turned on. Open `project.godot` in Godot 4.8 and press F5. It also contains a demo sequence (`cinematics/demo_orbit.tres`) and the check scripts in `tools/`.

## Checks

Every add-on has a headless check script. Point `godot` at your Godot 4.8 editor binary:

```powershell
godot --headless --path . --script res://tools/check_dev_tools.gd
```

The scripts are `check_dev_tools`, `check_cinema`, `check_photo_mode`, `check_dev_state`, `check_bug_report`, `check_play_here`, `check_hand_tests`, `check_test_runner`, `check_frame_budget`, `check_frame_trace`, `check_asset_audit`, `check_planet_place` and `check_input_replay`. Run `check_input_replay` with `--fixed-fps 60`. Each one prints `RESULT OK (0 failed)` when it passes. The Test Runner add-on runs them all from the editor.

## Cinema's native writer

Cinema ships a small GDExtension for motion-blurred Movie Maker output (`addons/cinema/bin`, Windows x64). Without it, Cinema still works, just without the blur writer. To rebuild it, see `addons/cinema/native/build.ps1`.

## Planned

The design notes for these add-ons, plus two that aren't built yet (a music director and playtest heatmaps), are in [docs/addons_spec.md](docs/addons_spec.md).

## License

MIT. See [LICENSE](LICENSE).
