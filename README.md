# Godot Dev Tools

![Five blue hotkeys in front of a game editor showing an orange cube, with inspector, frame budget and audio panels floating between them](docs/banner.jpg)

I built these add-ons while working on a space game in Godot 4.8, then pulled them out into their own repo so I could use them in my other projects. There are twelve of them. Most open over the running game with a hotkey: an inspector that saves your edits back to the scene, a cutscene sequencer, a photo mode, bug reports, input replay, a frame-time overlay and a few editor docks.

They're all GDScript and you can install any one of them on its own. Each one has a check script that runs headless.

Screenshots and a quick tour: https://yusufa0906.github.io/godot-dev-tools/

## What's in here

| Add-on | Key | What it does |
|---|---|---|
| [Dev Tools](addons/dev_tools/README.md) | F11, Shift+F11 | Click something in the running game, change its properties, and save them back into the `.tscn` or `.tres`. Shift+F11 opens an audio mixer. |
| [Cinema](addons/cinema/README.md) | F8 | Sequencer for trailers and cutscenes. Shots are animation tracks, with curves, takes, blends and a render queue. It records through Movie Maker with motion blur. |
| [Photo Mode](addons/photo_mode/README.md) | F12 | A photo mode for players: free camera, depth of field, film looks, sun position, and photos up to 4× screen size. |
| [Dev State](addons/dev_state/README.md) | | Saves and restores where you are in the game, and keeps the last log lines. Several of the others use it. |
| [Bug Report](addons/bug_report/README.md) | Ctrl+F12 | Type a note and it saves a folder with a screenshot, your position, recent logs, performance and settings. You can jump back to that spot later. |
| [Play From Here](addons/play_here/README.md) | Ctrl+Alt+P | Starts the game where the 3D editor camera is. |
| [Hand Tests](addons/hand_tests/README.md) | Ctrl+F11 | A checklist for manual testing. Each test can set itself up, and pass, fail or skip results go to a dated file with screenshots. |
| [Test Runner](addons/test_runner/README.md) | | An editor dock that runs your check scripts in parallel and shows which ones failed. |
| [Frame Budget](addons/frame_budget/README.md) | Ctrl+F10 | Shows how much of the frame each system takes (CPU and GPU) and counts hitches. Ctrl+Shift+F10 records a trace you can open in the editor. |
| [Asset Audit](addons/asset_audit/README.md) | | An editor dock that finds broken references, unused files, duplicates and oversized textures, and tracks asset licences. |
| [Planet Place](addons/planet_place/README.md) | | Places objects on round planets in the editor, standing upright to the local up. Has a scatter brush, and everything can be undone. |
| [Input Replay](addons/input_replay/README.md) | Ctrl+F9 | Records your input from a saved spot and plays it back tick by tick. Handy for repeating a bug or a performance run. |

The dev add-ons stay out of exported builds, though a few can be switched on in an export with the `--dev-console` launch flag. Photo Mode is the exception, since it's meant for players.

## Installing

Grab a single add-on from the [showcase page](https://yusufa0906.github.io/godot-dev-tools/#index) or the [latest release](https://github.com/YusufA0906/godot-dev-tools/releases/latest), or `all-addons.zip` for everything. Unzip it into your project's root folder (the files go into `addons/`), then enable it in Project Settings → Plugins. The zips for Bug Report, Play From Here, Hand Tests and Input Replay already include `dev_state`, which they need.

If you cloned the repo, just copy the folders you want from `addons/` instead.

On Windows there's also a script that copies add-ons in and enables them for you. Close the project in Godot first.

```powershell
.\dev_tools.ps1 push C:\path\to\project            # all of them
.\dev_tools.ps1 push C:\path\to\project cinema     # one (plus anything it needs)
.\dev_tools.ps1 status C:\path\to\project          # see what's different
.\dev_tools.ps1 pull C:\path\to\project dev_state  # copy a fix back here
```

## Trying it out

The repo itself is a small Godot project: a box on a floor, with every add-on enabled. Open `project.godot` in Godot 4.8 and press F5.

## Tests

Every add-on has a script in `tools/` that checks it without opening a window:

```powershell
godot --headless --path . --script res://tools/check_cinema.gd
```

Swap in the name of the add-on you want to check. `check_input_replay` needs `--fixed-fps 60`. A passing run ends with `RESULT OK (0 failed)`. Test Runner can also run all of them from inside the editor.

## Notes

- To make a new release, push a version tag (`git tag v1.1`, then `git push origin v1.1`). A GitHub Action zips each add-on, publishes the release, and updates the versions and sizes on the showcase page.

- Cinema's motion blur comes from a small Windows-only GDExtension in `addons/cinema/bin`. On other platforms Cinema still records, just without the blur. The source and build script are in `addons/cinema/native`.
- Design notes, including two add-ons I haven't built yet (a music director and playtest heatmaps), are in [docs/addons_spec.md](docs/addons_spec.md).

## License

MIT. See [LICENSE](LICENSE).
