extends SceneTree
## Headless rules test for Gradation:
##   godot --headless --path . --script games/gradation/tests/test_logic.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func classic() -> GameSettings:
	return TestSettings.of(&"gradation", {"coin_toss_first_round": false})   # Player 2 places second

func new_game(settings: GameSettings = null, viewer: int = -1) -> GradationGame:
	var g := GradationGame.new()
	g.set_viewer(viewer)
	g.start_match(settings if settings != null else classic(), 1)
	return g

func types(events: Array) -> Array:
	return events.map(func(e): return StringName(e["type"]))

const A := [9, 0, 5, 3, 5, 1, 7]   # sorted: 0 1 3 5 5 7 9 = 30
const B := [2, 2, 4, 4, 6, 6, 6]   # three sixes: not allowed

func numbered(settings: GameSettings = null) -> GradationGame:
	var g := new_game(settings)
	g.execute({"type": "assign", "player": 0, "numbers": A})
	g.execute({"type": "assign", "player": 1, "numbers": [0, 2, 2, 4, 4, 6, 8]})   # = 26
	return g

## Plays the round: each player places the given slot (first placer first).
func play_round(g: GradationGame, first_slot: int, second_slot: int) -> Array:
	var events := g.execute({"type": "place", "tile": first_slot})
	events.append_array(g.execute({"type": "place", "tile": second_slot}))
	return events

