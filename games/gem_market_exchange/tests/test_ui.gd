extends SceneTree
## The real Main scene with Gem Market Exchange, 9 players on one device, played with real clicks:
##   godot --headless --path . --script games/gem_market_exchange/tests/test_ui.gd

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

func wait_until(condition: Callable, limit: int = 1500) -> bool:
	var frames := 0
	while not condition.call() and frames < limit:
		frames += 1
		await process_frame
	return condition.call()

func _init() -> void:
	run.call_deferred()

## True if no seat panel is showing a card face.
const BOMB4 := 0
const DIA5 := 2
const DIA6 := 3
const GOLD5 := 4
const GOLD4 := 5

func no_faces(s: GemMarketExchangeScreen) -> bool:
	return s.card_views.all(func(v: GemMarketCardView) -> bool: return not v.face_up) and not s.board.common_slots.any(func(v: GemMarketCardView) -> bool: return v.face_up) and not s.board.discard.face_up

## Nothing at the table is face up except, at most, the card of `seat` (the player up, on a shared device).
func only_up(s: GemMarketExchangeScreen, seat: int) -> bool:
	for other in s.card_views.size():
		if other != seat and s.card_views[other].face_up:
			return false
	return not s.board.common_slots.any(func(v: GemMarketCardView) -> bool: return v.face_up) and not s.board.discard.face_up

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 25.0
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# it's in the picker, for exactly 9 players")
	var descriptor := GameRegistry.find(&"gem_market_exchange")
	check(main.title_screen.card_for(&"gem_market_exchange") != null, "listed on the title screen")
	main.select_game(descriptor)
	check(main.settings.player_count == 9 and descriptor.min_players == 9 and descriptor.max_players == 9, "9 players, fixed")
	main._show_options()
	var opts: OptionScreen = main.option_screen
	check(opts.control_for(&"rotate_start") == null and opts.control_for(&"common_swaps") == null, "no game options of its own (the -6 bomb decides who starts, swapping with the common zone is a rule)")
	check(opts.game_label.text == "Gem Market Exchange", "the options screen names the game")
	main._show_title()

	print("# the table (one shared device)")
	main._start_local_game()
	await process_frame
	await process_frame
	var s: GemMarketExchangeScreen = main.game_screen
	check(s != null and s.visible, "game screen built")
	var game: GemMarketExchangeGame = s.game
	check(await wait_until(func(): return game.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._events.is_busy()), "the host's screen dealt the first round by itself")
	check(game.round_number == 1 and s.round_label.text == "Round 1 of 3", "round label: " + s.round_label.text)
	check(s.roster.seats.size() == 9 and s.roster.get_child_count() == 9, "nine players at the table")
	check(s.status_label.text.begins_with("Player 1"), "status names Player 1: " + s.status_label.text)
	var page_rect: Rect2 = s.page.get_global_rect()
	var board_rect: Rect2 = Rect2(s.board.get_global_rect().position + s.board.board_rect().position, s.board.board_rect().size)
	check(page_rect.encloses(s.roster.get_global_rect()) and page_rect.encloses(board_rect.grow(-1.0)), "the board and the player strip are inside the frame")
	check(absf(board_rect.size.x / board_rect.size.y - GemMarketBoard.ART_SIZE.x / GemMarketBoard.ART_SIZE.y) < 0.02, "the board keeps its art's shape")
	var all_cards: Array = s.card_views + s.board.common_slots + [s.board.discard]
	check(all_cards.all(func(v: GemMarketCardView) -> bool: return board_rect.encloses(v.card_global_rect())), "all 13 cards sit on the board")
	check(s.board.common_slots[2].card_global_rect().end.x < s.board.discard.card_global_rect().position.x and s.board.common_slots[0].card_global_rect().end.y < s.card_views[0].card_global_rect().position.y, "the common zone top left, the discard top right, the players' cards in a row underneath")
	check(s.roster.get_global_rect().position.y >= board_rect.end.y - 1.0, "the player strip is under the board")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return p.content.get_child_count() == 0), "the strip holds only the players: no cards in their hands")
	var aligned := true
	for seat in 9:
		aligned = aligned and absf(s.card_views[seat].card_global_rect().get_center().x - s.roster.seats[seat].icon.get_global_rect().get_center().x) < 8.0
	check(aligned, "each player's card is right above their portrait")
	check(s.roster.display_order() == s.board.player_order() and s.board.player_order() == game.play_order(), "the strip and the board's row both follow the turn order")
	var distinct := {}
	for panel in s.roster.seats:
		distinct[panel.badge.icon.texture] = true
	check(distinct.size() == 9, "every player has their own icon")
	check(only_up(s, game.current_player_id()), "every card at the table is face down (players, common zone, discard) but the card of the player up")
	check(s.card_views[0].back_texture == GemMarketArt.back() and s.board.discard.back_texture == GemMarketArt.back(), "...showing the blank card back")

	for bomb_free in [[0, DIA5], [1, DIA6], [2, GOLD5], [3, GOLD4]]:   # no surprises from the random deal: nobody up first holds a bomb
		game.players[bomb_free[0]].card = bomb_free[1]
	s._refresh_input()

	print("# privacy on a shared device: the player up sees their own card by itself, and nobody else's")
	var face_up_seats := func() -> Array:
		var seats: Array = []
		for seat in 9:
			if s.card_views[seat].face_up:
				seats.append(seat)
		return seats
	await wait_until(func(): return not s._dealing and not s._events.is_busy())
	await wait_until(func(): return s.card_views[0].face_up and not s.card_views[0].is_flipping())
	check(s.card_views[0].face_up and s.card_views[0].card == game.card_of(0), "Player 1's own card is face up on the board, without pressing anything")
	check(face_up_seats.call() == [0], "...and no one else's")
	check(s.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b == s.menu_button or not b.is_visible_in_tree() or not (b.text.contains("Pass") or b.text.contains("Look"))), "no Pass or Look button")

	print("# swapping: click a player")
	check(not s.roster.seats[0].is_targetable() and s.roster.seats[4].is_targetable(), "you can't click yourself; you can click the others")
	check(not s.card_views[0].is_pickable() and s.card_views[4].is_pickable(), "...on the board too: the other players' cards can be clicked")
	check(s.board.common_slots.all(func(v: GemMarketCardView) -> bool: return v.is_pickable()) and s.board.discard.is_pickable(), "the common zone's cards and the discard are clickable too")
	var card_0: int = game.card_of(0)
	var card_4: int = game.card_of(4)
	# Watch every frame of the swap animation: the next player's card must never be face up while it plays.
	var leaked := [false]
	var watch := func() -> void:
		if s._events.is_busy() and s.card_views[1].face_up:
			leaked[0] = true
	process_frame.connect(watch)
	await click_control(s.roster.seats[4])
	check(game.card_of(0) == card_4 and game.card_of(4) == card_0, "clicking Player 5 swapped their cards")
	check(not s.card_views[0].face_up, "Player 1's card turns face down the moment they swap")
	await wait_until(func(): return not s._events.is_busy())
	process_frame.disconnect(watch)
	check(not leaked[0], "Player 2's card stays face down while Player 1's swap crosses the table")
	check(s.card_views.all(func(v: GemMarketCardView) -> bool: return v.modulate.a == 1.0) and s.board.discard.modulate.a == 1.0, "after the swap animation every card is visible again")
	await process_frame
	check(s.get_children().all(func(n: Node) -> bool: return not (n is GemMarketCardView) or n.is_queued_for_deletion()), "the flying copies are gone")
	check(game.current_player_id() == 1 and s.status_label.text.begins_with("Player 2"), "it is Player 2's turn: " + s.status_label.text)
	check(not s.status_label.text.contains("pass"), "the status line doesn't offer passing: " + s.status_label.text)
	await wait_until(func(): return not s.card_views[1].is_flipping())
	check(face_up_seats.call() == [1] and s.card_views[1].card == game.card_of(1), "once the table is still, Player 2's card turns face up, and only theirs")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return p.line_count() == 0 or p.line(0).text == ""), "the seats no longer print turns left")
	var before_pass := game.turn_index
	s._try({"type": "pass"})
	check(game.turn_index == before_pass and s.status_label.text.contains("no passing"), "there is no passing: " + s.status_label.text)
	await click_control(s.roster.seats[5])
	await wait_until(func(): return not s._events.is_busy())
	check(game.current_player_id() == 2, "Player 2 swapped instead")

	print("# holding a bomb: no common zone, no discard")
	game.players[2].card = BOMB4
	s._refresh_input()
	check(s.board.common_slots.all(func(v: GemMarketCardView) -> bool: return not v.is_pickable()) and not s.board.discard.is_pickable(), "the common zone and the discard aren't clickable")
	check(s.roster.seats[4].is_targetable() and not s.roster.seats[2].is_targetable(), "...but the other players are")
	check(s.status_label.text.contains("amethyst"), "the player up is told what they must do: " + s.status_label.text)
	s._on_discard_chosen()
	check(s.status_label.text.contains("amethyst") and game.current_player_id() == 2, "trying the discard says why and changes nothing: " + s.status_label.text)
	game.players[2].card = DIA6
	s._refresh_input()
	check(s.board.common_slots[0].is_pickable(), "without the bomb everything is open again")

	print("# swapping with the discard")
	var card_2: int = game.card_of(2)
	var discard_before: int = game.discard
	await click_control(s.board.discard)
	await wait_until(func(): return not s._events.is_busy())
	check(game.card_of(2) == discard_before and game.discard == card_2, "clicking the discard swapped Player 3's card with it")
	check(only_up(s, game.current_player_id()), "the discard is still face down")
	check(game.current_player_id() == 3, "it is Player 4's turn")
	print("# swapping by clicking a player's card on the board")
	var card_3: int = game.card_of(3)
	var card_7: int = game.card_of(7)
	await click_control(s.card_views[7])
	await wait_until(func(): return not s._events.is_busy())
	check(game.card_of(3) == card_7 and game.card_of(7) == card_3, "clicking Player 8's card swapped Player 4's card with it")
	await click_control(s.board.common_slots[1])
	await wait_until(func(): return not s._events.is_busy())

	print("# the rest of round 1, by clicking")
	var guard := 0
	while game.phase == GemMarketExchangeGame.Phase.SWAPPING and guard < 40:
		guard += 1
		var current := game.current_player_id()
		if guard % 3 == 0 and not game.must_swap_with_player(current):
			await click_control(s.board.common_slots[guard % 3])
		else:
			await click_control(s.roster.seats[(current + 1 + guard) % 9] if (current + 1 + guard) % 9 != current else s.roster.seats[(current + 2) % 9])
		await wait_until(func(): return not s._events.is_busy() or game.phase != GemMarketExchangeGame.Phase.SWAPPING, 20)
	check(game.phase == GemMarketExchangeGame.Phase.ROUND_OVER, "round 1 is over after 18 turns")
	check(s._revealing or s.status_label.text != "", "the reveal is playing (or done)")
	var summary: RoundSummaryScreen = main.round_summary_screen
	check(await wait_until(func(): return summary.visible), "the round summary appears by itself")
	check(summary.seats.size() == 9, "the summary shows all 9 players")
	check(s.card_views.all(func(v: GemMarketCardView) -> bool: return v.face_up), "after the reveal every player's card is face up")
	var faces_ok := true
	for seat in 9:
		faces_ok = faces_ok and s.card_views[seat].card == game.holdings[seat]
	check(faces_ok and s.board.common_slots.all(func(v: GemMarketCardView) -> bool: return v.face_up) and s.board.discard.face_up, "...the right cards, plus the common zone and the discard")
	var shown_ok := true
	for seat in 9:
		shown_ok = shown_ok and s._shown_scores[seat] == game.scores[seat] and s.roster.seats[seat].score_label.text == str(game.scores[seat])
	check(shown_ok, "the roster shows the final scores")
	var points_ok := true
	for seat in 9:
		var expected := GemMarketCards.card_points(game.holdings[seat], game.common) + GemMarketCards.BOMB_BONUS * game.bomb_takes[seat]
		points_ok = points_ok and game.last_gains[seat] == expected
	check(points_ok, "each player's gain is their card's points (with the common zone's multiplier) plus bomb bonuses")
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	await click_control(summary)
	check(await wait_until(func(): return s.visible and not summary.visible), "a click on the summary brings the table back")
	check(await wait_until(func(): return game.round_number == 2 and game.phase == GemMarketExchangeGame.Phase.SWAPPING), "round 2 was dealt")
	await wait_until(func(): return not s._events.is_busy())
	check(s.round_label.text == "Round 2 of 3" and only_up(s, game.current_player_id()), "round 2 of 3, everything face down again (but the card of the player up)")

	print("# the rest of the match")
	var rounds_seen := 1
	while not game.is_match_over():
		guard = 0
		while game.phase == GemMarketExchangeGame.Phase.SWAPPING and guard < 40:
			guard += 1
			var current := game.current_player_id()
			await click_control(s.roster.seats[(current + 3) % 9])
			await wait_until(func(): return not s._events.is_busy() or game.phase != GemMarketExchangeGame.Phase.SWAPPING, 20)
		await wait_until(func(): return summary.visible)
		if game.is_match_over():
			break
		rounds_seen += 1
		if not summary.is_ready_to_continue():
			await summary.animation_finished
		await click_control(summary)
		await wait_until(func(): return s.visible and not summary.visible and game.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._events.is_busy())
	check(game.is_match_over() and game.round_number == 3 and rounds_seen == 2, "the match ended after round 3 (summaries after rounds 1 and 2)")
	check(summary.visible and not s.visible, "the final results use the summary screen")
	if not summary.is_ready_to_continue():
		await summary.animation_finished
	var final_ok := true
	for seat in summary.seats.size():
		final_ok = final_ok and summary.seats[seat].score_label.text == str(game.scores[seat])
	check(final_ok, "the results show every final score")
	var top: int = game.scores.max()
	check(not game.winner_ids.is_empty() and game.winner_ids.all(func(seat: int) -> bool: return game.scores[seat] == top), "the winner has the top score (%d)" % top)
	await click_control(summary)
	await wait_until(func(): return main.title_screen.visible and main.game_screen == null)
	check(main.title_screen.visible and main.game_screen == null, "clicking the results returns to the title and frees the screen")

	print()
	Motion.speed_scale = 1.0
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
