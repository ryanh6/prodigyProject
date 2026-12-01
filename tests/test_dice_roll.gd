extends SceneTree
## The die (Die, DieView) and the dice roll overlay:
##   godot --headless --path . --script tests/test_dice_roll.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(page)

	print("# the default die")
	var d6 := Die.d6()
	check(d6.sides == 6 and d6.marks == Die.Marks.PIPS and d6.face_shape() == Die.Shape.SQUARE, "a d6 is a square with pips")
	check(d6.body_color == Color.WHITE and d6.ink_color.v < 0.2, "white with black pips")
	check(d6.value(0) == 1 and d6.value(5) == 6 and d6.label(3) == "4", "faces are worth 1..6")
	var pips_ok := true
	for count in range(1, 10):
		pips_ok = pips_ok and Die.pip_layout(count).size() == count
	check(pips_ok, "every pip pattern from 1 to 9 has that many pips")
	check(Die.pip_layout(6).has(Vector2(-1, 0)) and not Die.pip_layout(6).has(Vector2.ZERO), "six is two columns of three")

	print("# rolling follows the RNG it is given")
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 42
	rng_b.seed = 42
	var same := true
	var seen_faces := {}
	for i in 300:
		var a := d6.roll(rng_a)
		same = same and a == d6.roll(rng_b)
		seen_faces[a] = true
	check(same, "the same seed rolls the same faces (so peers and replays agree)")
	check(seen_faces.size() == 6 and seen_faces.keys().min() == 0 and seen_faces.keys().max() == 5, "every face 0..5 comes up, nothing else")

	print("# other dice")
	check(Die.numbered(8).face_shape() == Die.Shape.TRIANGLE and Die.numbered(12).face_shape() == Die.Shape.PENTAGON
		and Die.numbered(10).face_shape() == Die.Shape.KITE and Die.numbered(20).face_shape() == Die.Shape.TRIANGLE,
		"d8 / d10 / d12 / d20 get their usual face shapes")
	check(Die.numbered(8).label(7) == "8" and Die.numbered(8).marks == Die.Marks.LABELS, "a d8 is numbered 1..8")
	var custom := Die.numbered(3)
	custom.face_labels = PackedStringArray(["Rock", "Paper", "Scissors"])
	custom.face_values = [&"rock", &"paper", &"scissors"]
	check(custom.label(1) == "Paper" and custom.value(2) == &"scissors", "a custom die has its own labels and values")

	print("# off in headless runs")
	var overlay := DiceRollOverlay.attach(page)
	check(not DiceRollOverlay.enabled, "headless runs skip the dice roll")
	check(overlay.die.sides == 6 and overlay.die.marks == Die.Marks.PIPS, "the overlay rolls a d6 unless told otherwise")
	await overlay.roll(2, "Player 1 rolls a 3!")
	check(not overlay.visible, "...so roll returns at once and nothing shows")

	print("# a roll")
	DiceRollOverlay.enabled = true
	Motion.speed_scale = 6.0
	var shown := {}
	var turned := [false]
	var done := [false]
	var run_roll := func() -> void:
		await overlay.roll(4, "Player 2 rolls a 5!")
		done[0] = true
	run_roll.call()
	await process_frame
	check(overlay.is_open(), "the overlay drops in")
	check(overlay.result_label.modulate.a < 0.01, "the result is hidden while the die rolls")
	while not overlay._landed and not done[0]:
		shown[overlay.die_view.face] = true
		turned[0] = turned[0] or absf(overlay.die_view.rotation) > 0.3
		await process_frame
	check(shown.size() >= 3, "the die shows several faces as it tumbles (%d)" % shown.size())
	check(turned[0], "and turns over as it goes")
	check(overlay.die_view.face == 4, "it lands on the rolled face")
	check(is_zero_approx(overlay.die_view.rotation), "square, not tilted")
	await process_frame
	var die_middle := overlay.die_view.get_global_rect().get_center().x
	check(absf(die_middle - page.size.x / 2.0) < 2.0, "it comes to rest in the middle of the screen (at %.0f)" % die_middle)
	await create_timer(0.3).timeout
	check(overlay.result_label.text == "Player 2 rolls a 5!" and overlay.result_label.modulate.a > 0.5, "then it says the result")
	var waited := 0.0
	while not done[0] and waited < 5.0:
		await create_timer(0.05).timeout
		waited += 0.05
	check(done[0] and not overlay.visible, "and the overlay goes away by itself")

	print("# another die, and the default result")
	done[0] = false
	var d8 := Die.numbered(8)
	var run_d8 := func() -> void:
		await overlay.roll(6, "", d8)
		done[0] = true
	run_d8.call()
	var biggest := 0
	while not overlay._landed:
		biggest = maxi(biggest, overlay.die_view.face)
		await process_frame
	check(overlay.die_view.die == d8 and overlay.die_view.face == 6, "a d8 lands on its rolled face")
	check(overlay.result_label.text == "Rolled 7!", "with no result text it says what it rolled")
	while not done[0]:
		await process_frame
	check(overlay.die.sides == 6, "the overlay's own die is unchanged afterwards")

	print("# a click once it has landed closes it early")
	Motion.speed_scale = 1.0
	done[0] = false
	var second := func() -> void:
		await overlay.roll(0, "You go first!")
		done[0] = true
	second.call()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	await create_timer(0.3).timeout
	overlay._gui_input(click)
	check(not overlay._skip_hold, "a click while it is still rolling does nothing")
	while not overlay._landed:
		await process_frame
	overlay._gui_input(click)
	waited = 0.0
	while not done[0] and waited < 1.2:
		await create_timer(0.05).timeout
		waited += 0.05
	check(done[0], "closed well before the hold was over (%.2fs)" % waited)
	check(overlay.die_view.face == 0, "this time it landed on the one")

	DiceRollOverlay.enabled = false
	Motion.speed_scale = 1.0
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
