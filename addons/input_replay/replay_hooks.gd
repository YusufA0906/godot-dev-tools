class_name ReplayHooks
extends RefCounted
## How Input Replay fits a game. This base works anywhere: a checkpoint is
## the current camera's position, and snapping moves that camera. A game
## extends it (project setting input_replay/hooks_script) to measure where
## the player is in a frame that doesn't move (a floating origin, a turning
## planet) and to snap the player. See addons/input_replay/README.md.

## The InputReplay autoload.
var replay: Node


## True once the restored start can take input (a landing done, a scene
## settled). Replay waits for it (30 s at most) before the first tick.
func ready() -> bool:
	return true


## Where the player is now: {"pos": [x, y, z], "frame": what pos is relative
## to}. Two probes with the same frame can be compared.
func probe() -> Dictionary:
	var cam := replay.get_viewport().get_camera_3d()
	return {"pos": DevStateHooks.vec(cam.global_position), "frame": "world"} if cam else {}


## Metres between two probes (INF if they can't be compared).
func drift(a: Dictionary, b: Dictionary) -> float:
	if a.is_empty() or b.is_empty() or a.get("frame") != b.get("frame"):
		return INF
	return DevStateHooks.to_vec(a["pos"]).distance_to(DevStateHooks.to_vec(b["pos"]))


## Puts the player back where probe p was. False if it can't.
func snap(p: Dictionary) -> bool:
	var cam := replay.get_viewport().get_camera_3d()
	if cam == null or p.get("frame") != "world":
		return false
	cam.global_position = DevStateHooks.to_vec(p["pos"])
	return true
