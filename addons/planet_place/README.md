# Planet Place

An editor add-on for placing things on round worlds, where "down" changes everywhere. It adds a **Place** dock (right side) and clicks in the 3D view. There is no autoload.

## Tools

- **Drop:** pick a scene (type its path, or select it in the FileSystem and press Selected file). Pick Drop, then click the ground. The scene stands upright to the local up, turned at random about it (a toggle).
- **Scatter:** set the count, radius, minimum spacing, maximum slope, scale range and seed. Moving the mouse previews the dots; a click places them.
- **Settle base on the ground:** select a node. The tool samples the ground under its footprint (its meshes' box: 4 corners, 4 edge middles and the centre), sinks it to the lowest point and reports the biggest gap. The gap is how tall a foundation must be.
- **Re-align upright:** turns the selected nodes so their Y is the ground's up under them. Their facing and scale are kept.
- Placed nodes become children of the body that was hit, so they move with it. With no body, they go under the scene root.
- Every action can be undone (`EditorUndoRedoManager`).

## The ground: `SurfaceHooks`

```gdscript
func surface_at(from: Vector3, dir: Vector3, root: Node, max_len := 100000.0) -> Dictionary  # {point, up, body, note}
func ground_at(point: Vector3, root: Node) -> Dictionary
```

- **The base:** a physics ray against collision, with up = +Y. With no hit, it uses the y = 0 plane.
- **A round world:** extend `SurfaceHooks` and name the script in the project setting `planet_place/hooks_script`. Return up from the body's centre.
- The `note` shows by the cursor (e.g. "no collision built here").

## Code (no editor API, testable headless)

`PlanetPlace`:
- `hooks()`;
- `upright(up, yaw)`, `place_xform(hit, yaw, scale)`, `realign(xform, up)`;
- `scatter(center, root, count, radius, spacing, max_slope, seed, scale_min, scale_max)`;
- `slope_at(hit, root)`;
- `settle(xform, aabb, root)` → `{xform, sink, gap, samples}`;
- `local_aabb(node)`.

## Check

```powershell
godot --headless --path demo --script res://tools/check_planet_place.gd
```
