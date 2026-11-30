extends SceneTree
## The shared game clock (GameTimer), its stopwatch face (TimerDial) and the Buzzer:
##   godot --headless --path . --script tests/test_clock_and_buzzer.gd

var failures := 0


func check(condition: bool, label: String) -> bool:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return condition


func _init() -> void:
	run.call_deferred()


## A click as the GUI delivers it to a control that takes it (an ignoring control never gets one).
func click(control: Control) -> void:
	if control.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	control._gui_input(event)
	await process_frame


func press_key(buzzer: Buzzer, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	buzzer._unhandled_key_input(event)
	await process_frame


func run() -> void:
	root.get_window().size = Vector2i(800, 600)
	await _test_timer()
	await _test_dial()
	await _test_buzzer()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _test_timer() -> void:
	print("# GameTimer")
	var clock := GameTimer.new()
	root.add_child(clock)
	var ticks: Array = []
	var expired := [0]
	clock.ticked.connect(func(left: int) -> void: ticks.append(left))
	clock.expired.connect(func() -> void: expired[0] += 1)
	check(not clock.is_running() and clock.fraction_left() == 0.0, "a new clock isn't running")
	GameTimer.time_scale = 20.0
	clock.start(3.0)
	check(clock.is_running() and clock.is_counting() and clock.whole_seconds_left() == 3 and ticks == [3], "start: running, 3 seconds, one tick straight away")
	await create_timer(0.06).timeout
	check(clock.time_left() < 3.0 and clock.fraction_left() < 1.0, "it counts down")
	clock.pause()
	var held := clock.time_left()
	await create_timer(0.06).timeout
	check(clock.is_paused() and not clock.is_counting() and is_equal_approx(clock.time_left(), held), "paused: it holds where it was")
	clock.resume()
	await create_timer(0.3).timeout
	check(expired[0] == 1 and not clock.is_running() and clock.time_left() == 0.0, "it expires once, and stops")
	check(ticks.has(2) and ticks.has(1) and ticks.back() == 0, "a tick for every whole second, down to 0: %s" % str(ticks))
	clock.start(1.0)
	clock.stop()
	await create_timer(0.1).timeout
	check(expired[0] == 1 and not clock.is_running(), "a stopped clock never expires")
	clock.start(0.0)
	check(expired[0] == 2, "a clock started at 0 expires at once")
	check(GameTimer.format(299.2) == "5:00" and GameTimer.format(7.0) == "0:07" and GameTimer.format(-3.0) == "0:00", "written like a clock: 5:00, 0:07")
	Motion.speed_scale = 10.0
	GameTimer.time_scale = 1.0
	clock.start(60.0)
	await create_timer(0.1).timeout
	check(clock.time_left() > 59.5, "fast animations (Motion.speed_scale) don't speed up a game clock")
	Motion.speed_scale = 1.0
	clock.queue_free()


func _test_dial() -> void:
	print("# TimerDial")
	var dial := (load("res://scenes/core/timer_dial.tscn") as PackedScene).instantiate() as TimerDial
	root.add_child(dial)
	check(dial.time_text() == "--" and not dial.is_low(), "no clock: an empty face")
	var clock := GameTimer.new()
	root.add_child(clock)
	clock.start(125.0)
	dial.track(clock)
	check(dial.time_text() == "2:05" and dial.tracked() == clock, "it shows its clock's time")
	clock.start(8.0)
	check(dial.is_low(), "the last ten seconds are marked")
	dial.track(null)
	check(dial.time_text() == "--", "track(null) goes back to empty")
	dial.queue_free()
	clock.queue_free()
	await process_frame


func _test_buzzer() -> void:
	print("# Buzzer")
	var buzzer := (load("res://scenes/core/buzzer.tscn") as PackedScene).instantiate() as Buzzer
	root.add_child(buzzer)
	buzzer.position = Vector2(100, 100)
	await process_frame
	var hits := [0]
	buzzer.buzzed.connect(func() -> void: hits[0] += 1)
	await click(buzzer)
	check(hits[0] == 0 and buzzer.mouse_filter == Control.MOUSE_FILTER_IGNORE, "a disabled buzzer ignores clicks (they pass through)")
	buzzer.set_enabled(true)
	await click(buzzer)
	check(hits[0] == 1 and buzzer.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "an enabled buzzer is hit by a click")
	buzzer.hotkey = KEY_3
	await press_key(buzzer, KEY_3)
	check(hits[0] == 2, "...and by its key")
	await press_key(buzzer, KEY_4)
	check(hits[0] == 2, "another key does nothing")
	buzzer.set_enabled(false)
	await press_key(buzzer, KEY_3)
	check(hits[0] == 2, "a disabled buzzer ignores its key")
	buzzer.set_lit(true)
	await create_timer(0.1).timeout
	check(buzzer.lit and buzzer._glow > 0.0, "lit: it glows")
	buzzer.set_lit(false)
	check(not buzzer.lit and buzzer._glow == 0.0, "unlit: no glow")
	buzzer.press()
	await create_timer(0.03).timeout
	check(buzzer._press > 0.0 and hits[0] == 2, "press() only animates (no buzz)")
	check(buzzer.tooltip_text == "", "no hover text")
	buzzer.queue_free()
	await process_frame
