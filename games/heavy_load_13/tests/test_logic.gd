extends SceneTree
## Rules test for Heavy 13:
##   godot --headless --path . --script games/heavy_load_13/tests/test_logic.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func new_game(players: int = 7, overrides: Dictionary = {}, seed_value: int = 1) -> HeavyLoad13Game:
	var settings := TestSettings.of(&"heavy_load_13", overrides)
	settings.set_value(SettingsSchema.PLAYERS_KEY, players)
	var game := HeavyLoad13Game.new()
	game.start_match(settings, seed_value)
	return game

func pick_all(game: HeavyLoad13Game, picks: Array) -> Array:
	# picks: [[card, coin], ...] one per player
	var events: Array = []
	for player in picks.size():
		var command := {"type": "pick", "player": player, "card": picks[player][0], "coin": picks[player][1]}
		var problem := game.validate(command, player)
		if problem != "":
			print("    rejected: ", problem)
		events.append_array(game.execute(command))
	return events

func place(game: HeavyLoad13Game, player: int, scale: String = "") -> Array:
	var command := {"type": "place", "player": player, "scale": scale}
	check(game.validate(command, player) == "", "player %d may place" % player)
	return game.execute(command)

func finish_round(game: HeavyLoad13Game) -> void:
	while game.phase == HeavyLoad13Game.Phase.PLACING:
		var actor := game.current_actor()
		var scale := "red" if game.coin_of(actor) == "rainbow" else ""
		game.execute({"type": "place", "player": actor, "scale": scale})

