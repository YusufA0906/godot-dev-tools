# Photo Mode (Godot 4.8 add-on)

A photo mode for players, in any 3D project: press **F12**, the game stops, and you get a free camera near the view, a lens with depth of field, 60s film looks, the sun (or a game's time of day), frame guides, and photos up to 4× the screen, saved as PNG.

## Install

1. Copy `addons/photo_mode/` into the project (or `dev_tools.ps1 push <project>` from the master copy).
2. Project Settings → Plugins → turn **Photo Mode** on. That adds the `PhotoMode` autoload and the settings below.
3. Run the game and press **F12** in a 3D scene. It works in exported games too (it is for players).

A pause menu can open it with `PhotoMode.open()` (close the menu first). If the project has an input action `photo_mode`, that is the key; otherwise the setting `photo_mode/key`.

## Using it

- Hold the **right mouse button** to look; **WASD** move, **Q / E** down / up, **Shift** fast, **Alt** slow, the **wheel** (while looking) changes the speed; **Ctrl+R** back to the start view.
- The camera flies up to `max_distance` (30 m) from where it opened, and stops at anything on `collision_mask` (it slides along walls and ground). The bodies carrying the game's camera (the player's capsule) don't block it.
- The panel: focal length (35 mm film), roll, speed; depth of field (focus distance, in-focus depth, blur; **middle click** focuses on what is under the mouse); film look (presets and 11 sliders); the sun's height and turn (or the game's time of day); crop (16:9, 2.39:1, 1.85:1, 3:2, 4:3, 1:1, 4:5) and rule of thirds; photo size.
- **A controller** (Godot's pads, the first one connected): left stick moves, right stick looks, LT / RT down / up, L3 held fast, LB / RB speed; the D-pad moves round the panel (A presses); X takes the photo, Y hides the panel, R3 focuses on the middle, View puts the camera back, B closes. A game's `photo_mode` action opens it from a pad too; where the game has `menu_back` / `menu_clear` / `menu_reset` actions (e.g. sent by Steam Input) they close / take / hide as well.
- **Enter** takes the photo, **H** hides the panel, **Esc** or **F12** closes. Photos go to `save_dir` (`user://photos`).
- While open: the scene tree is paused (photo mode keeps running), the HUD (every canvas outside SubViewports) and the meshes carried by the game's camera (first-person arms) are hidden; everything is put back on close. `Engine.get_meta("photo_mode_open")` is true meanwhile.

## Big photos

2× and 4× photos are rendered in tiles of the screen's size (a frustum projection with an offset per tile), with 12 frames per tile for temporal effects to settle, then joined. The film look is worked out over the whole picture, so the vignette and grain don't repeat. Screen-edge effects (glow, SSR) can leave faint seams in very bright scenes.

## Settings (`photo_mode/*`)

| Setting | Default | What |
|---|---|---|
| `hooks_script` | "" | a script extending `PhotoHooks` (below) |
| `save_dir` | `user://photos` | where photos go |
| `max_distance` | 30.0 | metres the camera may fly from the start |
| `collision_mask` | 1 | what stops the camera (0: flies through everything) |
| `key` | F12 | the key, when there is no `photo_mode` action |

## Plugging a game in (`PhotoHooks`)

Extend `PhotoHooks`, override what differs, and name the script in `photo_mode/hooks_script`. `pm` is the PhotoMode autoload.

| Hook | Default | What |
|---|---|---|
| `can_open()` | a 3D camera exists | not in menus, loading screens... |
| `frame_node(cam)` | the current scene | what the camera hangs under (it moves with it, e.g. a planet) |
| `up_dir(cam)` | `Vector3.UP` | the camera's horizon (e.g. radial on a planet) |
| `world_begin()` / `world_end()` | pause / unpause the tree | keep some things running (a sky, a clock) |
| `begin_view(cam)` / `end_view()` | hide canvases and carried meshes | |
| `keeps_canvas(node)` | false | a canvas that is part of the look |
| `collision_exclude(cam)` | the camera's ancestor bodies | |
| `time_info()` / `set_time(v)` | none | a time slider: `{"section", "name", "min", "max", "step", "unit"}`, value = offset from opening; `set_time(0)` on close |
| `sun_light()` / `set_sun(height, turn)` | the first DirectionalLight3D | the sun sliders (shown when there is no time slider) |

## Files

| File | What |
|---|---|
| `photo_mode.gd` | the autoload: open / close, look, lens, tiled capture, saving, remembered choices (`user://photo_mode.cfg`) |
| `photo_camera.gd` | `PhotoCamera`: the free camera |
| `photo_panel.gd`, `photo_guides.gd` | the panel; crop bars, thirds, help, distance |
| `photo_looks.gd`, `film_look.gdshader` | the film looks and their presets |
| `photo_hooks.gd` | `PhotoHooks` |
