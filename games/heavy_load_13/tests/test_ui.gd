extends SceneTree
## The real Main scene with Heavy 13, 7 players on one device, played with real clicks:
##   godot --headless --path . --script games/heavy_load_13/tests/test_ui.gd

var failures := 0
var main: Control

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func click_control(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event)
		await process_frame

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# it's in the picker, with 3 to 7 players and 7 by default")
	var descriptor := GameRegistry.find(&"heavy_load_13")
	check(main.title_screen.card_for(&"heavy_load_13") != null, "listed on the title screen")
	main.select_game(descriptor)
	check(main.settings.player_count == 7 and descriptor.min_players == 3 and descriptor.max_players == 7, "default 7 players")
	main._show_options()
	check(main.option_screen.control_for(&"random_token") is CheckButton and main.option_screen.control_for(&"clear_each_round") is CheckButton, "its two variant options are generated")
	main._show_title()

	print("# a full hot-seat match, with real clicks")
	main._start_local_game()
	await process_frame
	await process_frame
	var s: HeavyLoad13Screen = main.game_screen
	check(s != null and s.visible, "game screen built")
	check(s.panels.size() == 7 and s.roster.get_child_count() == 7, "7 players on the roster")
	check(s.scale_views.size() == 3, "3 scales")
	await process_frame
	var left_rect: Rect2 = s.left_column.get_global_rect()
	var right_rect: Rect2 = s.action_bar.get_global_rect()
	check(absf(left_rect.size.x - 2.0 * s.right_column.size.x) < 4.0, "the left column is twice as wide as the turn column (2/3 and 1/3)")
	var scales_left := true
	for scale in s.scale_views.values():
		var rect: Rect2 = scale.get_global_rect()
		scales_left = scales_left and left_rect.encloses(rect) and rect.end.x <= right_rect.position.x
	check(scales_left, "the three scales sit in the left column, clear of the turn panel")
	var roster_rect: Rect2 = s.roster_scroll.get_global_rect()
	check(roster_rect.position.y >= left_rect.end.y - 1.0 and roster_rect.position.y >= right_rect.end.y - 1.0, "the player list sits under both columns")
	check(roster_rect.position.x <= left_rect.position.x + 1.0 and roster_rect.end.x >= right_rect.end.x - 1.0, "the player list spans the whole bottom")
	check(s.roster.get_combined_minimum_size().x <= s.roster_scroll.size.x, "all 7 players fit along the bottom without scrolling")
	for panel in s.panels:
		var icon_rect: Rect2 = panel.badge.icon.get_global_rect()
		var box_rect: Rect2 = panel.score_box.get_global_rect()
		var baseline := box_rect.position.y + ScoreStyle.ascent(panel.icon_size) * panel.badge.icon.scale.y
		check(box_rect.position.x < icon_rect.end.x and box_rect.end.x > icon_rect.end.x and absf(baseline - icon_rect.end.y) < 1.5, "seat %d: the score sits on the icon's bottom-right corner, on its bottom edge (not raised over the cube and coin)" % panel.seat)
		check(panel.score_label.text == str(s.game.players[panel.seat].score), "seat %d: the score box shows just the number" % panel.seat)
	check(not s.round_overlay.visible, "no pass-the-device cover")
	check(s.action_bar.pick_panel.visible, "Player 1's pick row is shown immediately")

	var steps := 0
	var rounds_seen := {}
	var secrecy_ok := true
	var game := s.game
	while game.phase != HeavyLoad13Game.Phase.MATCH_OVER and steps < 2500:
		while s.is_animating():   # a cube is flying, or a collapse is playing: the table is locked until it ends
			await process_frame
		steps += 1
		rounds_seen[game.round_number] = true
		if game.phase == HeavyLoad13Game.Phase.PICKING:
			if s.round_overlay.visible:
				# Behind the cover nothing about anyone's pick is on screen.
				for panel in s.panels:
					if (panel.coin_view.visible and panel.coin_view.kind != HeavyLoadCoin.HIDDEN) or (panel.cube_view.visible and panel.cube_view.weight >= 0):
						secrecy_ok = false
				s.round_overlay._accept_clicks_after = 0
				await click_control(s.round_overlay)
			elif s.action_bar.pick_panel.visible:
				if steps < 6:
					check(s.action_bar.get_global_rect().encloses(s.action_bar.pick_panel.get_global_rect()), "picking: cards, coins and Lock in fit inside the shortened box")
				var card_button: Button = null
				for button in s.action_bar.pick_panel.cube_buttons:
					if not button.disabled:
						card_button = button
						break
				await click_control(card_button)
				var coin_choices: Array = []
				for kind in HeavyLoad13Game.COIN_KINDS:
					if s.action_bar.pick_panel.coin_views[kind][0].enabled:
						coin_choices.append(kind)
				await click_control(s.action_bar.pick_panel.coin_views[coin_choices[steps % coin_choices.size()]][0])
				check(not s.action_bar.pick_panel.lock_button.disabled, "round %d: lock-in unlocks once a card and a coin are chosen" % game.round_number) if steps < 3 else null
				await click_control(s.action_bar.pick_panel.lock_button)
			else:
				check(false, "picking but neither a cover nor a pick row is showing")
				break
		elif game.phase == HeavyLoad13Game.Phase.PLACING:
			check(not s.round_overlay.visible and s.action_bar.place_panel.visible, "placing: everything is public, no cover") if steps < 20 and game.queue.size() == 7 else null
			if steps % 25 == 0:
				pass
			var target: Control = null
			if steps % 4 == 0 and s.action_bar.place_panel.pass_button.visible:
				target = s.action_bar.place_panel.pass_button
			else:
				for scale in HeavyLoad13Game.SCALES:
					if s.scale_views[scale].clickable and target == null:
						target = s.scale_views[scale]
			await click_control(target)
		elif game.phase == HeavyLoad13Game.Phase.ROUND_OVER:
			var finished_round := game.round_number
			var summary: RoundSummaryScreen = main.round_summary_screen
			check(s.visible and not summary.visible and not s.action_bar.continue_button.visible, "round %d: the finished table stays up, with no Next round button" % finished_round) if finished_round == 1 else null
			while s.is_animating():   # the last cube may still be flying or a collapse still playing
				await process_frame
			await create_timer(HeavyLoad13Screen.SUMMARY_DELAY + 0.2).timeout
			check(summary.visible and not s.visible, "round %d: the round summary appears by itself after the delay" % finished_round)
			var summary_ok := summary.seats.size() == 7
			for seat in summary.seats.size():
				summary_ok = summary_ok and summary.seats[seat].score_label.text == str(summary._entries[seat]["previous_score"]) \
					and summary.seats[seat].icon.texture == main.controller.look.icon(seat)
			check(summary_ok, "round %d: the summary shows all 7 icons, each with its score box (the old scores first)" % finished_round)
			if not summary.is_ready_to_continue():
				await summary.animation_finished
			var final_ok := true
			for seat in summary.seats.size():
				final_ok = final_ok and summary.seats[seat].score_label.text == str(game.players[seat].score)
			check(final_ok, "round %d: after the animation every box shows the new score" % finished_round)
			await click_control(summary)
			check(s.visible and not summary.visible, "round %d: a click anywhere brings the table back" % finished_round)
			check(game.phase == HeavyLoad13Game.Phase.PICKING and game.round_number == finished_round + 1, "round %d: ...on the next round" % finished_round)
	check(secrecy_ok, "no coin or number was visible behind a cover")
	check(game.phase == HeavyLoad13Game.Phase.MATCH_OVER, "the match finished after %d clicked steps" % steps)
	check(rounds_seen.size() == 14, "all 14 rounds were played")
	# After the last round the summary screen shows the final scores; a click then brings the winner screen.
	var results: RoundSummaryScreen = main.round_summary_screen
	while s.is_animating():
		await process_frame
	await create_timer(HeavyLoad13Screen.SUMMARY_DELAY + 0.2).timeout
	check(results.visible and not s.visible and not s.round_overlay.visible, "the final results use the summary screen, not the old overlay")
	check(results.title_label.visible and results.title_label.text == main.FINAL_SUMMARY_TITLE, "the last summary says it is the final scores: " + results.title_label.text)
	check(results.seats.size() == 7, "the final results show all 7 players")
	if not results.is_ready_to_continue():
		await results.animation_finished
	var results_ok := true
	for seat in results.seats.size():
		results_ok = results_ok and results.seats[seat].score_label.text == str(game.players[seat].score)
	check(results_ok, "every score box shows the final score")
	check(results.hint_label.text == RoundSummaryScreen.CONTINUE_HINT, "the hint says to click to continue")
	var total_penalty := 0
	for score in game.scores:
		total_penalty -= score
	var on_scales := 0
	for scale in HeavyLoad13Game.SCALES:
		on_scales += game.scales[scale].size()
	check(total_penalty + on_scales == 98, "98 cubes: %d taken + %d on the scales" % [total_penalty, on_scales])

	await click_control(results)
	await process_frame
	var winners: WinnerScreen = main.winner_screen
	check(winners.visible and main.screens.current_screen() == &"winner", "a click brings the winner screen")
	check(winners.title_label.text == s._results_title(), "titled with who won: " + winners.title_label.text)
	check(winners.shown.size() == 3, "it shows the top three")
	var sizes_shrink: bool = winners.shown[0]["place"] <= winners.shown[1]["place"] and winners.shown[1]["place"] <= winners.shown[2]["place"]
	check(sizes_shrink, "best first, left to right")
	var best_score := -9999
	for seat in game.player_count:
		best_score = maxi(best_score, game.players[seat].score)
	check(game.players[winners.shown[0]["seat"]].score == best_score, "the one on the left has the best score")
	check((winners.shown[0]["icon"] as TextureRect).size.x > (winners.shown[2]["icon"] as TextureRect).size.x or winners.shown[0]["place"] == winners.shown[2]["place"],
		"the winner is drawn bigger than third place")
	check((winners.shown[0]["wreath"] as TextureRect).texture == RankBadge.texture(RankBadge.Kind.GOLD), "the winner wears the gold wreath")
	check(not winners.is_ready_to_continue(), "clicks wait for it to finish appearing")
	winners.finish_now()
	await click_control(winners)
	await process_frame
	check(main.title_screen.visible and main.game_screen == null, "clicking the winner screen returns to the title")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