func _init() -> void:
	print("# setup")
	var g := new_game()
	check(g.player_count == 7 and g.round_number == 1 and g.phase == HeavyLoad13Game.Phase.PICKING, "7 players, round 1, picking")
	check(g.hands[0].size() == 7 and g.coins[0]["red"] == 2 and g.coins[0]["rainbow"] == 1 and g.coins[0].values().reduce(func(a, b): return a + b) == 7, "cards 0-6, 2 each of red/blue/green and ONE rainbow (7 chips)")
	check(g.token == 0, "player 1 holds the token first")
	check(new_game(7, {"random_token": true}, 5).token in range(7), "random token option")

	print("# secret picks")
	g = new_game()
	var events := g.execute({"type": "pick", "player": 2, "card": 4, "coin": "blue"})
	check(g.locked[2] and not g.locked[1], "locking is public")
	var hidden := g.events_for_player(events, 3)
	check(hidden[0]["card"] == -1 and hidden[0]["coin"] == "", "other players don't receive the pick")
	check(g.events_for_player(events, 2)[0]["card"] == 4, "the owner does")
	check(g.validate({"type": "pick", "player": 2, "card": 1, "coin": "red"}, 2) != "", "no changing your mind")
	check(g.validate({"type": "pick", "player": 3, "card": 1, "coin": "red"}, 2) != "", "can't pick for someone else")
	check(g.validate({"type": "pick", "player": 3, "card": 9, "coin": "red"}, 3) != "", "bad card refused")
	var viewer := new_game()
	viewer.set_viewer(5)
	viewer.start_match(TestSettings.of(&"heavy_load_13"), 1)
	viewer.apply_events(hidden)
	check(viewer.locked[2] and viewer.picks[2].is_empty(), "a viewer copy knows only that player 3 locked in")
	var snap := g.snapshot_for_player(5)
	check(snap["players"][2]["pick"].is_empty(), "snapshots hide others' picks while picking")

	print("# spectators see every pick")
	var spectator := new_game()
	spectator.set_viewer(GameController.SPECTATOR_ID)
	spectator.start_match(TestSettings.of(&"heavy_load_13"), 1)
	var seen := g.events_for_player(events, GameController.SPECTATOR_ID)
	check(seen[0]["card"] == 4 and seen[0]["coin"] == "blue", "a spectator is sent the pick as it is locked in")
	spectator.apply_events(seen)
	check(spectator.locked[2] and spectator.picks[2] == g.picks[2] and not spectator.picks[2].is_empty(), "its copy knows player 3's pick")
	var spec_snap := g.snapshot_for_player(GameController.SPECTATOR_ID)
	check(spec_snap["players"][2]["pick"] == g.players[2].to_dict()["pick"] and not spec_snap["players"][2]["pick"].is_empty(), "a spectator's snapshot carries picks while picking")

	print("# turn order: rainbow first, then high to low, ties clockwise from the token")
	g = new_game()
	# P1..P7 numbers/coins
	events = pick_all(g, [[3, "red"], [6, "blue"], [3, "green"], [1, "rainbow"], [5, "rainbow"], [6, "red"], [0, "blue"]])
	check(g.phase == HeavyLoad13Game.Phase.PLACING, "reveal once everyone has picked")
	check(g.queue == [4, 3, 1, 5, 0, 2, 6], "order is %s" % str(g.queue))
	check(g.hands[4].size() == 6 and not g.hands[4].has(5) and g.coins[4]["rainbow"] == 0, "revealed cards and coins are spent")
	check(g.reveal_order == [4, 3, 1, 5, 0, 2, 6], "reveal_order keeps the full turn order: %s" % str(g.reveal_order))
	var restored := new_game()
	restored.from_dict(g.to_dict())
	check(restored.reveal_order == g.reveal_order, "reveal_order survives a snapshot round-trip")
	# token elsewhere: ties flip
	g = new_game(7, {"random_token": false})
	g.token = 2
	var order := HeavyLoad13Game.compute_order([{"card": 3, "coin": "red"}, {"card": 3, "coin": "red"}, {"card": 3, "coin": "red"}, {"card": 3, "coin": "red"}, {"card": 3, "coin": "red"}, {"card": 3, "coin": "red"}, {"card": 3, "coin": "red"}], 2, 7)
	check(order == [2, 3, 4, 5, 6, 0, 1], "all tied: clockwise from the token (%s)" % str(order))

	print("# placing and collapsing")
	g = new_game(3)
	pick_all(g, [[6, "red"], [5, "red"], [4, "red"]])
	check(g.queue == [0, 1, 2], "order 6,5,4")
	place(g, 0)
	place(g, 1)
	check(g.scale_total("red") == 11 and g.scores == [0, 0, 0], "6 + 5 = 11, safe")
	events = place(g, 2)
	check(events.any(func(e): return e["type"] == HeavyLoad13Game.EV_COLLAPSED), "11 + 4 = 15 collapses")
	check(g.scores == [0, 0, -2], "placer takes both other cubes: -2")
	check(g.scales["red"].size() == 1 and g.scale_total("red") == 4 and g.scales["red"][0]["owner"] == 2, "placed cube stays alone")
	check(g.phase == HeavyLoad13Game.Phase.ROUND_OVER, "round over")
	check(g.validate({"type": "place", "player": 0, "scale": "red"}, 0) != "", "no placing after the round")

	print("# the token: moves one seat until someone is penalized, then goes to the last player penalized")
	g = new_game(3)
	pick_all(g, [[1, "blue"], [0, "blue"], [2, "green"]])
	finish_round(g)
	check(g.last_penalized() == -1 and g.next_token() == 1, "no penalty yet: the token just moves on")
	g.execute({"type": "next_round"})
	check(g.token == 1, "round 2: token with player 2")
	pick_all(g, [[6, "red"], [5, "red"], [4, "red"]])
	finish_round(g)   # 6 + 5 + 4 = 15: player 3 places last and takes 2
	check(g.scores == [0, 0, -2] and g.last_penalized() == 2, "player 3 was the last penalized")
	g.execute({"type": "next_round"})
	check(g.token == 2, "round 3: the token goes to the last penalized player")
	pick_all(g, [[0, "blue"], [1, "blue"], [3, "blue"]])
	finish_round(g)   # nobody collapses
	g.execute({"type": "next_round"})
	check(g.token == 2, "a round without penalties: the token stays with the last penalized player")
	var snapshot_game := new_game(3)
	snapshot_game.from_dict(g.to_dict())
	check(snapshot_game.last_penalized() == 2 and snapshot_game.next_token() == 2, "a restored snapshot agrees (it is worked out from the history)")

	print("# two penalties in one round: the one who took the later collapse is the last penalized")
	g = new_game(6)
	pick_all(g, [[6, "red"], [6, "blue"], [6, "red"], [6, "blue"], [1, "red"], [1, "blue"]])
	finish_round(g)   # order 0,1,2,3,4,5: player 5 (blue) collapses after player 4 (red)
	check(g.scores == [0, 0, 0, 0, -2, -2], "players 5 and 6 each took two cubes (%s)" % str(g.scores))
	check(g.last_penalized() == 5 and g.next_token() == 5, "the later collapse wins: player 6 is the last penalized")
	check(g.penalty_stamps(0).all(func(stamp): return stamp == -1), "before round 1 nobody had a penalty")
	var tied_ranks := RoundSummaryScreen.ranks_for(g.scores, g.penalty_stamps())
	check(tied_ranks[4] == 4 and tied_ranks[5] == 5, "tied on -2: the most recently penalized (player 6) ranks below player 5")
	var flipped := RoundSummaryScreen.ranks_for(g.scores, [-1, -1, -1, -1, 205, 104])
	check(flipped[4] == 5 and flipped[5] == 4, "and if player 5 were the more recent one, the two swap")

	print("# exactly 13 collapses; 12 does not")
	g = new_game(3)
	pick_all(g, [[6, "blue"], [6, "blue"], [1, "blue"]])
	place(g, 0); place(g, 1)
	check(g.scale_total("blue") == 12 and g.scores[1] == 0, "12 is safe")
	place(g, 2)
	check(g.scores[2] == -2 and g.scale_total("blue") == 1, "12 + 1 = 13 collapses")

	print("# coin colour decides the scale; rainbow chooses")
	g = new_game(3)
	pick_all(g, [[2, "green"], [3, "rainbow"], [1, "blue"]])
	check(g.queue == [1, 0, 2], "rainbow first")
	check(g.validate({"type": "place", "player": 1, "scale": ""}, 1) != "", "rainbow must name a scale")
	place(g, 1, "blue")
	check(g.validate({"type": "place", "player": 0, "scale": "red"}, 0) != "", "a green coin can't go on red")
	place(g, 0)
	check(g.scales["green"].size() == 1 and g.scales["blue"].size() == 1, "cubes landed on blue and green")

	print("# passing is a stack: the last to pass goes first among the passers")
	g = new_game(4)
	pick_all(g, [[6, "red"], [5, "blue"], [4, "green"], [3, "red"]])
	check(g.validate({"type": "pass", "player": 1}, 1) != "", "only the player to act may pass")
	g.execute({"type": "pass", "player": 0})
	g.execute({"type": "pass", "player": 1})
	check(g.queue == [2, 3] and g.passed == [0, 1], "two passed")
	place(g, 2); place(g, 3)
	check(g.current_actor() == 1, "last to pass (player 2) goes first of the passers")
	check(g.validate({"type": "pass", "player": 1}, 1) != "", "no passing again")
	place(g, 1)
	check(g.current_actor() == 0, "first to pass goes last")
	place(g, 0)
	check(g.phase == HeavyLoad13Game.Phase.ROUND_OVER, "round ends after the last passer")
	check(g.plays.map(func(p): return p["player"]) == [2, 3, 1, 0], "placement log order")

	print("# token moves, scales persist, hands refresh after round 7")
	g = new_game(3)
	# A set holds 2 red, 2 blue, 2 green and ONE rainbow, so each player walks through those 7 chips.
	var chip_order := ["red", "red", "blue", "blue", "green", "green", "rainbow"]
	for round in range(1, 15):
		check(g.round_number == round, "round %d is under way" % round) if round in [1, 7, 8, 14] else null
		pick_all(g, [[(round - 1) % 7, chip_order[(round - 1) % 7]], [round % 7, chip_order[(round + 1) % 7]], [(round + 1) % 7, chip_order[(round + 3) % 7]]])
		finish_round(g)
		if round == 7:
			check(g.hands[0].is_empty(), "all seven cards are spent after round 7")
		if round < 14:
			var token_before := g.token
			var expected_token := g.last_penalized() if g.last_penalized() >= 0 else (token_before + 1) % 3
			g.execute({"type": "next_round"})
			check(g.token == expected_token, "round %d: token goes to the last penalized player (or on one seat)" % (round + 1)) if round in [1, 7] else null
			if round == 7:
				check(g.hands[0].size() == 7 and g.coins[0]["red"] == 2 and g.coins[2]["rainbow"] == 1, "new cards and coins in round 8")
				check(g.scales["red"].size() + g.scales["blue"].size() + g.scales["green"].size() > 0, "scales are not cleared")
	check(g.phase == HeavyLoad13Game.Phase.MATCH_OVER and g.round_number == 14, "match over after 14 rounds")
	var best: int = g.scores.max()
	check(g.winner_ids.all(func(id): return g.scores[id] == best) and not g.winner_ids.is_empty(), "winners have the top score (%s, scores %s)" % [str(g.winner_ids), str(g.scores)])
	check(g.validate({"type": "next_round"}, -1) != "", "nothing after the end")

	print("# clear-each-round variant")
	g = new_game(3, {"clear_each_round": true})
	pick_all(g, [[1, "red"], [1, "blue"], [1, "green"]])
	finish_round(g)
	g.execute({"type": "next_round"})
	check(g.scales["red"].is_empty(), "scales emptied")

	print("# random full matches: invariants, secrecy and snapshots (all player counts)")
	for count in range(3, 8):
		for seed_value in range(1, 21):
			fuzz(count, seed_value)

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func fuzz(count: int, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + count
	var host := new_game(count, {}, seed_value)
	var guests: Array = []
	for player in count:
		var copy := HeavyLoad13Game.new()
		copy.set_viewer(player)
		copy.start_match(TestSettings.of(&"heavy_load_13", {SettingsSchema.PLAYERS_KEY: count}), seed_value)
		guests.append(copy)
	var ok := true
	var steps := 0
	while host.phase != HeavyLoad13Game.Phase.MATCH_OVER and steps < 5000:
		steps += 1
		var command: Dictionary
		match host.phase:
			HeavyLoad13Game.Phase.PICKING:
				var pending: Array = []
				for player in count:
					if not host.locked[player]:
						pending.append(player)
				var player: int = pending[rng.randi() % pending.size()]
				var kinds: Array = []
				for kind in HeavyLoad13Game.COIN_KINDS:
					if host.coins[player][kind] > 0:
						kinds.append(kind)
				command = {"type": "pick", "player": player, "card": host.hands[player].pick_random(), "coin": kinds.pick_random()}
			HeavyLoad13Game.Phase.PLACING:
				var actor := host.current_actor()
				if host.can_pass(actor) and rng.randf() < 0.3:
					command = {"type": "pass", "player": actor}
				else:
					command = {"type": "place", "player": actor, "scale": host.legal_scales(actor).pick_random()}
			_:
				command = {"type": "next_round"}
		if host.validate(command, command.get("player", -1)) != "":
			ok = false
			print("    invalid generated command: ", command, " ", host.validate(command, command.get("player", -1)))
			break
		var before_scores: Array = host.scores.duplicate()
		var events := host.execute(command)
		for player in count:
			guests[player].apply_events(host.events_for_player(events, player))
		# invariants
		for scale in HeavyLoad13Game.SCALES:
			if host.scale_total(scale) >= HeavyLoad13Game.LIMIT:
				ok = false
				print("    scale left at or above the limit")
		for player in count:
			if host.scores[player] > before_scores[player]:
				ok = false
		if host.phase == HeavyLoad13Game.Phase.PICKING:
			for player in count:
				for other in count:
					if other != player and not guests[player].picks[other].is_empty():
						ok = false
						print("    SECRET LEAKED to player ", player)
		if host.phase == HeavyLoad13Game.Phase.PICKING and steps % 7 == 0:
			var restored := HeavyLoad13Game.new()
			restored.from_dict(host.snapshot_for_player(0))
			if restored.snapshot_for_player(0) != host.snapshot_for_player(0):
				ok = false
				print("    snapshot did not round-trip")
	if host.phase != HeavyLoad13Game.Phase.MATCH_OVER:
		ok = false
	# Everyone's copy ends in the same public state.
	for player in count:
		for key in ["scales", "scores", "history", "phase", "round_number", "hands", "coins", "winner_ids"]:
			if host.get(key) != guests[player].get(key):
				ok = false
				print("    guest %d differs in %s" % [player, key])
	var total_cubes := 0
	for scale in HeavyLoad13Game.SCALES:
		total_cubes += host.scales[scale].size()
	var taken: int = -host.scores.reduce(func(sum, s): return sum + s, 0)
	if seed_value == 1 or not ok:
		check(ok and host.round_number == 14 and host.history.size() == 14 and total_cubes + taken == 14 * count,
			"%d players, seed %d: full match, %d cubes = %d on scales + %d taken" % [count, seed_value, 14 * count, total_cubes, taken])
