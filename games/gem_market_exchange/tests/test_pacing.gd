extends SceneTree
## Pacing: the last swap of a round shows the swapper's new card before the reveal; solo bots wait for the screen
## (no move while dealing, showing a move, revealing or showing the summary, so nothing piles up); and moves that do
## pile up (online) get a breath between them:
##   godot --headless --path . --script games/gem_market_exchange/tests/test_pacing.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()


func wait_until(condition: Callable, limit: int = 4000) -> bool:
	var frames := 0
	while not condition.call() and frames < limit:
		frames += 1
		await process_frame
	return condition.call()


func open_screen(controller: GameController, viewer: int) -> Array:
	var descriptor := GameRegistry.find(&"gem_market_exchange")
	controller.descriptor = descriptor
	root.add_child(controller)
	var holder: Array = []
	controller.match_started.connect(func() -> void:
		if viewer != -2:
			controller.local_player_id = viewer
		var built := descriptor.instantiate_screen()
		root.add_child(built)
		built.bind(controller)
		holder.append(built))
	controller.start_match(GameSettings.create(descriptor.settings_schema()))
	return holder


func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 12.0

	print("# the last swap of the round: your card turns over to the one you got, before the reveal")
	var local := LocalController.new()
	var holder := open_screen(local, 0)
	await process_frame
	var s: GemMarketExchangeScreen = holder[0]
	var game: GemMarketExchangeGame = s.game
	await wait_until(func(): return game.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._dealing and not s._events.is_busy())
	# Everyone else swaps with the next seat; Player 1 (first and last in round 1's snake) waits for the last turn.
	while game.turn_index < game.draft_order.size() - 1:
		var up := game.current_player_id()
		var command := {"type": "swap", "zone": "player", "index": (up + 1) % 9 if (up + 1) % 9 != 0 else 2}
		if game.validate(command, up) != "":
			command = {"type": "swap", "zone": "player", "index": (up + 2) % 9 if (up + 2) % 9 != 0 else 3}
		local.submit(command)
	await wait_until(func(): return not s._events.is_busy())
	check(game.current_player_id() == 0 and game.turn_index == game.draft_order.size() - 1, "Player 1 has the round's last turn")
	await wait_until(func(): return s.card_views[0].face_up and s.card_views[0].card == game.card_of(0))
	if game.must_swap_with_player(0):   # the deal decides; an amethyst can't go to the common zone
		game.players[0].card = 2   # the diamond 5 (only for this check)
		s._refresh_input()
		await process_frame
	var before: int = game.card_of(0)
	var from_common: int = game.common[1]
	local.submit({"type": "swap", "zone": "common", "index": 1})
	check(game.card_of(0) == from_common and game.common[1] == before, "the rules swapped Player 1's card with the common card")
	await wait_until(func(): return s._revealing)
	check(s.card_views[0].face_up and s.card_views[0].card == from_common, "when the reveal starts, Player 1's card already shows the card they took (%d, expected %d)" % [s.card_views[0].card, from_common])
	await wait_until(func(): return not s._revealing and not s._events.is_busy())
	check(s.card_views[0].card == from_common and s.board.common_slots[1].card == before, "after the reveal: the card taken, and the old card in the common zone")
	s.queue_free()
	local.queue_free()
	await process_frame

	print("# solo against bots: bots wait for the screen")
	BotBrain.think_scale = 0.15
	var solo := BotController.new()
	holder = open_screen(solo, -2)
	await process_frame
	s = holder[0]
	game = s.game
	var bot_moves := [0]
	var bot_moves_while_busy := [0]
	var max_backlog := [0]
	# Look at the screen at the very moment each bot hands in its move.
	var bot_submit: Callable = solo._driver.submit
	solo._driver.submit = func(seat: int, command: Dictionary) -> bool:
		if command.get("type", "") == "swap":
			bot_moves[0] += 1
			if s._events.is_busy() or s._dealing or s._revealing or s._summary_up:
				bot_moves_while_busy[0] += 1
		return bot_submit.call(seat, command)
	var watch := func() -> void:
		max_backlog[0] = maxi(max_backlog[0], s._events.pending())
	process_frame.connect(watch)
	var rounds_closed := 0
	var guard := 0
	while rounds_closed < 2 and guard < 20000:
		guard += 1
		await process_frame
		if game.phase == GemMarketExchangeGame.Phase.SWAPPING and game.current_player_id() == 0 and not s._events.is_busy() and not s._dealing:
			s._on_seat_chosen(3)
		elif s._summary_up:
			# Sit on the summary a while: the bots must not move (the next round isn't even dealt yet).
			var moves_then := game.swap_log.size()
			var round_then := game.round_number
			await create_timer(0.6).timeout
			check(game.swap_log.size() == moves_then and game.round_number == round_then, "round %d summary up for a while: nobody moved, no new deal" % round_then)
			s.round_summary_closed()
			rounds_closed += 1
	process_frame.disconnect(watch)
	check(bot_moves[0] > 10, "the bots played (%d moves)" % bot_moves[0])
	check(bot_moves_while_busy[0] == 0, "no bot moved while the screen was dealing, showing a move, revealing or summarising (%d did)" % bot_moves_while_busy[0])
	check(max_backlog[0] == 0, "moves never piled up waiting to be shown (most waiting at once: %d)" % max_backlog[0])
	check(not solo.screen_busy or s._events.is_busy() or s._dealing, "the screen keeps the controller's 'busy' flag honest")
	s.queue_free()
	solo.shutdown()
	solo.queue_free()
	BotBrain.think_scale = 1.0
	await process_frame

	print("# moves that pile up (as online) get a breath between them")
	Motion.speed_scale = 4.0
	var hot := LocalController.new()
	holder = open_screen(hot, -1)
	await process_frame
	s = holder[0]
	game = s.game
	await wait_until(func(): return game.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._dealing and not s._events.is_busy())
	var timed := func(moves: int) -> float:
		await wait_until(func(): return not s._events.is_busy())
		var start := Time.get_ticks_msec()
		for i in moves:
			var up := game.current_player_id()
			var target := (up + 4) % 9
			var command := {"type": "swap", "zone": "player", "index": target}
			hot.submit(command)
		await wait_until(func(): return not s._events.is_busy())
		return (Time.get_ticks_msec() - start) / 1000.0
	var one: float = await timed.call(1)
	var two: float = await timed.call(2)
	var breath := GemMarketExchangeScreen.BACKLOG_PAUSE / Motion.speed_scale
	check(two >= 2.0 * one + breath * 0.7, "two moves arriving together take longer than two moves back to back: %.2fs vs 2 x %.2fs (+%.2fs breath)" % [two, one, breath])
	await process_frame
	check(not hot.screen_busy, "nothing waiting: the screen isn't busy")
	Motion.speed_scale = 1.0

	print("\nFAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
