# Play From Here (Godot 4.8 add-on)

Starts the game with you where the 3D editor camera is, like Unreal's "play from here". The add-on is editor-only, with no autoload. It needs the **Dev State** add-on (`addons/dev_state/`), which restores the state when the game starts.

## Install

1. Copy `addons/play_here/` and `addons/dev_state/` into your project.
2. Turn both on in Project Settings → Plugins. That adds these settings:

| Setting | Default | What |
|---|---|---|
| `play_here/hooks_script` | `""` | your `PlayHereHooks` script (see Hooks) |
| `play_here/key` | `KEY_P` | the shortcut's key, pressed with Ctrl+Alt |

## Use

- **Start:** in the 3D editor, press **Ctrl+Alt+P**, or use **Play here → Play from here** in the 3D toolbar.
- **Options** in the same menu, kept per project:
  - **Clock:** the editor's time, or morning there (if your hooks support it).
  - **Start:** by height, walking or flying (if your hooks support it).

What happens:
1. The add-on builds a Dev State from the editor camera and the edited scene, and writes it to `user://dev_state_start.json`.
2. It plays the scene that your hooks name.
3. When the game starts, `DevState` restores that state and deletes the file.

With the base hooks, the edited scene plays and its current camera starts at the editor camera's transform.

Code (what the plugin calls; tests call it too):

```gdscript
var state := PlayHere.build_state(editor_cam.global_transform, edited_root, {"clock": "editor", "mode": "auto"})
PlayHere.write_start(state)
EditorInterface.play_custom_scene(state.scene)
```

## Hooks

```gdscript
extends PlayHereHooks

func state_from_camera(cam: Transform3D, edited_root: Node, options: Dictionary) -> Dictionary:
	# the game part of a Dev State, as your DevStateHooks.restore() reads it
	return {"level": edited_root.name, "player": DevStateHooks.vec(cam.origin)}

func scene_for(edited_root: Node) -> String:   # the scene to play
	return "res://main.tscn"

func describe(game: Dictionary) -> String:     # a line in the editor's output
	return "at %s" % [game.player]
```

## Check

```powershell
godot --headless --path demo --script res://tools/check_play_here.gd
```
