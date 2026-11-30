extends SceneTree
## The real Main scene with Equation Tower, 3 players on one device, played with real clicks: buzzers, the declare
## stepper, picking blocks up and putting them on stands, Flip, the round summaries and the final results:
##   godot --headless --path . --script games/equation_tower/tests/test_ui.gd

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


func _init() -> void:
	run.call_deferred()


func screen() -> EquationTowerScreen:
	return main.game_screen


func settle() -> void:
	for i in 3:
		await process_frame
	while screen() != null and screen().is_animating():
		await process_frame


func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	MatchHistory.recording_enabled = false
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# it's in the picker, with 2 to 6 players and 4 by default")
	var descriptor := GameRegistry.find(&"equation_tower")
	check(main.title_screen.card_for(&"equation_tower") != null, "listed on the title screen")
	main.select_game(descriptor)
	check(main.settings.player_count == 4 and descriptor.min_players == 2 and descriptor.max_players == 6, "4 players by default, 2 to 6")
	main._show_options()
	check(main.option_screen.control_for(&"target_score") != null and main.option_screen.control_for(&"buzz_seconds") != null \
		and main.option_screen.control_for(&"reshuffle_each_round") is CheckButton, "its options are generated")
	main._show_title()

	print("# six players fit")
	main.settings.set_value(SettingsSchema.PLAYERS_KEY, 6)
	main._start_local_game()
	await settle()
	var s := screen()
	check(s.roster.seats.size() == 6 and s.buzzers.size() == 6, "six seats, six buzzers")
	check(s.roster.get_combined_minimum_size().x <= s.roster_scroll.size.x, "all six fit along the bottom without scrolling")
	var under := true
	for seat in 6:
		var icon: Rect2 = s.roster.seats[seat].badge.icon.get_global_rect()
		var buzzer: Rect2 = s.buzzers[seat].get_global_rect()
		under = under and buzzer.position.y > icon.position.y + icon.size.y * 0.5 and absf(buzzer.get_center().x - icon.get_center().x) < 2.0
	check(under, "every buzzer sits right under its player, like a hand")
	main._leave_match()
	await settle()

	print("# a whole hot-seat match, 3 players, first to 3")
	main._show_title()
	main.settings.set_value(SettingsSchema.PLAYERS_KEY, 3)
	main.settings.set_value(&"target_score", 3)
	main._start_local_game()
	await settle()
	s = screen()
	var game := s.game
	check(s != null and s.visible and game.player_count == 3, "game screen built")
	var left: Rect2 = s.left_column.get_global_rect()
	var right: Rect2 = s.right_column.get_global_rect()
	var stands_inside := true
	for view in s.stand_views:
		stands_inside = stands_inside and left.encloses(view.get_global_rect())
	check(stands_inside and left.end.x <= right.position.x, "the four stands sit in the left column, the clock and controls on the right")
	check(s.roster_scroll.get_global_rect().position.y >= left.end.y - 1.0, "the players run along the bottom")
	check(s.target_panel.target_label.text == str(game.target) and s.target_panel.height_label.text == str(game.height), "the plaques show the target and the floors")
	check(s.dial.tracked() == s.window_clock and s.window_clock.is_counting() and absf(s.window_clock.time_left() - 300.0) < 2.0, "the clock is counting down five minutes")
	check(s.buzzers.all(func(b: Buzzer) -> bool: return b.enabled) and s.buzzers[0].hotkey == KEY_1 and s.buzzers[2].hotkey == KEY_3, "every buzzer works on a shared device (keys 1-3)")
	check(not s.declare_panel.visible and not s.solve_panel.visible, "no controls until someone buzzes")

	var rounds := 0
	var built := 0
	var steals := 0
	var voids := 0
	var checked_flip := false
	var checked_declare := false
	var guard := 0
	while not game.is_match_over() and guard < 60:
		guard += 1
		rounds += 1
		await settle()
		var round_index := game.round_number
		var plan: Array = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers, 2)
		var first := (round_index - 1) % 3
		if round_index == 2:
			# Nobody buzzes: the clock runs out (sped up) and the round is void.
			GameTimer.time_scale = 2000.0
			while game.phase == EquationTowerGame.Phase.OPEN:
				await process_frame
			GameTimer.time_scale = 1.0
			await settle()
			check(game.result["outcome"] == EquationTowerGame.OUTCOME_NO_BUZZ, "round 2: nobody buzzed, the clock ran out: a void round")
			voids += 1
		else:
			await click_control(s.buzzers[first])
			await settle()
			check(game.phase == EquationTowerGame.Phase.DECLARING and game.declaring_player == first, "round %d: Player %d's buzzer gives them the floor" % [round_index, first + 1]) if round_index <= 3 else null
			if not checked_declare:
				checked_declare = true
				check(s.declare_panel.visible and s.dial.tracked() == s.declare_clock and s.window_clock.is_paused(), "the stepper comes up, the 20-second clock runs, the window clock waits")
				check(s.buzzers[first].lit and not s.buzzers[(first + 1) % 3].enabled, "their buzzer is lit; nobody else can buzz")
			var steal := round_index % 2 == 1 and plan.size() >= 1
			await _declare(s, plan.size() + (2 if steal else 0))
			await settle()
			if steal:
				var thief := (first + 1) % 3
				check(game.phase == EquationTowerGame.Phase.BIDDING and s.buzzers[thief].enabled and not s.buzzers[first].enabled, "round %d: the others may undercut, the declarer may not" % round_index)
				await click_control(s.buzzers[thief])
				await settle()
				check(s.declare_panel.highest == plan.size() + 1, "the stepper only offers fewer moves (at most %d)" % (plan.size() + 1))
				await _declare(s, plan.size())
				await settle()
				check(s.roster.seats[thief].line(0).text == "%d move%s" % [plan.size(), "" if plan.size() == 1 else "s"], "the undercut shows under the thief's buzzer")
				steals += 1
			# Nobody else undercuts: let the two minutes run out quickly.
			GameTimer.time_scale = 500.0
			while game.phase == EquationTowerGame.Phase.BIDDING:
				await process_frame
			GameTimer.time_scale = 1.0
			await settle()
			check(game.phase == EquationTowerGame.Phase.SOLVING and s.solve_panel.visible, "round %d: the clock ran out, the lowest declarer builds" % round_index) if round_index <= 3 else null
			for step in plan:
				if game.phase != EquationTowerGame.Phase.SOLVING:
					break
				var stand := int(step["stand"])
				var view: EquationStandView = s.stand_views[stand]
				if String(step["type"]) == "move":
					var block := view.block_view(int(step["index"]))
					await click_control(block)
					await click_point(s.stand_views[int(step["to"])].get_global_rect().position + Vector2(3, 3))
				else:
					var size := game.stands_model.height(stand)
					await click_control(view.block_view(size - int(step["count"])))
					if not checked_flip:
						checked_flip = true
						check(s.solve_panel.flip_button.text == "Flip top %d" % int(step["count"]), "Flip offers to turn the picked group over")
					await click_control(s.solve_panel.flip_button)
				await settle()
			check(game.result.get("outcome", "") == EquationTowerGame.OUTCOME_SOLVED, "round %d: built in %d clicked moves" % [round_index, plan.size()])
			built += 1
		await settle()
		var summary: RoundSummaryScreen = main.round_summary_screen
		await create_timer(EquationTowerScreen.SUMMARY_DELAY + 0.3).timeout
		if game.is_match_over():
			break
		check(summary.visible and not s.visible, "round %d: the round summary comes in by itself" % round_index) if round_index <= 3 else null
		if not summary.is_ready_to_continue():
			await summary.animation_finished
		var shows_scores := true
		for seat in 3:
			shows_scores = shows_scores and summary.seats[seat].score_label.text == str(game.scores[seat])
		check(shows_scores, "round %d: the summary shows the new scores" % round_index) if round_index <= 3 else null
		await click_control(summary)
		await settle()
		check(s.visible and game.round_number == round_index + 1 and game.phase == EquationTowerGame.Phase.OPEN, "round %d: a click starts the next round" % round_index) if round_index <= 3 else null
	check(game.is_match_over() and game.scores.max() >= 3, "the match ended when someone reached 3 (%d rounds: %d built, %d steals, %d void)" % [rounds, built, steals, voids])
	var results: RoundSummaryScreen = main.round_summary_screen
	check(results.visible and results.title_label.text == s._results_title(), "the final results are titled with the winner: " + results.title_label.text)
	if not results.is_ready_to_continue():
		await results.animation_finished
	await click_control(results)
	await process_frame
	check(main.title_screen.visible and main.game_screen == null, "clicking the results returns to the title")
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


## Steps the declare panel to `moves` with its buttons, then presses Declare.
func _declare(s: EquationTowerScreen, moves: int) -> void:
	var panel := s.declare_panel
	var guard := 0
	while panel.moves != moves and guard < 30:
		guard += 1
		await click_control(panel.plus_button if panel.moves < moves else panel.minus_button)
	await click_control(panel.declare_button)
