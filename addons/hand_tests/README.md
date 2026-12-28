# Hand Tests (Godot 4.8 add-on)

A list of things to try by hand (feel, look, sound, real hardware) that you can open in the running game. **Ctrl+F11** opens it. **Go** takes you to a test, set up. **Pass / Fail / Skip** saves the result with a note and a screenshot. It needs the **Dev State** add-on (`addons/dev_state/`) only for tests that start from a saved state.

## Install

1. Copy `addons/hand_tests/` (and `addons/dev_state/`) into your project.
2. Turn it on in Project Settings → Plugins. That adds the `HandTests` autoload and these settings:

| Setting | Default | What |
|---|---|---|
| `hand_tests/hooks_script` | `""` | your `HandTestHooks` script (see Hooks) |
| `hand_tests/list_file` | `res://hand_tests/hand_tests.cfg` | the list |
| `hand_tests/results_dir` | `res://hand_tests/results` | where results go; an exported build uses `user://hand_tests/results` |
| `hand_tests/key`, `hand_tests/ctrl` | F11, true | the key |
| `hand_tests/launch_flag` | `--dev-console` | lets an exported build open it |

It runs only in runs from the editor, or with the launch flag.

## The list

A ConfigFile with one section per test, in the order you want them:

```ini
[jetpack_brake_warning]
title="Brake warning before a hard landing"
area="player"                                ; groups the list
doc="docs/player/jetpack.md#hud"             ; shown, for reference
scene="res://scenes/dev/Planet.tscn"         ; Go loads it ("" = the steps say where; Go is greyed out)
state="res://hand_tests/states/cliff.json"   ; optional: a Dev State file Go restores
setup=["Land (L)", "SKY-PAK worn (jetpack) on"]  ; optional: lines your hooks run
steps="Climb 80 m, cut thrust, fall. Brake once BRAKE shows."
expect="BRAKE shows in time; braking lands you unhurt."
added="2026-12-09"
```

## Use

- **Ctrl+F11:** opens the panel. This scene's tests come first, then the rest by area. Each test shows its last result (PASS green, FAIL red, SKIP grey).
- **Go** (or double-click a test):
  1. loads the test's scene, or restores its state;
  2. waits for `scene_ready()`;
  3. runs the setup lines;
  4. closes the panel and shows the steps in a strip at the top right while you try it. Setup lines that failed show in red.
- **Pass / Fail / Skip:**
  - saves a screenshot without the add-on's UI;
  - adds a line to `<results_dir>/<YYYY-MM-DD>.md` (time, test, result, note, a link to the shot in `<YYYY-MM-DD>/`);
  - prints `HAND TEST <id> <RESULT>`.
- **Esc or Ctrl+F11:** closes the panel.
- While the panel is open, `Engine.get_meta("hand_tests_open")` is true. Your game's input can check it.

The results files are plain Markdown tables, newest last, so a person or a script can read them. The list file never changes.

Code: `tests()`, `test(id)`, `latest()` (id → result, note, time, shot), `await go(id)` (returns the setup problems), `await mark(id, result, note)`, `open(id)`, `close()`, the `marked(id, result)` signal.

## Hooks

```gdscript
extends HandTestHooks

func run_setup(lines: PackedStringArray) -> PackedStringArray:  # may await
	var failed := PackedStringArray()
	for l in lines:
		if not MyConsole.run(l):
			failed.append("%s: unknown command" % l)
	return failed

func scene_ready() -> bool:                 # waited for before the setup, 10 s at most
	return not ht.get_tree().current_scene.loading

func hide_for_shot() -> Array:              # more canvas items to hide for the screenshot
	return []
```

The base hooks don't run setup lines. They report each one instead.

## Check

```powershell
godot --headless --path demo --script res://tools/check_hand_tests.gd
```
