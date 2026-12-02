extends SceneTree
## One second after a round ends, a summary screen (every player's icon and score box on the match
## background) slides in from the right by itself; a click anywhere starts the next round and brings
## the game screen back in from the right. Run with slides on (headless runs normally swap instantly):
##   godot --headless --path . --script tests/test_round_summary.gd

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
	main.select_game(GameRegistry.find(&"heavy_load_13"))
	main._start_local_game()
	await process_frame
	await process_frame
	var s: HeavyLoad13Screen = main.game_screen
	var summary: RoundSummaryScreen = main.round_summary_screen
	var game := s.game
	main.screens.transitions_enabled = true
	var width: float = main.screens.size.x

	print("# play round 1 to its end")
	var guard := 0
	while game.phase != HeavyLoad13Game.Phase.ROUND_OVER and guard < 200:
		guard += 1
		while s.is_animating():   # the table ignores clicks while a cube is flying or a collapse is playing
			await process_frame
		if game.phase == HeavyLoad13Game.Phase.PICKING:
			var player := s._picker_id()
			var card := -1
			for n in 7:
				if game.players[player].has_card(n):
					card = n
					break
			var coin := "rainbow" if game.players[player].has_coin("rainbow") else "red"
			s._card = card
			s._coin = coin
			s._on_lock_pressed()
		elif game.phase == HeavyLoad13Game.Phase.PLACING:
			var actor := game.current_actor()
			game.legal_scales(actor)
			s._on_place_pressed(game.legal_scales(actor)[0])
	while s.is_animating():   # the last cube's flight (and any collapse) finishes before the summary's delay starts
		await process_frame
	check(game.phase == HeavyLoad13Game.Phase.ROUND_OVER, "round 1 finished")
	check(not summary.visible, "no summary before the round is over")

	print("# the finished table is shown first, then the summary comes in from the right by itself")
	await create_timer(HeavyLoad13Screen.SUMMARY_DELAY * 0.6).timeout
	check(s.visible and not summary.visible and s.position == Vector2.ZERO, "0.6 s after the round ends the table is still up")
	check(not s.action_bar.continue_button.visible, "there is no Next round button")
	await create_timer(HeavyLoad13Screen.SUMMARY_DELAY * 0.4 + ScreenManager.SLIDE_TIME / 2.0).timeout
	check(summary.visible and s.visible, "both screens are drawn while sliding")
	check(summary.position.x > 0.0 and summary.position.x < width, "the summary is coming in from the right (x = %.0f)" % summary.position.x)
	check(s.position.x < 0.0, "the table leaves to the left (x = %.0f)" % s.position.x)
	check(game.phase == HeavyLoad13Game.Phase.ROUND_OVER and s.screen_round_tracker().current_round == 1, "the round is still round 1 (the next one starts on the click)")
	await create_timer(ScreenManager.SLIDE_TIME).timeout
	check(summary.visible and summary.position == Vector2.ZERO and not s.visible, "the summary rests, the table is hidden")
	check(summary.seats.size() == game.player_count, "one seat per player")
	check(not summary.title_label.visible and summary.round_tracker.visible and summary.round_tracker.current_round == 1, "no \"Round 1\" title: the round visual at the top says round 1")
	check(summary.round_tracker.position.y < summary.title_label.position.y + summary.title_label.size.y, "...standing where the title was")
	check(not summary.is_ready_to_continue() and not summary.hint_label.visible, "the animation is playing; no hint yet")
	var final_scores: Array[int] = []
	for p in game.player_count:
		final_scores.append(game.players[p].score)
	var old_scores: Array[int] = []
	for p in game.player_count:
		old_scores.append(int(summary._entries[p]["previous_score"]))
	var old_ok := true
	for p in game.player_count:
		old_ok = old_ok and summary.seats[p].score_label.text == str(old_scores[p])
	check(old_ok, "at first the scores from before the round are shown")
	var old_ranks := RoundSummaryScreen.ranks_for(old_scores)
	var slots := summary.slot_positions(game.player_count)
	var at_old := true
	for p in game.player_count:
		at_old = at_old and summary.seats[p].position.is_equal_approx(slots[old_ranks[p]])
	check(at_old, "at first the players stand in last round's order")
	await click_control(summary)
	check(summary.visible and game.phase == HeavyLoad13Game.Phase.ROUND_OVER, "a click during the animation does nothing")
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	check(summary.is_ready_to_continue() and summary.hint_label.visible, "after the animation the hint shows and clicks work")
	var new_ranks := RoundSummaryScreen.ranks_for(final_scores)
	var at_new := true
	for p in game.player_count:
		at_new = at_new and summary.seats[p].position.is_equal_approx(slots[new_ranks[p]])
	check(at_new, "afterwards the players stand in their new ranked places")
	var shown := true
	for seat in summary.seats.size():
		shown = shown and summary.seats[seat].score_label.text == str(game.players[seat].score) \
			and summary.seats[seat].icon.texture != null
		var icon_rect := summary.seats[seat].icon.get_global_rect()
		var box_rect := summary.seats[seat].score_box.get_global_rect()
		var baseline := box_rect.position.y + ScoreStyle.ascent(RoundSummarySeat.ICON_SIZE) * summary.seats[seat].get_global_transform().get_scale().y
		shown = shown and box_rect.position.x < icon_rect.end.x and box_rect.end.x > icon_rect.end.x \
			and absf(baseline - icon_rect.end.y) < 1.5
	check(shown, "each score overlaps its icon's bottom-right corner, sitting on its bottom edge, and shows that player's score")
	var frame := FrameLayout.inner_rect(summary.size, 15)
	var inside := true
	for seat in summary.seats:
		inside = inside and frame.encloses(seat.get_global_rect())
	check(inside, "all players are inside the gold frame")
	check(summary.background.texture == main.controller.look.background(), "same background as the game")
	check(summary.hint_label.text == "Click anywhere to continue", "it says: " + summary.hint_label.text)

	print("# once the animation is done a click anywhere continues")
	await click_control(summary)
	check(game.phase == HeavyLoad13Game.Phase.PICKING and game.round_number == 2, "the click starts round 2")
	await create_timer(ScreenManager.SLIDE_TIME / 2.0).timeout
	check(s.visible and s.position.x > 0.0 and s.position.x < width, "the game screen is coming in from the right (x = %.0f)" % s.position.x)
	check(summary.position.x < 0.0, "the summary leaves to the left (x = %.0f)" % summary.position.x)
	check(s.screen_round_tracker().current_round == 2, "the game screen already shows round 2")
	await create_timer(ScreenManager.SLIDE_TIME).timeout
	check(s.visible and s.position == Vector2.ZERO and not summary.visible, "the game screen rests, the summary is hidden")
	check(s.action_bar.pick_panel.visible, "round 2 is ready to pick")
	print("# the rank emblems follow the players into the game screen")
	var follow := summary.final_badges()
	var on_panels := true
	for panel in s.panels:
		on_panels = on_panels and panel.rank_badge() == follow[panel.seat]
	check(on_panels, "the panels' emblems match the summary's (%s)" % [follow])
	var forced: Array = []
	for seat in game.player_count:
		forced.append({"icon": main.controller.look.icon(seat), "score": [9, 9, 6, 4, 2, 2, 5][seat % 7], "rank_badges": true})
	main._show_round_summary(forced, 2)
	await create_timer(ScreenManager.SLIDE_TIME + 0.1).timeout
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	main._close_round_summary()
	await create_timer(ScreenManager.SLIDE_TIME + 0.1).timeout
	var want := RankBadge.kinds_for(forced.map(func(e): return e["score"]))
	on_panels = true
	for panel in s.panels:
		on_panels = on_panels and panel.rank_badge() == want[panel.seat]
	check(on_panels and want.has(RankBadge.Kind.GOLD) and want.has(RankBadge.Kind.SKULL), "after a summary with a leader and a last place, the roster panels wear them (%s)" % [want])

	print("# ranking rule")
	check(RoundSummaryScreen.ranks_for([0, 0, 0]) == ([0, 1, 2] as Array[int]), "all tied: seat order")
	check(RoundSummaryScreen.ranks_for([-2, 0, -1, 0]) == ([3, 0, 2, 1] as Array[int]), "highest first, ties to the lower seat")
	check(RoundSummaryScreen.ranks_for([-2, -2, -2], [205, 103, -1]) == ([2, 1, 0] as Array[int]), "tied: the most recent penalty ranks lowest, never penalized highest")
	check(RoundSummaryScreen.ranks_for([-2, -5, -2], [205, 100, 103]) == ([1, 2, 0] as Array[int]), "a tie only matters between equal scores")
	check(RoundSummaryScreen.ranks_for([-1, -1, 0], [-1, -1, 300]) == ([1, 2, 0] as Array[int]), "score decides before recency")

	print("# seven players: 3 on top and 4 below with fewer_on_top, 4 and 3 without")
	var icon7: Texture2D = main.controller.look.icon(0)
	var seven: Array = []
	for seat in 7:
		seven.append({"icon": icon7, "score": -seat, "previous_score": -seat, "fewer_on_top": true})
	summary.show_scores(main.controller.look.background(), seven, 5)
	var slots7 := summary.slot_positions(7)
	var tops := 0
	var bottoms := 0
	for slot in slots7:
		if is_equal_approx(slot.y, slots7[0].y):
			tops += 1
		else:
			bottoms += 1
	check(tops == 3 and bottoms == 4, "3 in the top row, 4 below (%d / %d)" % [tops, bottoms])
	seven.map(func(e): e.erase("fewer_on_top"))
	summary.show_scores(main.controller.look.background(), seven, 5)
	slots7 = summary.slot_positions(7)
	tops = 0
	for slot in slots7:
		if is_equal_approx(slot.y, slots7[0].y):
			tops += 1
	check(tops == 4, "without the flag the old 4 + 3 stays (%d on top)" % tops)

	print("# rank badges: wreaths for the top three, a skull for last (only when asked for)")
	var ranked: Array = []
	for seat in 7:
		ranked.append({"icon": icon7, "score": -seat, "previous_score": -seat, "rank_badges": true})
	summary.show_scores(main.controller.look.background(), ranked, 5)
	check(summary.seats.all(func(seat: RoundSummarySeat) -> bool: return seat.badge_texture() == null), "no emblems while the old standings show and the players move")
	await summary.animation_finished
	var kinds: Array = []
	for seat in 7:
		kinds.append(summary.seats[seat].badge_kind())
	check(kinds == [RankBadge.Kind.GOLD, RankBadge.Kind.SILVER, RankBadge.Kind.BRONZE, 0, 0, 0, RankBadge.Kind.SKULL], "gold, silver and bronze wreaths for the top three, nothing in the middle, the skull for last")
	check(summary.final_badges() == kinds, "final_badges hands the same emblems on")
	var wreath: TextureRect = summary.seats[0].emblem
	check(wreath.modulate.a < 0.1, "they fade in (alpha %.2f just after the players settle)" % wreath.modulate.a)
	await create_timer(RankBadge.FADE_IN_TIME + 0.1).timeout
	var faded_in := wreath.modulate.a
	check(faded_in < 0.7 and faded_in > 0.2, "the emblem is faint, so the portrait still shows through (alpha %.2f)" % faded_in)
	await create_timer(0.5).timeout
	check(is_equal_approx(wreath.modulate.a, faded_in) and is_equal_approx(summary.seats[6].emblem.modulate.a, RankBadge.SKULL_ALPHA), "then they stay still: no flashing")
	check(wreath.mouse_filter == Control.MOUSE_FILTER_IGNORE and wreath.get_parent() == summary.seats[0].icon, "it sits over the portrait and never takes clicks")
	var moved: Array = []
	for seat in 7:
		moved.append({"icon": icon7, "score": seat - 3, "previous_score": -seat, "rank_badges": true})
	summary.show_scores(main.controller.look.background(), moved, 6)
	await summary.animation_finished
	var expected := RankBadge.kinds_for([-3, -2, -1, 0, 1, 2, 3])
	var follows := true
	for seat in 7:
		follows = follows and summary.seats[seat].badge_kind() == expected[seat]
	check(follows, "after the players have moved, the emblems follow the new standings")
	var tied: Array = []
	for score in [5, 5, 3, 1, 1, 0, 0]:
		tied.append({"icon": icon7, "score": score, "previous_score": score, "rank_badges": true})
	summary.show_scores(main.controller.look.background(), tied, 7)
	await summary.animation_finished
	var tied_kinds: Array = []
	for seat in 7:
		tied_kinds.append(summary.seats[seat].badge_kind())
	check(tied_kinds == [RankBadge.Kind.GOLD, RankBadge.Kind.GOLD, RankBadge.Kind.BRONZE, 0, 0, RankBadge.Kind.SKULL, RankBadge.Kind.SKULL], "ties share an emblem: two golds, and two skulls for the two last")
	var level: Array = []
	for seat in 7:
		level.append({"icon": icon7, "score": 0, "previous_score": 0, "rank_badges": true})
	summary.show_scores(main.controller.look.background(), level, 1)
	await summary.animation_finished
	check(summary.seats.all(func(seat: RoundSummarySeat) -> bool: return seat.badge_texture() == null), "when everybody is level nobody is ranked, so no emblems")
	var plain: Array = []
	for seat in 7:
		plain.append({"icon": icon7, "score": -seat, "previous_score": -seat})
	summary.show_scores(main.controller.look.background(), plain, 5)
	await summary.animation_finished
	check(summary.seats.all(func(seat: RoundSummarySeat) -> bool: return seat.badge_texture() == null) and not summary.wants_badges(), "a game that doesn't ask for them gets none")
	var three: Array = []
	for seat in 3:
		three.append({"icon": icon7, "score": -seat, "previous_score": -seat, "rank_badges": true})
	summary.show_scores(main.controller.look.background(), three, 2)
	await summary.animation_finished
	check(summary.seats[0].badge_kind() == RankBadge.Kind.GOLD and summary.seats[1].badge_kind() == RankBadge.Kind.SILVER and summary.seats[2].badge_kind() == RankBadge.Kind.SKULL, "three players: gold, silver, skull")

	print("# two players (1v1 games) keep their places, even when the order of scores flips")
	var icon: Texture2D = main.controller.look.icon(0)
	var background_texture: Texture2D = main.controller.look.background()
	summary.show_scores(background_texture, [
		{"icon": icon, "score": 0, "previous_score": 0},
		{"icon": icon, "score": 3, "previous_score": 2}], 4)
	var duo := summary.slot_positions(2)
	guard = 0
	while not summary.is_ready_to_continue() and guard < 200:
		guard += 1
		await create_timer(0.05).timeout
	check(summary.seats[0].position.is_equal_approx(duo[0]) and summary.seats[1].position.is_equal_approx(duo[1]), "player 2 leads but stays in the second place")
	check(summary.seats[0].score_label.text == "0" and summary.seats[1].score_label.text == "3", "the score boxes still update")

	print("# a big roster (Middle Race has up to 13 racers) shrinks to fit the page")
	var crowd: Array = []
	for racer in 13:
		crowd.append({"icon": icon, "score": racer % 5, "previous_score": 0})
	summary.show_scores(background_texture, crowd, 2)
	var k := summary.seat_scale(13)
	check(k < 1.0 and k >= RoundSummaryScreen.MIN_SEAT_SCALE, "13 players are drawn smaller (x%.2f)" % k)
	var fits := true
	var page_rect := Rect2(Vector2.ZERO, summary.page.size)
	for seat in summary.seats:
		fits = fits and page_rect.encloses(Rect2(seat.position, seat.size * seat.scale))
	check(fits, "every seat is inside the page")
	var ranks := RoundSummaryScreen.ranks_for([0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2])
	check(ranks.size() == 13, "ranking handles 13 players")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