func _init() -> void:
	print("# the numbers")
	check(GradationGame.numbers_problem(A) == "", "seven numbers, none more than twice, adding to 30: fine")
	check(GradationGame.numbers_problem(B) != "", "a number three times is refused")
	check(GradationGame.numbers_problem([9, 9, 8, 8, 0, 0, 1]) != "", "adding to 35 is refused")
	check(GradationGame.numbers_problem([1, 2, 3]) != "", "too few numbers are refused")
	check(GradationGame.numbers_problem([0, 1, 2, 3, 4, 5, 10]) != "", "10 is refused")
	check(GradationGame.numbers_problem([0, 1, 2, 3, 4, 5, 6.0]) != "", "non-integers are refused")
	check(GradationGame.sorted_numbers(A) == [0, 1, 3, 5, 5, 7, 9], "numbers are sorted lowest first")
	check(GradationGame.SLOT_COLORS == [&"black", &"dark", &"light", &"white", &"light", &"dark", &"black"], "the tiles lie as a gradient")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var all_legal := true
	for i in 300:
		all_legal = all_legal and GradationGame.numbers_problem(GradationGame.random_numbers(rng)) == ""
	check(all_legal, "300 random numberings are all legal")

	print("# numbering")
	var g := new_game()
	check(g.phase == GradationGame.Phase.NUMBERING and g.round_number == 0, "the match starts with numbering")
	check(g.validate({"type": "place", "tile": 0}, 0) != "", "no placing before numbering")
	check(g.validate({"type": "assign", "player": 0, "numbers": B}, 0) != "", "an illegal numbering is refused")
	check(g.validate({"type": "assign", "player": 1, "numbers": A}, 0) != "", "you can't number the other player's tiles")
	var events := g.execute({"type": "assign", "player": 0, "numbers": A})
	check(types(events) == [GradationGame.EV_NUMBERS_ASSIGNED], "one numbered, still waiting for the other")
	check(g.players[0].tiles == [0, 1, 3, 5, 5, 7, 9], "player 1's tiles hold the sorted numbers")
	check(g.validate({"type": "assign", "player": 0, "numbers": A}, 0) != "", "you can't number twice")
	events = g.execute({"type": "assign", "player": 1, "numbers": [0, 2, 2, 4, 4, 6, 8]})
	check(types(events) == [GradationGame.EV_NUMBERS_ASSIGNED, GradationGame.EV_ROUND_STARTED], "the second numbering starts round 1")
	check(g.phase == GradationGame.Phase.PLACING and g.round_number == 1 and g.current_player_id == 0, "round 1: Player 1 places first")

	print("# a round")
	g = numbered()
	check(g.validate({"type": "place", "tile": 7}, 0) != "", "slot 7 doesn't exist")
	events = g.execute({"type": "place", "tile": 6})   # Player 1's black 9
	check(types(events) == [GradationGame.EV_TILE_PLACED, GradationGame.EV_TURN_CHANGED], "placed, then the other's turn")
	check(g.players[0].placed_color == &"black" and g.players[0].colors_left[&"black"] == 1, "a black tile went down")
	check(g.validate({"type": "place", "tile": 6}, 0) != "", "not Player 1's turn any more")
	events = g.execute({"type": "place", "tile": 3})   # Player 2's white 4
	check(types(events).has(GradationGame.EV_ROUND_RESOLVED), "the round is decided")
	var resolved: Dictionary = events.filter(func(e): return StringName(e["type"]) == GradationGame.EV_ROUND_RESOLVED)[0]
	check(resolved["numbers"] == [9, 4] and resolved["winner_id"] == 0, "9 beats 4, and both numbers are in the event")
	check(g.history[0]["numbers"] == [9, 4] and g.history[0]["colors"] == [&"black", &"white"], "the history keeps both numbers and colours")
	check(g.wins == [1, 0] and g.phase == GradationGame.Phase.ROUND_OVER, "Player 1 scores")
	g.execute({"type": "next_round"})
	check(g.round_number == 2 and g.second_player_id == 1 and g.current_player_id == 0, "the loser places second again")
	check(g.validate({"type": "place", "tile": 6}, 0) != "", "a used tile can't be placed again")

	print("# ties and the match")
	g = numbered()
	play_round(g, 1, 0)   # 1 vs 0: P1
	g.execute({"type": "next_round"})
	check(g.second_player_id == 1, "loser (Player 2) goes second")
	play_round(g, 3, 1)   # 5 vs 2: P1
	g.execute({"type": "next_round"})
	play_round(g, 2, 2)   # 3 vs 2: P1
	g.execute({"type": "next_round"})
	check(g.wins == [3, 0], "3 - 0")
	events = play_round(g, 0, 3)   # 0 vs 4: P2
	check(g.wins == [3, 1] and g.phase == GradationGame.Phase.ROUND_OVER, "3 - 1")
	g.execute({"type": "next_round"})
	check(g.current_player_id == 1, "Player 1 lost, so Player 2 places first")
	events = play_round(g, 4, 4)   # P2 places 4, P1 places 5: P1
	check(types(events).has(GradationGame.EV_MATCH_ENDED) and g.match_winner_id == 0, "4 wins of 7 ends the match")
	check(GradationGame.wins_needed() == 4, "a majority of 7 is 4")
	g = numbered()
	g.players[1].tiles[0] = 0
	events = play_round(g, 0, 0)   # 0 vs 0
	check(g.ties == 1 and g.last_winner_id == -1, "equal numbers tie")

	print("# secrets")
	var host := new_game()
	var guest := new_game(null, 1)
	var batch := host.execute({"type": "assign", "player": 0, "numbers": A})
	guest.apply_events(host.events_for_player(batch, 1))
	check(guest.players[0].assigned and guest.players[0].tiles.is_empty(), "Player 2 learns Player 1 is done, not their numbers")
	batch = host.execute({"type": "assign", "player": 1, "numbers": [0, 2, 2, 4, 4, 6, 8]})
	guest.apply_events(host.events_for_player(batch, 1))
	check(guest.players[1].tiles == [0, 2, 2, 4, 4, 6, 8], "Player 2 knows their own numbers")
	batch = host.execute({"type": "place", "tile": 0})
	var seen: Array = host.events_for_player(batch, 1)
	check(seen[0]["tile"] == GradationGame.NO_TILE and seen[0]["number"] == GradationGame.NO_TILE and seen[0]["color"] == &"black",
		"Player 2 sees only the colour of Player 1's tile (not which black, not the number)")
	guest.apply_events(seen)
	batch = host.execute({"type": "place", "tile": 6})
	guest.apply_events(host.events_for_player(batch, 1))
	check(guest.players[0].placed_number == 0 and guest.history[0]["numbers"] == [0, 8], "once decided, both numbers are known")
	check(guest.wins == host.wins and guest.phase == host.phase, "the guest's copy agrees with the host")
	var spectator_view := host.events_for_player(batch, GameController.SPECTATOR_ID)
	check(spectator_view[0].has("number") and int(spectator_view[0]["number"]) == 8, "a spectator sees everything")

	print("# snapshots")
	var mid := numbered()
	mid.execute({"type": "place", "tile": 2})
	var copy := GradationGame.new()
	copy.from_dict(mid.to_dict())
	check(copy.to_dict() == mid.to_dict(), "to_dict / from_dict round-trips")
	var theirs := mid.snapshot_for_player(1)
	check(theirs["players"][0]["tiles"].is_empty() and theirs["players"][0]["placed_number"] == -1 and theirs["players"][1]["tiles"].size() == 7,
		"Player 2's snapshot hides Player 1's numbers and the tile just placed")
	var after := numbered()
	play_round(after, 0, 0)
	check(after.snapshot_for_player(1)["players"][0]["placed_number"] == 0, "after the round, the snapshot shows the revealed number")

	print("# timeouts")
	var timed := TestSettings.of(&"gradation", {"coin_toss_first_round": false, "turn_timer": true})
	g = new_game(timed)
	g.execute({"type": "assign", "player": 1, "numbers": A})
	var serial := g.turn_clock_serial()
	check(serial >= 0, "numbering is on the clock")
	check(g.validate({"type": "timeout", "serial": serial}, -1) == "", "the host's timeout is accepted")
	events = g.execute({"type": "timeout", "serial": serial})
	check(g.players[0].assigned and GradationGame.numbers_problem(g.players[0].tiles) == "" and g.phase == GradationGame.Phase.PLACING,
		"the late player gets random legal numbers and round 1 starts")
	serial = g.turn_clock_serial()
	g.execute({"type": "timeout", "serial": serial})
	check(g.players[0].placed_color != &"" and g.current_player_id == 1, "a placing timeout puts a random tile down")

	print("# bots play whole matches")
	for level in BotBrain.LEVEL_NAMES:
		var finished := 0
		for match_seed in 12:
			var game := GradationGame.new()
			game.start_match(TestSettings.of(&"gradation", {}), match_seed)
			var brain := GradationBot.new()
			brain.level = BotBrain.level_from_name(level)
			brain.rng.seed = match_seed
			var steps := 0
			while not game.is_match_over() and steps < 100:
				steps += 1
				if game.phase == GradationGame.Phase.ROUND_OVER:
					game.execute({"type": "next_round"})
					continue
				var seat := brain.next_actor(game, [0, 1])
				var command := brain.choose(game, seat)
				var problem := game.validate(command, seat)
				if problem != "":
					check(false, "%s bot made an illegal move: %s (%s)" % [level, problem, str(command)])
					break
				game.execute(command)
			if game.is_match_over():
				finished += 1
		check(finished == 12, "%s bots finish 12 matches with legal moves" % level)

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
