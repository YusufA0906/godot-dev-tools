extends SceneTree
## Prints whether a native CinemaFrameWriter (motion blur) is in the project.


func _initialize() -> void:
	print("CINEMA_WRITER ", "native" if Engine.has_singleton(&"CinemaFrameWriter") else "png")
	quit(0)
