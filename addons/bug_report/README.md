# Bug Report (Godot 4.8 add-on)

Press Ctrl+F12 in a running game to type a short note. You get a folder with everything needed to see the problem and get back to the same spot. Nothing is uploaded.

## Install

1. Copy `addons/bug_report/` into your project. For the place and the log, also copy `addons/dev_state/` and turn it on.
2. Turn the add-on on in Project Settings → Plugins. That adds the `BugReport` autoload and these settings:

| Setting | Default | What |
|---|---|---|
| `bug_report/hooks_script` | `""` | your `BugReportHooks` script (see Hooks) |
| `bug_report/save_dir` | `user://bug_reports` | where reports go |
| `bug_report/key` | `KEY_F12` | the key |
| `bug_report/ctrl` | `true` | with Ctrl held |
| `bug_report/launch_flag` | `--dev-console` | an exported build runs it only with this argument |

The add-on runs in the editor, or in an exported build started with the launch flag.

## Use

1. **Ctrl+F12** takes the screenshot first, then shows the note box. The mouse is freed, and the Engine meta `bug_report_open` is set so your game can ignore input.
2. **Enter** saves the report, **Esc** cancels, and **Tab** shows the past reports (newest first).
3. In the past reports, **Enter**, a double click or **Restore** puts the game back at that report's spot. **Open folder** shows the folder.
4. After a save, a note at the bottom middle says where the report went.

Each report is a folder, `<save_dir>/<YYYYMMDD_HHMMSS>/`:

| File | What |
|---|---|
| `shot.png` | the frame before the box showed (none when headless) |
| `state.json` | where you are (Dev State; needs that add-on) |
| `log.txt` | the last log lines (Dev State's `DevLog`) |
| `perf.json` | fps, process / physics / GPU ms, draw calls, objects, nodes, memory, VRAM, physics frame, the machine (OS, CPU, GPU, driver, Godot), and `game`: your hooks' `extra()` |
| `settings.json` | your hooks' `settings()` |
| `note.txt` | the note |

GPU time is measured only during a report, so the add-on does no work per frame.

Code:
- `await BugReport.report(note)` returns the folder.
- `BugReport.list()` returns `{id, dir, note, shot, state}` for each report.
- `await BugReport.restore(id)` puts the game back at that report's spot.
- Also: `BugReport.open()`, `close()`, `toast(text)`, `is_open`, and the signal `saved(dir)`.

## Hooks

```gdscript
extends BugReportHooks

func settings() -> Dictionary:   # settings.json (default: window size, mode, vsync, MSAA, 3D scale)
	return {"difficulty": Game.difficulty}

func extra() -> Dictionary:      # perf.json "game"
	return {"level": Game.level_name}

func hide_for_shot() -> Array:   # canvas items hidden for the screenshot
	return [$DebugOverlay]
```

`br` is the BugReport node.

## Check

```powershell
godot --headless --path demo --script res://tools/check_bug_report.gd
```
