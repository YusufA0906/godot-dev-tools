# Dev State (Godot 4.8 add-on)

Saves and restores "where I am" in a running game. It also keeps the last log lines in memory. It's the shared piece for the bug report, play from here, hand tests and input replay add-ons.

## Install

1. Copy `addons/dev_state/` into your project.
2. Turn it on in Project Settings → Plugins. That adds the `DevState` autoload and these settings:

| Setting | Default | What |
|---|---|---|
| `dev_state/hooks_script` | `""` | your `DevStateHooks` script (see Hooks) |
| `dev_state/launch_flag` | `--dev-console` | an exported build runs DevState only with this argument |
| `dev_state/log_lines` | `500` | how many log lines DevLog keeps |

DevState runs in the editor, or in an exported build started with the launch flag. Otherwise it does nothing.

## Use

```gdscript
var state := DevState.capture()          # {"dev_state": 1, "time", "scene", "game": {...}}
DevState.save("before_jump")             # user://dev_states/before_jump.json
await DevState.restore_file("before_jump")
await DevState.restore(state)            # loads state.scene if another is running, waits, restores
DevState.set_start(state)                # the next run of the game starts here
DevLog.text(100)                         # the last 100 log lines
```

- `restored(ok)` is emitted after each restore.
- If `user://dev_state_start.json` exists when the game starts, it is restored and then deleted.

## Hooks

The base `DevStateHooks` saves the current camera's `global_transform`. To save your game's own state, extend it and name your script in `dev_state/hooks_script`:

```gdscript
extends DevStateHooks

func capture() -> Dictionary:            # anything JSON holds; vec()/xform() for vectors
	return {"player": vec(player().global_position), "level": current_level}

func restore(game: Dictionary) -> bool:  # may await; return when playable
	player().global_position = to_vec(game["player"])
	return true

func ready_to_restore() -> bool:         # DevState waits for this (10 s at most)
	return player() != null

func scene_for(state: Dictionary) -> String:
	return state["scene"]
```

`ds` is the DevState node. The static helpers are `vec()`, `to_vec()`, `xform()` and `to_xform()`.

## DevLog

`DevLog extends Logger` (`OS.add_logger`). It keeps prints, `[stderr]` lines, and errors and warnings with their place, in a ring buffer that any thread can write to. Read it with `DevLog.lines(n)`, `DevLog.text(n)` and `DevLog.clear()`.

## Check

```powershell
godot --headless --path demo --script res://tools/check_dev_state.gd
```
