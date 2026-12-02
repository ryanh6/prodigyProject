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

	print("# every animal has a gold coin face")
	var missing := []
	for index in PlayerInfo.ICON_PATHS.size():
		if PlayerInfo.coin_face(PlayerInfo.icon_at(index)) == null:
			missing.append(PlayerInfo.ICON_PATHS[index].get_file())
	check(missing.is_empty(), "all %d animals have one %s" % [PlayerInfo.ICON_PATHS.size(), missing])
	check(PlayerInfo.coin_face(PlayerInfo.disc(Color.RED)) == null, "a coloured disc has none (it gets a plain face)")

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
	var stage_rect: Rect2 = overlay._stage.get_global_rect()
	check(overlay.coin.get_global_rect().position.y >= stage_rect.end.y, "the coin starts below the floor's front edge (hidden)")
	check(overlay.coin.shown_face() == 1, "...with the winner's face up, as it will land")
	var highest := INF
	var lowest_shadow := 1.0
	while not overlay._landed and not done[0]:
		seen[overlay.coin.shown_texture()] = true
		highest = minf(highest, overlay.coin.get_global_rect().position.y)
		lowest_shadow = minf(lowest_shadow, overlay._shadow.modulate.a)
		await process_frame
	check(seen.has(faces[0]) and seen.has(faces[1]), "the coin shows both players' animals as it turns")
	check(highest > stage_rect.position.y, "at the top of its rise it stays inside the stage")
	check(lowest_shadow < 0.4, "its shadow fades while it is high up")
	check(overlay.coin.shown_texture() == faces[1], "it lands on the winner's animal")
	check(overlay.coin.shown_art() != null and overlay.coin.shown_art() == PlayerInfo.coin_face(faces[1]), "...showing the winner's gold coin face")
	check(is_equal_approx(fposmod(overlay.coin.turn, 360.0), fposmod(TossCoin.rest_turn(1), 360.0)), "lying flat on the floor")
	var frames_waited := 0
	while frames_waited < 120 and not (is_equal_approx(overlay.coin.turn, 180.0) and overlay.coin.scale.x > 1.05):
		await process_frame
		frames_waited += 1
	check(is_equal_approx(overlay.coin.turn, 180.0) and overlay.coin.scale.x > 1.05,
		"then it stands back up, face-on and larger, showing the winner's face")
	check(overlay.coin.get_global_rect().position.y > overlay._stage.get_global_rect().position.y, "...still inside the stage")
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
	check(overlay.coin.shown_texture() == faces[0], "this time it landed on the other animal")
	check(is_equal_approx(overlay.coin.turn, 0.0), "...and stood up to show it")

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
