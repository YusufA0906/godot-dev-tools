# Test Runner (Godot 4.8 add-on)

A **Checks** panel at the bottom of the editor, like Unity's Test Runner. It lists your project's check scripts (`extends SceneTree` scripts that print a result line) and runs them side by side as separate Godot processes. Each one shows pass or fail, its time and its log. The add-on is editor-only, with no autoload.

## Install

Copy `addons/test_runner/` and turn it on in Project Settings → Plugins. That adds these settings:

| Setting | Default | What |
|---|---|---|
| `test_runner/pattern` | `res://tools/check_*.gd` | which scripts are checks; `*` is the name shown |
| `test_runner/parallel` | `0` | how many run at once (0 = one per CPU thread) |
| `test_runner/timeout_s` | `900` | a check still running after this is stopped and fails |
| `test_runner/fixed_fps` | `60` | `--fixed-fps` for headless checks (0 = none), so waits counted in frames run fast |
| `test_runner/variants` | `[]` | `"name:a,b"` runs check `name` with args `a b` after `--`. A check with variants runs only as those, so list `"name"` too for a plain run |
| `test_runner/fresh_file_env` | `""` | an environment variable set to a fresh file path for each check, such as a settings file your game reads, so checks don't share it |

## Use

- **Run shown:** runs every check the filter shows. The filter takes names separated by spaces and matches parts of names (`jet ship_`).
- **Run selected:** runs the selected rows. Selecting a group row runs the whole group. Double-clicking a row runs that check.
- **Rerun failed, Stop, Refresh:** Refresh finds new check scripts.
- **Groups:** checks are grouped by the first word of their name when two or more share it (`ship_flight`, `ship_walk` → **ship**). The rest are under **other**.
- **Logs:** click a row to see its log, live while it runs. Logs are saved to `user://test_runs/<run>/<name>.log` (the last 10 runs are kept).
- **Pass or fail:** a check passes when it prints a summary line and no FAIL line. The summary line is one of: `RESULT ...`, `NAME PASS (...)`, `PASS`, or `n/n checks passed`. No summary line counts as failed ("crashed or timed out?").
- **Windowed checks:** a check with a line starting `# windowed` in its first 10 lines runs with a window, in real time and alone.
- **Other Godot processes:** before a run, the dock warns (in Output and the status line) if other Godot processes are running, because they make the times read slow.

The checks run with the editor's own Godot, or its `.console.exe` beside it on Windows. Each gets `--headless --fixed-fps 60 --path <project> --script <check>`.

Code: `TestRunner` has no editor API. Call `discover()` and `start(keys)`, then `poll()` every frame until `busy()` is false. Read `runs[key]` (status, secs, result, out, log) and `failed()`. The signals are `changed(key)` and `finished`.

## Check

```powershell
godot --headless --path demo --script res://tools/check_test_runner.gd
```
