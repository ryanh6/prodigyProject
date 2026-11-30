extends SceneTree
## Overlays (the pause menu, the Card Chess draft) drop in from the top and slide back up:
##   godot --headless --path . --script tests/test_slide_overlay.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))
	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_local_game()
	await process_frame
	await process_frame
	var pause: PauseScreen = main.pause_screen
	var screens: ScreenManager = main.screens

	print("# the pause menu comes in from the top")
	check(not pause.visible and not screens.is_overlay_visible(&"pause"), "hidden to begin with")
	main._open_pause()
	check(pause.visible and pause.is_open() and screens.is_overlay_visible(&"pause"), "open straight away")
	check(pause.position.y <= -pause.size.y + 1.0, "it starts fully above the screen (y = %.0f)" % pause.position.y)
	await wait(SlideOverlay.SLIDE_IN_TIME / 2.0)
	check(pause.position.y < 0.0 and pause.position.y > -pause.size.y, "half way down part way through (y = %.0f)" % pause.position.y)
	await pause.opened
	check(pause.position.y == 0.0, "it rests at the top-left of the screen once in")

	print("# unpausing sends it back up")
	main._close_pause()
	check(pause.visible and not pause.is_open() and not screens.is_overlay_visible(&"pause"), "still drawn while sliding, but no longer open")
	await wait(SlideOverlay.SLIDE_OUT_TIME / 2.0)
	check(pause.position.y < 0.0 and pause.visible, "moving up (y = %.0f)" % pause.position.y)
	await pause.closed
	check(not pause.visible and pause.position.y == 0.0, "hidden at the end, ready to open again")

	print("# the Escape key toggles it, even mid-slide")
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	main._unhandled_input(esc)
	check(screens.is_overlay_visible(&"pause"), "Escape opens")
	await wait(0.1)
	main._unhandled_input(esc)
	check(not screens.is_overlay_visible(&"pause") and pause.visible, "Escape during the slide in starts the slide out")
	await wait(0.1)
	main._unhandled_input(esc)
	check(pause.is_open(), "Escape during the slide out opens it again")
	await pause.opened
	check(pause.position.y == 0.0 and pause.visible, "...and it comes to rest")

	print("# leaving the match hides it at once, with nothing left animating")
	main._leave_match()
	check(not pause.visible and pause.position.y == 0.0, "no slide when the whole screen is swapped")
	await wait(SlideOverlay.SLIDE_IN_TIME + 0.1)
	check(not pause.visible and main.title_screen.visible, "stays hidden")

	print("# the same behaviour in Black and White's match (a different game, same pause menu)")
	var bw := GameRegistry.find(&"black_and_white")
	main.select_game(bw)
	main._start_local_game()
	await process_frame
	await process_frame
	main._open_pause()
	check(pause.is_open() and pause.position.y < 0.0, "pause slides in during a Black and White match")
	await pause.opened
	main._close_pause()
	await pause.closed
	check(not pause.visible, "and back out")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
