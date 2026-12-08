extends SceneTree
## The round visual (RoundTracker), the gold margin border (PageFrame / FrameLayout), and which games show rounds:
##   godot --headless --path . --script tests/test_round_tracker.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func labels(total: int, current: int) -> String:
	var tracker := RoundTracker.new()
	tracker.set_rounds(total, current)
	var text := ",".join(tracker.shown_labels())
	tracker.free()
	return text

func run() -> void:
	print("# which places are shown")
	check(labels(7, 4) == "R1,R2,R3,R4,R5,R6,R7", "seven rounds: all of them")
	check(labels(1, 1) == "R1", "one round: a single diamond")
	check(labels(9, 9) == "R1,R2,R3,R4,R5,R6,R7,R8,R9", "nine rounds: still all of them")
	check(labels(14, 7) == "R1,R2,R3,R4,R5,R6,R7,•••,R14", "14 rounds, round 7: the first page, then the last round")
	check(labels(14, 9) == "R1,•••,R8,R9,R10,R11,R12,R13,R14", "14 rounds, round 9: the first round, then the second page")
	check(labels(10, 9) == "R1,•••,R8,R9,R10", "10 rounds, round 9")
	check(labels(0, 0) == "", "no rounds: nothing")
	var tracker := RoundTracker.new()
	tracker.set_rounds(5, 9)
	check(tracker.current_round == 5, "the current round is clamped to the match")
	tracker.set_rounds(0, 0)
	check(not tracker.visible, "hidden for a match without a fixed number of rounds")
	tracker.free()

	print("# the margin border")
	for screen: Vector2 in [Vector2(1280, 720), Vector2(960, 720), Vector2(1920, 720), Vector2(720, 1280)]:
		var lines := PageFrame.line_rect(screen)
		var whole := Rect2(Vector2.ZERO, screen)
		check(whole.encloses(lines) and lines.size.x > screen.x * 0.85 and lines.size.y > screen.y * 0.85,
			"at %s the border is whole and hugs the edges (%s)" % [screen, lines])
		check(FrameLayout.inner_rect(screen, 15) == lines.grow(-15), "the page sits inside the lines at %s" % screen)

	print("# which games show rounds")
	var expected := {&"black_and_white": true, &"card_chess": true, &"cutline": true, &"gem_market_exchange": true,
		&"gradation": true, &"heavy_load_13": true, &"equation_tower": false, &"middle_race": false, &"otrio": true}
	for id: StringName in expected:
		var game := GameRegistry.find(id)
		if game == null:
			check(false, "%s is registered" % id)
			continue
		var screen := (load(game.screen_path) as PackedScene).instantiate() as GameScreenBase
		var has_round_track: bool = (screen.get_script() as GDScript).source_code.contains("func round_track(")
		check(has_round_track == expected[id], "%s %s the round visual" % [id, "shows" if expected[id] else "does not show"])
		check((screen.screen_round_tracker() != null) == expected[id],
			"%s %s the round visual on the game screen too" % [id, "has" if expected[id] else "has no"])
		screen.free()

	print("# every game screen has the same, shared round visual")
	for id: StringName in expected:
		if not expected[id]:
			continue
		var game := GameRegistry.find(id)
		var screen := (load(game.screen_path) as PackedScene).instantiate() as GameScreenBase
		var shown := screen.screen_round_tracker()
		check(shown != null and shown.scene_file_path == "res://scenes/core/round_tracker.tscn" and shown.get_parent() == screen,
			"%s instances the shared round_tracker.tscn, as a direct child of the screen" % id)
		screen.free()

	print("# where a game screen puts it: the middle half of the screen, at the top inside the frame")
	for screen_size: Vector2 in [Vector2(1280, 720), Vector2(720, 1280), Vector2(1920, 1080)]:
		var placed := RoundTracker.new()
		placed.set_rounds(9, 1)
		placed.place_on_screen(screen_size)
		var top := FrameLayout.inner_rect(screen_size, RoundTracker.SCREEN_FRAME_PADDING).position.y
		check(is_equal_approx(placed.position.x, screen_size.x * 0.25) and is_equal_approx(placed.position.x + placed.size.x, screen_size.x * 0.75)
			and is_equal_approx(placed.position.y, top) and placed.diamond_size == RoundTracker.SCREEN_DIAMOND_SIZE,
			"at %s it spans %d..%d at y %d" % [screen_size, int(placed.position.x), int(placed.position.x + placed.size.x), int(placed.position.y)])
		check(placed._spacing(9) * 8 + placed.diamond_size <= placed.size.x + 0.5, "nine rounds fit in it at %s" % screen_size)
		placed.free()

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
