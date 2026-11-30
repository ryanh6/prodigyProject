extends SceneTree
## Gem Market Exchange online with 9 players: real ENet peers in one process, each with its own MultiplayerAPI.
## The point is secrecy: a guest's copy of the game must never hold a card it may not see.
##   godot --headless --path . --script games/gem_market_exchange/tests/test_online.gd

var failures: int = 0
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition

func run() -> void:
	rng.seed = 3
	await run_match(9, 24650)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)

func run_match(count: int, port: int) -> void:
	var controllers: Array[NetworkController] = []
	var descriptor := GameRegistry.find(&"gem_market_exchange")
	var settings := GameSettings.create(descriptor.settings_schema())
	for index in count:
		var branch := Node.new()
		branch.name = "Gem%dPeer%d" % [count, index]
		root.add_child(branch)
		set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
		var controller := NetworkController.new()
		controller.name = "GameController"
		controller.descriptor = descriptor if index == 0 else GameRegistry.find(&"card_chess")
		branch.add_child(controller)
		controllers.append(controller)
		var error := controller.host(port, settings) if index == 0 else controller.join("127.0.0.1", port)
		if not check(error == OK, "create peer %d of %d" % [index, count]):
			_cleanup(controllers)
			return
		if index == count - 2:
			await create_timer(0.25).timeout
	await create_timer(0.5).timeout
	check(controllers[0].logic == null and controllers[0].connected_count() == count, "all %d joined, and the match has not started by itself" % count)
	for peer in controllers:
		for _i in 100:
			if peer.is_host or peer.lobby_slot >= 0:
				break
			await create_timer(0.05).timeout
		peer.set_ready(true)
	for _i in 100:
		if controllers[0].can_start_now():
			break
		await create_timer(0.05).timeout
	check(controllers[0].can_start_now(), "the host can start once all are ready")
	controllers[0].start_now()
	await create_timer(1.0).timeout

	var seats: Dictionary = {}
	for controller in controllers:
		if not check(controller.logic is GemMarketExchangeGame and controller.logic.player_count == count, "a peer joins the right game with 9 seats"):
			_cleanup(controllers)
			return
		seats[controller.local_player_id] = controller
	check(seats.size() == count, "every seat is taken exactly once")
	var host := controllers[0].logic as GemMarketExchangeGame
	var guests_ok := true
	for seat in seats:
		if seat != 0:
			guests_ok = guests_ok and (seats[seat].logic as GemMarketExchangeGame).viewer_id == seat
	check(guests_ok, "every guest's copy of the game is limited to its own seat")
	check(host.viewer_id == -1, "the host's copy is the full one")

	print("# the deal: the host deals; a guest can't")
	seats[4].submit({"type": "next_round", "deal_seed": 1})
	await create_timer(0.3).timeout
	check(host.phase == GemMarketExchangeGame.Phase.READY, "Player 5 asking to deal is refused")
	seats[0].submit({"type": "next_round", "deal_seed": 987654})
	await create_timer(0.6).timeout
	check(host.phase == GemMarketExchangeGame.Phase.SWAPPING and host.round_number == 1, "the host's deal starts round 1")

	# A dictionary, not plain ints: a lambda copies the local variables it uses, so counting into ints would be silently lost.
	var stats := {"leaks": 0, "wrong": 0, "seen_own": 0, "checks": 0}
	var step_check := func() -> void:
		for seat in seats:
			var copy := seats[seat].logic as GemMarketExchangeGame
			if seat == 0:
				continue
			stats["checks"] += 1
			if host.phase == GemMarketExchangeGame.Phase.SWAPPING:
				for other in 9:
					if other == seat:
						if copy.holdings[other] == host.holdings[other] and copy.holdings[other] != GemMarketCards.UNKNOWN:
							stats["seen_own"] += 1
						else:
							stats["wrong"] += 1
					elif copy.holdings[other] != GemMarketCards.UNKNOWN:
						stats["leaks"] += 1
				for slot in 3:
					if copy.common[slot] != GemMarketCards.UNKNOWN:
						stats["leaks"] += 1
				if copy.discard != GemMarketCards.UNKNOWN:
					stats["leaks"] += 1
				for other in 9:
					if other != seat and copy.bomb_takes[other] != 0:
						stats["leaks"] += 1
				if copy.swap_log != host.swap_log or copy.current_player_id() != host.current_player_id():
					stats["wrong"] += 1
	step_check.call()

	print("# out-of-turn and illegal commands are refused by the host")
	seats[6].submit({"type": "swap", "zone": "player", "index": 2})
	await create_timer(0.2).timeout
	check(host.swap_log.is_empty(), "Player 7 swapping out of turn is refused")
	seats[0].submit({"type": "swap", "zone": "common", "index": 7})
	await create_timer(0.2).timeout
	check(host.swap_log.is_empty(), "swapping with a common card that doesn't exist is refused")
	seats[0].submit({"type": "pass"})
	await create_timer(0.2).timeout
	check(host.swap_log.is_empty(), "there is no passing: Player 1 passing is refused")
	if host.must_swap_with_player(0):
		seats[0].submit({"type": "swap", "zone": "discard", "index": 0})
		await create_timer(0.2).timeout
		check(host.swap_log.is_empty(), "...and so is swapping it with the discard")

	print("# a whole 3-round match, each seat acting from its own machine")
	var guard := 0
	while not host.is_match_over() and guard < 200:
		guard += 1
		if host.phase == GemMarketExchangeGame.Phase.ROUND_OVER:
			await create_timer(0.3).timeout
			seats[5].submit({"type": "next_round", "deal_seed": 4})   # a guest may not deal
			await create_timer(0.15).timeout
			if host.round_number < 3 and not check(host.phase == GemMarketExchangeGame.Phase.ROUND_OVER, "(a guest's attempt to deal the next round is refused)"):
				break
			seats[0].submit({"type": "next_round", "deal_seed": rng.randi()})
			await create_timer(0.4).timeout
			step_check.call()
			continue
		var seat := host.current_player_id()
		var command: Dictionary
		var roll := rng.randf()
		if roll < 0.3 and not host.must_swap_with_player(seat):
			command = {"type": "swap", "zone": "common", "index": rng.randi() % 3}
		elif roll < 0.4 and not host.must_swap_with_player(seat):
			command = {"type": "swap", "zone": "discard", "index": 0}
		else:
			var other := rng.randi() % 9
			if other == seat:
				other = (other + 1) % 9
			command = {"type": "swap", "zone": "player", "index": other}
		seats[seat].submit(command)
		await create_timer(0.07).timeout
		step_check.call()
	check(host.is_match_over() and host.round_number == 3, "the match finished after 3 rounds")
	await create_timer(0.5).timeout
	check(stats["checks"] > 100 and stats["leaks"] == 0, "no guest's copy ever held another player's card, a common card, the discard or a bomb bonus while cards were face down")
	check(stats["wrong"] == 0 and stats["seen_own"] > 100, "...while each always knew its own card, the public log and whose turn it was (%d own-card checks over %d)" % [stats["seen_own"], stats["checks"]])
	var same := true
	for seat in seats:
		var copy := seats[seat].logic as GemMarketExchangeGame
		same = same and copy.holdings == host.holdings and copy.common == host.common and copy.discard == host.discard and copy.scores == host.scores and copy.winner_ids == host.winner_ids and copy.history == host.history
	if not same:
		for seat in seats:
			var copy := seats[seat].logic as GemMarketExchangeGame
			print("    seat %d: seq %d/%d phase %d/%d round %d/%d holdings_ok %s common_ok %s scores_ok %s" % [seat, copy.sequence, host.sequence, copy.phase, host.phase, copy.round_number, host.round_number, copy.holdings == host.holdings, copy.common == host.common, copy.scores == host.scores])
	check(same, "after the final reveal all 9 peers hold exactly the host's cards, scores and winners")
	var top: int = host.scores.max()
	check(not host.winner_ids.is_empty() and host.scores[host.winner_ids[0]] == top, "a winner was decided (top score %d)" % top)
	_cleanup(controllers)

func _cleanup(controllers: Array[NetworkController]) -> void:
	for controller in controllers:
		var branch := controller.get_parent()
		controller.shutdown()
		set_multiplayer(null, branch.get_path())
		branch.queue_free()
