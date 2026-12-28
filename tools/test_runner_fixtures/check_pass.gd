extends SceneTree
## A stand-in check for check_test_runner: prints its args and the fresh-file
## variable, then passes.
func _initialize() -> void:
	print("args=", ",".join(OS.get_cmdline_user_args()))
	print("fresh=", OS.get_environment("TEST_RUNNER_FRESH"))
	print("ok   one")
	print("RESULT PASS (0 failed)")
	quit(0)
