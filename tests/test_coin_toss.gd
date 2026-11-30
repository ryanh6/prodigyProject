extends SceneTree
## The coin toss overlay (Card Chess and Black and White, round 1):
##   godot --headless --path . --script tests/test_coin_toss.gd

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

	print("# off in headless runs")
	var overlay := CoinTossOverlay.attach(page)
	check(not CoinTossOverlay.enabled, "headless runs skip the coin toss")
	await overlay.toss([PlayerInfo.icon_at(0), PlayerInfo.icon_at(1)], 0, "Player 1 goes first!")
	check(not overlay.visible, "...so toss returns at once and nothing shows")

	print("# a toss")
	CoinTossOverlay.enabled = true
	Motion.speed_scale = 6.0
	var faces := [PlayerInfo.icon_at(3), PlayerInfo.icon_at(7)]
	var seen := {}
	var done := [false]
	var run_toss := func() -> void:
		await overlay.toss(faces, 1, "Player 2 places first!")
		done[0] = true
	run_toss.call()
	await process_frame
	check(overlay.is_open(), "the overlay drops in")
	check(overlay.result_label.modulate.a < 0.01, "the result is hidden while the coin flies")
	await process_frame
	var coin_middle := overlay.coin.get_global_rect().get_center().x
	check(absf(coin_middle - page.size.x / 2.0) < 2.0, "the coin is in the middle of the screen, under the title (at %.0f)" % coin_middle)
	while not overlay._landed and not done[0]:
		seen[overlay.face.texture] = true
		await process_frame
	check(seen.has(faces[0]) and seen.has(faces[1]), "the coin shows both players' animals as it turns")
	check(overlay.face.texture == faces[1], "it lands on the winner's animal")
	await create_timer(0.3).timeout
	check(overlay.result_label.text == "Player 2 places first!" and overlay.result_label.modulate.a > 0.5, "then it says the result")
	var waited := 0.0
	while not done[0] and waited < 5.0:
		await create_timer(0.05).timeout
		waited += 0.05
	check(done[0] and not overlay.visible, "and the overlay goes away by itself")

	print("# a click once it has landed closes it early")
	Motion.speed_scale = 1.0
	done[0] = false
	var second_toss := func() -> void:
		await overlay.toss(faces, 0, "You go first!")
		done[0] = true
	second_toss.call()
	while not overlay._landed:
		await process_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	overlay._gui_input(click)
	waited = 0.0
	while not done[0] and waited < 1.2:
		await create_timer(0.05).timeout
		waited += 0.05
	check(done[0], "closed well before the hold was over (%.2fs)" % waited)
	check(overlay.face.texture == faces[0], "this time it landed on the other animal")

	print("# both games have one")
	for scene_path in ["res://games/card_chess/scenes/game_screen.tscn", "res://games/black_and_white/scenes/game_screen.tscn"]:
		var screen: Control = load(scene_path).instantiate()
		page.add_child(screen)
		await process_frame
		check(screen.coin_toss != null and screen.get_child(screen.get_child_count() - 1) == screen.coin_toss,
			"%s: the coin toss is the screen's last child (it covers everything)" % scene_path.get_file())
		screen.queue_free()

	CoinTossOverlay.enabled = false
	Motion.speed_scale = 1.0
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
