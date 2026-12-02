extends SceneTree
## The real Main scene with Cutline, 8 players on one device, played with real clicks:
##   godot --headless --path . --script games/cutline/tests/test_ui.gd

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

## Waits (in frames) until `condition` is true, at most `limit` frames. Returns whether it became true.
func wait_until(condition: Callable, limit: int = 1500) -> bool:
	var frames := 0
	while not condition.call() and frames < limit:
		frames += 1
		await process_frame
	return condition.call()

func _init() -> void:
	run.call_deferred()

## Everybody bids (hot-seat: the panel moves from one player to the next): seat n adds n % 3 coins, except
## seat 5, who bids 7 and so wins.
func bid_round(s: CutlineScreen) -> void:
	var game: CutlineGame = s.game
	for seat in 8:
		await wait_until(func(): return not s._events.is_busy(), 20)
		var presses := 7 if seat == 5 else seat % 3
		for press in presses:
			await click_control(s.bid_panel.plus1_button)
		await click_control(s.bid_panel.place_button)
	await wait_until(func(): return game.phase == CutlineGame.Phase.ORDERING, 30)

## The winner clicks the players in order 7, 6, ... 0 on the roster, then confirms.
func order_round(s: CutlineScreen) -> void:
	var game: CutlineGame = s.game
	for seat in range(7, 0, -1):
		await click_control(s.roster.seats[seat])
	await click_control(s.order_panel.confirm_button)
	await wait_until(func(): return game.phase == CutlineGame.Phase.DRAFTING, 30)

