extends SceneTree
## The real Main scene with Otrio, played with real clicks: the options (Points to win / Rounds follow "Win by"), the
## picker and the board on a shared device, keys 1-3, the player strip following the turn order, a full board into
## the round summary and the next round, the final results, a solo match against bots, and the turn timer:
##   godot --headless --path . --script games/otrio/tests/test_ui.gd

var failures := 0
var main: Control


func check(condition: bool, label: String) -> bool:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return condition


func click_point(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event)
		await process_frame


func click_control(control: Control) -> void:
	await click_point(control.get_global_rect().get_center())


func press_key(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event)
		await process_frame


func _init() -> void:
	run.call_deferred()


func screen() -> OtrioScreen:
	return main.game_screen as OtrioScreen


func settle() -> void:
	for i in 3:
		await process_frame
	while screen() != null and screen().is_animating():
		await process_frame


## Clicks the picker's ring of `size`, then the space `cell`.
func click_place(cell: int, size: int) -> void:
	var s := screen()
	await click_control(s.picker.chip(size))
	await click_control(s.board_view.cell_view(cell))
	await settle()


func wait_for(condition: Callable, frames: int = 600) -> bool:
	var count := 0
	while not condition.call() and count < frames:
		count += 1
		await process_frame
	return condition.call()


func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	MatchHistory.recording_enabled = false
	BotBrain.think_scale = 0.0
	Motion.speed_scale = 4.0
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# in the picker, 2 to 4 players, 4 by default; the options")
	var descriptor := GameRegistry.find(&"otrio")
	check(main.title_screen.card_for(&"otrio") != null, "listed on the title screen")
	main.select_game(descriptor)
	check(main.settings.player_count == 4 and descriptor.min_players == 2 and descriptor.max_players == 4, "4 players by default, 2 to 4")
	main._show_options()
	var options: Node = main.option_screen
	var points_row: Control = options.control_for(&"target_score").get_parent().get_parent()
	var rounds_row: Control = options.control_for(&"rounds").get_parent().get_parent()
	check(points_row.visible and not rounds_row.visible, "first to a score: Points to win shows, Rounds doesn't")
	var mode: OptionButton = options.control_for(&"match_mode")
	mode.select(1)
	mode.item_selected.emit(1)
	check(not points_row.visible and rounds_row.visible and main.settings.get_value(&"match_mode") == OtrioGame.MODE_ROUNDS,
		"fixed rounds: Rounds shows instead")
	check(options.control_for(&"turn_timer") is CheckButton, "the turn timer is offered")
	main.settings.set_value(&"rounds", 2)
	main._show_title()

	print("# a shared device: pick a ring, click a space")
	main._start_local_game()
	await settle()
	var s := screen()
	var game := s.game
	check(s.roster.seats.size() == 4 and s.hands.size() == 4, "four seats, each with their rings as their hand")
	check(s.roster.display_order() == game.play_order(), "the strip runs in the order they play: %s" % [s.roster.display_order()])
	var first := game.current_player()
	check(s.turn_panel.visible and s.turn_panel.seat == first and s.picker.colour == game.current_colour(), "the turn column shows whoever is up, with their rings")
	check(s.picker.choosable() == [0, 1, 2] and s.selected_size == OtrioBoard.LARGE, "every size can be picked; large is chosen to start")
	check(s.board_view.targets().size() == 9, "every space takes a large ring")
	await click_place(4, OtrioBoard.MEDIUM)
	check(game.board.slot(4, OtrioBoard.MEDIUM) == first and s.board_view.cell_view(4).shown_slots()[OtrioBoard.MEDIUM] == first,
		"the medium ring is in the centre, in the rules and on the board")
	check(s.hands[first][first].shown_stock() == [3, 2, 3], "their hand shows one medium ring fewer")
	check(game.current_player() == (first + 1) % 4 and s.roster.seats[game.current_player()].is_active(), "the next player is up and lifted in the strip")
	await press_key(KEY_2)
	check(s.selected_size == OtrioBoard.MEDIUM and not s.board_view.targets().has(4), "key 2 picks medium; the centre's medium slot is taken, so it isn't a target")
	await click_control(s.board_view.cell_view(4))
	await settle()
	check(game.board.slot(4, OtrioBoard.MEDIUM) == first and game.sequence == 1, "clicking a space with that slot taken does nothing")
	await press_key(KEY_1)
	await click_control(s.board_view.cell_view(4))
	await settle()
	check(game.board.slot(4, OtrioBoard.SMALL) == (first + 1) % 4, "key 1, then the centre: a small ring joins the medium one")

	print("# a full board, the round summary, the next round")
	var starter := game.first_index
	while game.phase == OtrioGame.Phase.PLAYING:
		var moves := game.legal_moves(game.current_colour())
		s.controller.submit({"type": "place", "player": game.current_player(), "cell": int(moves[0][0]), "size": int(moves[0][1])})
		await settle()
	check(game.phase == OtrioGame.Phase.ROUND_OVER and game.board.is_full(), "the board fills up")
	check(not s.turn_panel.visible and s.board_view.targets().is_empty(), "nobody is up between boards")
	var summary: RoundSummaryScreen = main.round_summary_screen
	check(await wait_for(func() -> bool: return summary.visible), "the round summary comes in by itself")
	check(summary.round_tracker.visible, "with the round visual (round 1 of 2) at the top")
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	var shows_scores := true
	for seat in 4:
		shows_scores = shows_scores and summary.seats[seat].score_label.text == str(game.scores[seat])
	check(shows_scores, "the summary shows the scores %s" % [game.scores])
	await click_control(summary)
	await settle()
	check(s.visible and game.round_number == 2 and game.board.free_count() == 27 and s.board_view.cell_view(4).shown_slots() == [-1, -1, -1],
		"a click starts round 2 on an empty board")
	check(game.first_index == (starter + 1) % 4 and s.roster.display_order() == game.play_order(), "the next player starts, and the strip moves round")
	check(s.screen_round_tracker().visible and s.screen_round_tracker().current_round == 2, "the round visual shows round 2 of 2")
	while game.phase == OtrioGame.Phase.PLAYING:
		var moves := game.legal_moves(game.current_colour())
		s.controller.submit({"type": "place", "player": game.current_player(), "cell": int(moves[0][0]), "size": int(moves[0][1])})
		await settle()
	check(game.is_match_over(), "after the last board the match is over")
	check(await wait_for(func() -> bool: return summary.visible and summary.title_label.text == main.FINAL_SUMMARY_TITLE),
		"the final scores come in")
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	var title := s._results_title()
	await click_control(summary)
	check(await wait_for(func() -> bool: return main.winner_screen.visible), "then the winner screen")
	check(main.winner_screen.title_label.text == title, "titled with the result: " + title)
	await wait_for(func() -> bool: return main.winner_screen.is_ready_to_continue())
	await click_control(main.winner_screen)
	check(await wait_for(func() -> bool: return main.title_screen.visible and main.game_screen == null), "and then back to the title")

	print("# solo against bots, first to 3")
	main.select_game(descriptor)
	main.settings.set_value(&"match_mode", OtrioGame.MODE_POINTS)
	main.settings.set_value(&"target_score", 3)
	main.settings.set_value(SettingsSchema.PLAYERS_KEY, 3)
	main._start_bot_game()
	await settle()
	s = screen()
	game = s.game
	check(s.local_player_id == 0 and s.controller.is_bot(1) and s.controller.is_bot(2), "this device is Player 1; Players 2 and 3 are bots")
	var guard := 0
	while not game.is_match_over() and guard < 400:
		guard += 1
		if game.phase == OtrioGame.Phase.ROUND_OVER:
			if summary.visible:
				if not summary.is_ready_to_continue():
					await summary.animation_finished
				await click_control(summary)
			await settle()
			await process_frame
			continue
		if game.current_player() == 0 and not s.is_animating():
			check(s.picker.colour == 0 and not s.picker.choosable().is_empty(), "my turn: my rings can be picked") if guard < 3 else null
			var moves := game.legal_moves(0)
			var pick: Array = moves[guard % moves.size()]
			await click_place(int(pick[0]), int(pick[1]))
		else:
			if guard < 3 and game.current_player() != 0:
				check(s.picker.choosable().is_empty() and s.board_view.targets().is_empty(), "a bot's turn: nothing to click")
			await process_frame
			await settle()
	check(game.is_match_over() and game.scores.max() >= 3, "the match ends when someone reaches 3 points %s" % [game.scores])
	check(await wait_for(func() -> bool: return summary.visible), "the final results come in")
	main._leave_match()
	await process_frame

	print("# the turn timer")
	main.select_game(descriptor)
	main.settings.set_value(SettingsSchema.PLAYERS_KEY, 4)
	main.settings.set_value(&"turn_timer", true)
	main.settings.set_value(&"turn_seconds", 10)
	main._start_local_game()
	await settle()
	s = screen()
	game = s.game
	var clock: TurnClock = s.clock
	check(await wait_for(func() -> bool: return clock.bar.visible and clock.timer.is_counting()), "the clock runs, and the line shows along the bottom")
	var serial := game.turn_clock_serial()
	var up := game.current_player()
	GameTimer.time_scale = 50.0
	check(await wait_for(func() -> bool: return game.turn_clock_serial() != serial), "out of time, the turn is played for them")
	GameTimer.time_scale = 1.0
	await settle()
	check(game.board.free_count() == 26 and clock.notice_label.text.begins_with("Time's up for %s" % PlayerInfo.display_name(up)),
		"a random ring was placed, and the notice says so: \"%s\"" % clock.notice_label.text)
	main._leave_match()
	Motion.speed_scale = 1.0
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
