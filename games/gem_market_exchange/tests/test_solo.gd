extends SceneTree
## Solo play: the real Main scene, this device is Player 1 and eight bots are the rest:
##   godot --headless --path . --script games/gem_market_exchange/tests/test_solo.gd

var failures := 0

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

func wait_until(condition: Callable, limit: int = 4000) -> bool:
	var frames := 0
	while not condition.call() and frames < limit:
		frames += 1
		await process_frame
	return condition.call()

func faces(node: Node, found: Array = []) -> Array:
	if node is GemMarketCardView and (node as GemMarketCardView).face_up:
		found.append(node)
	for child in node.get_children():
		faces(child, found)
	return found

## Last round's table as revealed: card view -> the card it showed (filled in at each round summary).
var revealed_last: Dictionary = {}

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 25.0
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.select_game(GameRegistry.find(&"gem_market_exchange"))
	main._start_bot_game()
	await process_frame
	await process_frame
	var s: GemMarketExchangeScreen = main.game_screen
	var game: GemMarketExchangeGame = s.game
	check(s.controller is BotController and s.controller.local_player_id == 0, "solo: this device is Player 1 against bots")
	check(await wait_until(func(): return game.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._events.is_busy()), "Player 1's screen dealt the first round")
	check(s.card_views[0].face_up and s.card_views[0].card == game.card_of(0), "Player 1 sees their own card, face up on the board")

	var privacy_breaches := 0
	var samples := 0
	var human_turns := 0
	var bomb_turns := 0
	var rounds := 0
	var guard := 0
	while not game.is_match_over() and guard < 6000:
		guard += 1
		await process_frame
		# Privacy: at no time during swapping is any card but the player's own face up.
		# (While a new round starts, last round's revealed cards, which everyone has seen, fly back into the deck,
		# turning face down: only while the deck is gathering, and only the very card that sat in that place.)
		if game.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._revealing:
			samples += 1
			var gathering: bool = s._dealing and s.board.deck.activity == &"collect"
			for card in faces(s):
				if card == s.card_views[0]:
					continue
				if gathering and card.get_parent() == s:   # a gathered card in flight, turning face down
					continue
				if gathering and revealed_last.get(card, -2) == card.card:   # still where it was revealed, waiting to go
					continue
				privacy_breaches += 1
		if game.phase == GemMarketExchangeGame.Phase.SWAPPING and game.current_player_id() == 0 and not s._events.is_busy():
			human_turns += 1
			if game.must_swap_with_player(0):   # holding a bomb: it has to go to another player
				bomb_turns += 1
				await click_control(s.roster.seats[3])
			else:
				await click_control(s.board.discard)
		elif game.phase == GemMarketExchangeGame.Phase.ROUND_OVER and main.round_summary_screen.visible:
			rounds += 1
			revealed_last = {}   # every card of the round, in its place: all public now
			for seat in 9:
				revealed_last[s.card_views[seat]] = game.holdings[seat]
			for slot in 3:
				revealed_last[s.board.common_slots[slot]] = game.common[slot]
			revealed_last[s.board.discard] = game.discard
			if not main.round_summary_screen.is_ready_to_continue():
				await main.round_summary_screen.animation_finished
			await click_control(main.round_summary_screen)
			await wait_until(func(): return not main.round_summary_screen.visible)
	check(game.is_match_over() and game.round_number == 3, "the match played itself to the end (the bots took their turns)")
	check(human_turns == 6, "Player 1 had 2 turns in each of 3 rounds (%d)" % human_turns)
	check(bomb_turns == 0 or game.history.size() == 3, "(Player 1 had to pass a bomb on %d of those turns)" % bomb_turns)
	check(rounds == 2, "round summaries were shown after rounds 1 and 2")
	check(samples > 50 and privacy_breaches == 0, "no other card was ever face up on Player 1's screen while swapping (%d samples)" % samples)
	check(game.history.size() == 3, "three rounds were scored")
	check(await wait_until(func(): return main.round_summary_screen.visible), "the final results are shown")
	var top: int = game.scores.max()
	check(not game.winner_ids.is_empty() and game.winner_ids.all(func(seat: int) -> bool: return game.scores[seat] == top), "a winner was decided (top score %d)" % top)
	print()
	Motion.speed_scale = 1.0
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)

var main: Control
