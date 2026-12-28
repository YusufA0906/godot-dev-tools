# Input Replay (Godot 4.8 add-on)

Records input from a saved Dev State and plays it back tick by tick, so the same walk or flight can run again for speed tests and bug reproduction. Checkpoints show how far the replay drifted from the recording.

- **Ctrl+F9** starts and stops a recording.
- **Ctrl+Shift+F9** replays the last one.

It needs the **Dev State** add-on, which provides the start state.

## How it works

A recording starts with `DevState.capture()`. On every physics tick it then stores:

- the input events the window got (mouse motion summed),
- the strength of every InputMap action that changed, so actions set by code (Steam Input, for example) replay too,
- and, every `checkpoint_every` ticks, where the player is, from `ReplayHooks.probe()`.

Recordings are saved as `user://replays/<name>.replay` (JSON lines).

A replay restores the Dev State, then feeds the events back with `Input.parse_input_event()` and the actions with `action_press` / `action_release`. At the end it reports how far each checkpoint drifted. With `snap` on, it puts the player back at each checkpoint instead.

It replays the same inputs but doesn't make the game fully deterministic: physics and frame times can drift. Run replays with `--fixed-fps 60` to keep the frame steps the same.

## Install

Copy `addons/input_replay/` and `addons/dev_state/`, then turn both on in Project Settings → Plugins. That adds the `InputReplay` autoload and these settings:

| Setting | Default | What |
|---|---|---|
| `input_replay/hooks_script` | `""` | your `ReplayHooks` script (optional) |
| `input_replay/key` | F9 | the key (Ctrl to record, Ctrl+Shift to replay) |
| `input_replay/dir` | `user://replays` | where recordings go |
| `input_replay/checkpoint_every` | 60 | ticks between checkpoints |
| `input_replay/launch_flag` | `--dev-console` | lets an exported build use it |

## Fitting it to a game

The base `ReplayHooks` works anywhere: a checkpoint is the current camera's position, and snapping moves that camera. Extend it and point `input_replay/hooks_script` at your script to:

- `probe()`: say where the player is, in a frame that doesn't move (useful with a floating origin or a turning planet),
- `drift(a, b)`: metres between two probes (`INF` if they can't be compared),
- `snap(p)`: put the player back where probe `p` was,
- `ready()`: say when the restored start can take input (a landing done, a scene settled). The replay waits up to 30 s for it.

## From code

```gdscript
InputReplay.record("my_run")        # "" = the date and time
var path := InputReplay.stop()      # saves; returns the path
InputReplay.play(path, {"snap": false})
InputReplay.finished.connect(func(report): print(report))
```
