extends SceneTree
## Characters and objects own their animations, and take their timing from Motion:
##   godot --headless --path . --script tests/test_motion.gd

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
	var host := Control.new()
	root.add_child(host)

	print("# Motion.glide runs 0 -> 1 in the shared glide time")
	var seen: Array[float] = []
	var tween := Motion.glide(host, func(progress: float) -> void: seen.append(progress))
	await tween.finished
	check(seen.size() > 2 and seen[seen.size() - 1] == 1.0, "ends on exactly 1.0 (%d steps)" % seen.size())
	check(is_equal_approx(Motion.hop_arc(0.0, 10.0), 0.0) and is_equal_approx(Motion.hop_arc(1.0, 10.0), 0.0) and is_equal_approx(Motion.hop_arc(0.5, 10.0), 10.0), "a hop starts and ends on the ground and peaks in the middle")

	print("# a Middle Race portrait glides itself (no arc, same time as every character)")
	var panel: MiddleRacePlayerPanel = load("res://games/middle_race/scenes/player_panel.tscn").instantiate()
	host.add_child(panel)
	await process_frame
	panel.position = Vector2(300, 200)
	panel.scale = Vector2(0.5, 0.5)
	var started := Time.get_ticks_msec()
	panel.glide_to(Vector2(0, 0))
	await wait(Motion.GLIDE_TIME / 2.0)
	check(panel.position.x < 300.0 and panel.position.x > 0.0, "part way there (x = %.0f)" % panel.position.x)
	check(is_equal_approx(panel.position.x / 300.0, panel.position.y / 200.0), "in a straight line")
	await wait(Motion.GLIDE_TIME)
	check(panel.position == Vector2.ZERO and panel.scale == Vector2.ONE, "arrives at the target at normal scale")
	panel.snap_to(Vector2(40, 40))
	check(panel.position == Vector2(40, 40), "snap_to is immediate")

	print("# Heavy 13's flying icon moves the same way, and follows its ends")
	var icon := FlyingIcon.new()
	host.add_child(icon)
	var end_spot := [Rect2(500, 400, 150, 150)]
	var events: Array[String] = []
	icon.fly(func() -> Rect2: return Rect2(0, 0, 82, 82), func() -> Rect2: return end_spot[0],
		func() -> void: events.append("up"), func() -> void: events.append("down"))
	check(not icon.in_the_air(), "not shown before the first step")
	await wait(Motion.GLIDE_TIME / 2.0)
	check(icon.in_the_air() and events == ["up"], "takes off on the first step")
	check(icon.position.x > 0.0 and icon.position.x < 500.0 and is_equal_approx(icon.position.y / icon.position.x, 0.8), "flies a straight line, with no arc (%s)" % str(icon.position))
	end_spot[0] = Rect2(100, 100, 150, 150)   # the layout moved mid-flight
	await wait(Motion.GLIDE_TIME)
	check(events == ["up", "down"], "lands once")
	check(icon.position.is_equal_approx(Vector2(100, 100)) and icon.size.is_equal_approx(Vector2(150, 150)), "lands on where the end is now %s" % str(icon.position))
	events.clear()
	icon.fly(func() -> Rect2: return Rect2(0, 0, 82, 82), func() -> Rect2: return Rect2(300, 300, 82, 82),
		func() -> void: events.append("up2"), func() -> void: events.append("down2"))
	await wait(Motion.GLIDE_TIME / 2.0)
	icon.fly(func() -> Rect2: return Rect2(0, 0, 82, 82), func() -> Rect2: return Rect2(0, 0, 82, 82),
		func() -> void: events.append("up3"), func() -> void: events.append("down3"))
	await wait(Motion.GLIDE_TIME * 1.5)
	check(events == ["up2", "down3"], "a new flight replaces one in progress, carrying on from where it is (%s)" % str(events))

	print("# a Card Chess piece hops and vanishes itself")
	var piece := PieceView.new()
	host.add_child(piece)
	piece.setup(1, 0, false)
	piece.set_piece_height(80.0)
	piece.position = Vector2(0, 100)
	piece.hop_to(Vector2(200, 100), 40.0)
	await wait(Motion.HOP_TIME / 2.0)
	check(piece.position.y < 100.0 - 20.0 and piece.position.x > 0.0, "rises in an arc part way (%s)" % str(piece.position))
	await wait(Motion.HOP_TIME)
	check(piece.position == Vector2(200, 100), "lands on the cell")
	var done := [false]
	var waiter := func() -> void:
		await piece.vanish()
		done[0] = true
	waiter.call()
	await wait(Motion.VANISH_TIME / 2.0)
	check(piece.modulate.a < 1.0 and piece.scale.x < 1.0, "shrinks and fades")
	await wait(Motion.VANISH_TIME)
	check(done[0] and not is_instance_valid(piece), "frees itself when done")

	print("# a piece removed mid-hop does not leave the board waiting")
	var doomed := PieceView.new()
	host.add_child(doomed)
	doomed.setup(2, 1, true)
	doomed.set_piece_height(80.0)
	var released := [false]
	var hopper := func() -> void:
		await doomed.hop_to(Vector2(200, 0), 10.0)
		released[0] = true
	hopper.call()
	await wait(0.05)
	doomed.queue_free()
	await wait(0.1)
	check(released[0], "the waiting caller is released when the piece leaves the tree")

	print("\nFAILURES: %d" % failures)
	quit(failures)
