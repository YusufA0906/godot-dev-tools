extends SceneTree
## A stand-in check for check_test_runner: one FAIL line.
func _initialize() -> void:
	print("ok   one")
	print("FAIL two")
	print("RESULT FAIL (1 failed)")
	quit(1)