## Places every card of the round by clicking: the first card in the hand, into the first (or last) open group.
func draft_round(s: CutlineScreen, last_group: bool) -> void:
	var game: CutlineGame = s.game
	var guard := 0
	while game.phase == CutlineGame.Phase.DRAFTING and guard < 60:
		guard += 1
		var seat := game.current_player_id()
		var card: int = game.players[seat].hand[0]
		await click_control(s.hand.button_for(card))
		var open := game.legal_groups()
		await click_control(s.group_views[open[open.size() - 1] if last_group else open[0]])
		await wait_until(func(): return not s._events.is_busy() or game.phase != CutlineGame.Phase.DRAFTING, 20)

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 25.0   # the count and the summary delays play at 25x
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# it's in the picker, for exactly 8 players")
	var descriptor := GameRegistry.find(&"cutline")
	check(main.title_screen.card_for(&"cutline") != null, "listed on the title screen")
	main.select_game(descriptor)
	check(main.settings.player_count == 8 and descriptor.min_players == 8 and descriptor.max_players == 8, "8 players, fixed")
	main._show_options()
	var opts: OptionScreen = main.option_screen
	check(opts.control_for(&"rounds") is OptionButton and opts.control_for(&"limits") is OptionButton and opts.control_for(&"order") is OptionButton, "its options are generated: rounds, limits, placement order")
	check((opts.control_for(&"rounds") as OptionButton).item_count == 3, "rounds offers 2, 3 and 4")
	var order_option := opts.control_for(&"order") as OptionButton
	check(order_option.item_count == 3 and order_option.selected == 0 and order_option.get_item_text(0).begins_with("Bid"), "three placement orders; bidding is the default (first)")
	check(opts.game_label.text == "Cutline", "the options screen names the game")
	main._show_title()

	print("# the table")
	main._start_local_game()
	await process_frame
	await process_frame
	var s: CutlineScreen = main.game_screen
	check(s != null and s.visible, "game screen built")
	await process_frame
	var game: CutlineGame = s.game
	check(s.group_views.size() == 4, "four groups")
	check(s.roster.seats.size() == 8 and s.roster.get_child_count() == 8, "eight players on the roster")
	check(s.round_label.text == "Round 1 of 4", "round label: " + s.round_label.text)
	var page_rect: Rect2 = s.page.get_global_rect()
	var inside := true
	for view in s.group_views:
		inside = inside and page_rect.encloses(view.get_global_rect())
	check(inside, "the groups are inside the frame")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return p.score_chip.get_theme_stylebox("panel") is StyleBoxEmpty), "the scores are the shared number, no box")
	check(s.layout.get_child(1) == s.status_row and s.layout.get_child(2) == s.groups_box, "only the status line between the header and the groups: no order strip")
	var distinct := {}
	for panel in s.roster.seats:
		distinct[panel.badge.icon.texture] = true
	check(distinct.size() == 8, "every player has their own icon")
	var limits_ok := true
	for index in 4:
		var model: CutlineGroup = game.groups[index]
		limits_ok = limits_ok and s.group_views[index].limit_label.text == "Limit %d" % model.limit and s.group_views[index].chip_count() == model.capacity
	check(limits_ok, "each group shows its limit and has a slot per card it holds")

	print("# round 1 starts with a secret bid")
	check(game.phase == CutlineGame.Phase.BIDDING and s.bid_panel.visible, "the bid panel is up")
	check(s.hands.all(func(v: CutlineSeatHand) -> bool: return not v.is_open() and v.card_count() == 12), "every player has a hand of twelve under their portrait; on a shared device none shows its numbers while bidding")
	check(s.roster.display_order() == [0, 1, 2, 3, 4, 5, 6, 7], "no turn order yet: the roster is in seat order")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return not p.line(0).text.contains("to place")), "no 'to place' counts")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return p.line(1).text == "20 coins"), "everybody shows 20 coins")
	check(s.status_label.text.begins_with("Player 1"), "status names Player 1: " + s.status_label.text)
	await bid_round(s)
	check(game.phase == CutlineGame.Phase.ORDERING and game.bid_winner == 5 and game.bid_paid == 7, "Player 6's 7 coins won the bid")
	check(game.players[5].coins == 13, "Player 6 paid 7 of 20")
	check(s.order_panel.visible and not s.bid_panel.visible, "now the order panel shows")
	check(s.roster.display_order() == [0, 1, 2, 3, 4, 5, 6, 7], "the roster stays in seat order while the order is picked (so nothing moves under the mouse)")
	check(s.roster.seats[1].line(1).text.contains("bid 1") and s.roster.seats[5].line(1).text.contains("13 coins"), "the bids are public now: " + s.roster.seats[1].line(1).text)
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return p.is_targetable()), "every player can be clicked into the order")
	check(s.order_panel.confirm_button.disabled, "...and the order can't be confirmed yet")
	await click_control(s.roster.seats[7])
	check(s._pending_order == ([7] as Array[int]) and not s.roster.seats[7].is_targetable(), "Player 8 is first; they can't be picked twice")
	await click_control(s.order_panel.undo_button)
	check(s._pending_order.is_empty(), "Undo takes it back")
	for seat in range(7, 0, -1):
		await click_control(s.roster.seats[seat])
	check(s._pending_order.size() == 8 and s._pending_order[7] == 0, "after seven picks the last player is filled in")
	check(not s.order_panel.confirm_button.disabled, "now it can be confirmed")
	await click_control(s.order_panel.confirm_button)
	await wait_until(func(): return game.phase == CutlineGame.Phase.DRAFTING, 30)
	check(game.phase == CutlineGame.Phase.DRAFTING and game.draft_order.slice(0, 8) == [7, 6, 5, 4, 3, 2, 1, 0], "the order that was clicked is the order played")
	check(s.roster.display_order() == [7, 6, 5, 4, 3, 2, 1, 0], "the roster is reordered into the turn order that was picked")
	await process_frame
	check(s.roster.get_child(0) == s.roster.seats[7] and s.roster.get_child(7) == s.roster.seats[0], "...Player 8 first on screen, Player 1 last")
	check(s.hand.is_open() and s.hand.card_count() == 12 and s.hand == s.hands[7], "the first player's 12 cards are open on their seat")

	print("# placing a card takes two clicks: a card, then a group")
	check(s.roster.seats[7].is_active() and s.hand.is_playable(), "Player 8 is first: their seat is lit and their hand is playable")
	check(s.status_label.text == "", "the header has no turn text")
	await click_control(s.hand.button_for(3))
	check(s.hand.selected_value == 3 and s.group_views.all(func(v: CutlineGroupView) -> bool: return v.is_targetable()), "the card is selected and every group with room lights up")
	await click_control(s.hand.button_for(3))
	check(s.hand.selected_value == 0 and s.group_views.all(func(v: CutlineGroupView) -> bool: return not v.is_targetable()), "clicking the card again puts it back")
	await click_control(s.hand.button_for(3))
	await click_control(s.group_views[1])
	check(game.groups[1].entries.size() == 1 and game.groups[1].entries[0]["value"] == 3 and game.groups[1].entries[0]["seat"] == 7, "the 3 landed in group B, placed by Player 8")
	await wait_until(func(): return not s._events.is_busy())
	check(s.group_views[1].chip_at(0).is_hidden() and s.group_views[1].chip_at(0).value_label.text == "?", "it is face down on the shared screen: Player 7 can't see the 3")
	check(game.current_player_id() == 6 and s.hand == s.hands[6] and s.hand.is_open(), "the open hand switches to Player 7")
	check(s.roster.seats[6].is_active() and not s.roster.seats[7].is_active(), "...and so does the lit seat, one place along the row")
	check(not s.hands[7].is_open() and s.hands[7].card_count() == 11 and s.hands[6].card_count() == 12, "Player 8's hand closed and is a card down")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return not p.line(0).text.contains("to place")), "no 'to place' counts")

	print("# a full group refuses more cards")
	var filler := game.groups[0].capacity
	for i in filler:
		var card_value: int = game.players[game.current_player_id()].hand[0]
		await click_control(s.hand.button_for(card_value))
		await click_control(s.group_views[0])
		await wait_until(func(): return not s._events.is_busy())
	check(game.groups[0].is_full() and s.group_views[0].count_label.text.begins_with("FULL"), "group A is full and says so")
	await click_control(s.hand.button_for(game.players[game.current_player_id()].hand[0]))
	check(not s.group_views[0].is_targetable() and s.group_views[1].is_targetable(), "a full group isn't clickable; the others are")
	var count_before := game.groups[0].entries.size()
	await click_control(s.group_views[0])
	check(game.groups[0].entries.size() == count_before, "clicking a full group does nothing")
	s.hand.clear_selection()

	print("# a second-lap turn places two cards")
	var guard := 0
	while not (game.cards_for_step(game.turn_index) == 2 and game.placed_in_step == 0) and guard < 60:
		guard += 1
		var seat := game.current_player_id()
		await click_control(s.hand.button_for(game.players[seat].hand[0]))
		await click_control(s.group_views[game.legal_groups()[0]])
		await wait_until(func(): return not s._events.is_busy())
	check(game.cards_to_place_now() == 2 and s.roster.seats[game.current_player_id()].is_active(), "the second lap: the lit seat is the one placing two")
	var turn_owner := game.current_player_id()
	await click_control(s.hand.button_for(game.players[turn_owner].hand[0]))
	await click_control(s.group_views[game.legal_groups()[0]])
	await wait_until(func(): return not s._events.is_busy())
	check(game.current_player_id() == turn_owner and s.roster.seats[turn_owner].is_active() and s.hand == s.hands[turn_owner], "the same player goes again: their seat stays lit")

	print("# finishing round 1: the cards turn over, the count plays, scores climb, then the summary")
	await draft_round(s, false)
	check(game.phase == CutlineGame.Phase.ROUND_OVER, "round 1 is over after 24 cards")
	var summary: RoundSummaryScreen = main.round_summary_screen
	check(await wait_until(func(): return summary.visible), "the round summary appears by itself")
	check(summary.seats.size() == 8, "the summary shows all 8 players")
	var gained := 0
	for seat in 8:
		gained += game.last_gains[seat]
	check(gained > 0 and s._shown_scores == game.scores(), "points were awarded and the roster shows the final scores (%d points this round)" % gained)
	var all_open := true
	for view in s.group_views:
		for position in view.chip_count():
			var chip := view.chip_at(position)
			all_open = all_open and not chip.is_hidden()
	check(all_open, "every card was turned face up for the count")
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	await click_control(summary)
	check(await wait_until(func(): return s.visible and not summary.visible), "a click on the summary brings the table back")
	check(game.round_number == 2 and game.phase == CutlineGame.Phase.BIDDING, "round 2 starts with the bidding")
	check(s.round_label.text == "Round 2 of 4", "round label: " + s.round_label.text)
	check(s.roster.display_order() == [0, 1, 2, 3, 4, 5, 6, 7], "the roster is back in seat order until round 2's order is known")
	check(s.group_views.all(func(v: CutlineGroupView) -> bool: return v.count_label.text.begins_with("Cards  0 /")), "the groups are empty again")
	check(s.roster.seats[5].line(1).text == "13 coins", "coins carry over: Player 6 has 13")

	print("# the rest of the match, to the final results")
	var rounds_seen := 1
	while not game.is_match_over():
		if game.phase == CutlineGame.Phase.BIDDING:
			await bid_round(s)
		if game.phase == CutlineGame.Phase.ORDERING:
			await order_round(s)
		await draft_round(s, true)
		await wait_until(func(): return summary.visible)
		if game.is_match_over():
			break
		rounds_seen += 1
		if not summary.is_ready_to_continue():
			await summary.animation_finished
		await click_control(summary)
		await wait_until(func(): return s.visible and not summary.visible)
	check(game.is_match_over() and game.round_number == 4, "the match ended after round 4")
	check(rounds_seen == 3, "round summaries were shown after rounds 1-3 (%d)" % rounds_seen)
	check(summary.visible and not s.visible, "the final results use the summary screen")
	var final_ok := true
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	for seat in summary.seats.size():
		final_ok = final_ok and summary.seats[seat].score_label.text == str(game.players[seat].score)
	check(final_ok, "the results show every final score")
	check(game.players.all(func(p: CutlinePlayer) -> bool: return p.hand.is_empty() and p.played.size() == 12), "all 96 cards were played")
	var top := 0
	for p in game.players:
		top = maxi(top, p.score)
	check(not game.winner_ids.is_empty() and game.winner_ids.all(func(seat: int) -> bool: return game.players[seat].score == top), "the winner has the top score (%d)" % top)
	await click_control(summary)
	await wait_until(func(): return main.title_screen.visible and main.game_screen == null)
	check(main.title_screen.visible and main.game_screen == null, "clicking the results returns to the title and frees the screen")

	print()
	Motion.speed_scale = 1.0
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
