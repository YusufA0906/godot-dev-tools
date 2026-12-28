# Frame Budget (Godot 4.8 add-on)

**Ctrl+F10** in a running game shows the frame budget. Each system gets a bar for its share of the frame: CPU markers your game places, every node's `_process` and `_physics_process`, and the GPU frame split into passes. A bar is amber from 80 % of its budget and red over it. The overlay also counts hitches and can write the last 300 frames to CSV. Turned off, a marker costs about 0.2 µs.

## Install

Copy `addons/frame_budget/` and turn it on in Project Settings → Plugins. That adds the `BudgetOverlay` autoload and these settings. The markers, `FrameBudget`, are a static class, so no autoload is needed for them:

| Setting | Default | What |
|---|---|---|
| `frame_budget/hooks_script` | `""` | your `FrameBudgetHooks` script (optional) |
| `frame_budget/budget_file` | `res://frame_budget.cfg` | the rows. Without the file you get the frame, `_process` and `_physics_process` |
| `frame_budget/key`, `frame_budget/ctrl` | F10, true | the key |
| `frame_budget/launch_flag` | `--dev-console` | lets an exported build show it |
| `frame_budget/window` | 60 | frames the averages cover |

## Mark your systems

```gdscript
func _process(delta: float) -> void:
	FrameBudget.begin(&"ai")
	_think(delta)
	FrameBudget.end(&"ai")
```

- Markers are for the main thread.
- The same name can run many times in a frame: the times add up.
- Put begin / end around a call, not around a function body with early returns.
- `FrameBudget` is a static class (`frame_budget_marks.gd`), not the autoload, so any script can call it: one compiled before the autoloads exist (a `--script` tool that names your class) or a `@tool` script in the editor (where it does nothing).

## The budget file

```ini
[frame]
label="Frame (120 fps)"
budget=8.3
source="frame"

[gpu_opaque]
label="GPU opaque"
budget=3.5
source="gpu:m_pre_opaque,m_post_opaque"

[ai]
label="AI"
budget=1.0          ; source="marker" (the default): timed by begin / end with the row's name
```

| Source | Value each frame |
|---|---|
| `marker` | `begin`/`end` time for the row's name |
| `frame` | the frame's wall time |
| `process` / `physics` | every node's `_process` / `_physics_process` (first node to last; physics summed over the frame's ticks, not counting the physics engine's own step) |
| `gpu_total` | the main viewport's measured GPU time |
| `gpu:<a>,<b>` | GPU time between two marks: `vp_begin`, `m_pre_opaque`, `m_post_opaque`, `m_post_sky`, `m_pre_transparent`, `m_post_transparent`, `m_after_effects`, `vp_end` |
| `monitor:<ID>` | a `Performance` monitor in seconds, as ms. Godot's `TIME_*` monitors hold one value a second, so prefer `process` / `physics` |
| `hook` | `FrameBudgetHooks.values()[name]` |

**GPU marks:** while the overlay is open, the base hooks add `GpuMark` compositor effects, which only take timestamps and draw nothing. They go in the current camera's compositor, or else the scene's WorldEnvironment's. They're taken out when it closes. Override `compositor()`, `marks(on)` or `values()` in your hooks if your project needs that changed.

## Use

- **Ctrl+F10:** shows or hides the overlay.
- **Each bar:** the average ms over the window, the worst as a white tick, and the budget as a line. Text shows "avg / budget".
- **Header:** the frame time, fps, hitches (frames over 33 ms) and stutters (frames over twice the average).
- **Rows with no data** (GPU with no RenderingDevice, e.g. headless) show "—".
- **Code** (on the `BudgetOverlay` autoload):
  - `show_overlay(on)`, `collect(on)` (collect without the overlay);
  - `dump_csv(path := "")` (the last 300 frames → `user://frame_budget/<time>.csv`);
  - `stats` (name → avg, worst, budget, state), `frames`, `hitches`, `stutters`.
- **Godot's Debugger → Monitors** also shows `budget/<row>` while the overlay is open.

Cost while open: about 0.018 ms a frame, plus a 0.2 ms stats update 4 times a second (about 0.03 ms a frame in all).

## Check

```powershell
godot --headless --path demo --script res://tools/check_frame_budget.gd
```
