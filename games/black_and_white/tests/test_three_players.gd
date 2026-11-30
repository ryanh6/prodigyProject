extends SceneTree
## Black and White with three players (winner stays on) and with the shuffle option:
##   godot --headless --path . --script games/black_and_white/tests/test_three_players.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func types(events: Array) -> Array:
	return events.map(func(e): return StringName(e["type"]))

func settings(overrides: Dictionary) -> GameSettings:
	var all := {"coin_toss_first_round": false, "loser_goes_second": false}
	all.merge(overrides, true)
	return TestSettings.of(&"black_and_white", all)

## `winner` (a side) wins five rounds in a row: 1, 2, 3, 4, 5 against 0, 1, 2, 3, 4.
func side_wins_match(g: BlackWhiteGame, winner: int) -> Array:
	var events: Array = []
	var high := [1, 2, 3, 4, 5]
	var low := [0, 1, 2, 3, 4]
	for i in BlackWhiteGame.wins_needed():
		var first := g.current_player_id
		for side in [first, 1 - first]:
			var tile: int = high[i] if side == winner else low[i]
			events.append_array(g.execute({"type": "place", "tile": tile}))
		if g.phase == BlackWhiteGame.Phase.ROUND_OVER:
			g.execute({"type": "next_round"})
	return events

## Every round a tie (same numbers), so the match is drawn after nine rounds.
func draw_match(g: BlackWhiteGame) -> Array:
	var events: Array = []
	for tile in BlackWhiteGame.TILE_COUNT:
		events.append_array(g.execute({"type": "place", "tile": tile}))
		events.append_array(g.execute({"type": "place", "tile": tile}))
		if g.phase == BlackWhiteGame.Phase.ROUND_OVER:
			g.execute({"type": "next_round"})
	return events

func _init() -> void:
	print("# two players: nothing changes")
	var two := BlackWhiteGame.new()
	two.start_match(settings({}), 3)
	check(two.seat_count == 2 and two.table == [0, 1] and two.waiting_seat == -1, "two players sit at [0, 1], nobody waits")
	var events := side_wins_match(two, 1)
	check(types(events).has(BlackWhiteGame.EV_MATCH_ENDED) and not types(events).has(BlackWhiteGame.EV_DUEL_ENDED), "the match ends the game, as before")
	check(two.match_winner_id == 1 and two.phase == BlackWhiteGame.Phase.MATCH_OVER, "Player 2 wins")

	print("# three players: winner stays on")
	var g := BlackWhiteGame.new()
	g.start_match(settings({"player_count": 3}), 3)
	check(g.seat_count == 3 and g.table == [0, 1] and g.waiting_seat == 2, "seats 1 and 2 play, seat 3 waits")
	check(g.validate({"type": "place", "tile": 4}, 2) != "", "the waiting seat can't play")
	events = side_wins_match(g, 0)
	check(types(events).has(BlackWhiteGame.EV_DUEL_ENDED) and not types(events).has(BlackWhiteGame.EV_MATCH_ENDED), "the first match doesn't end the game")
	check(g.phase == BlackWhiteGame.Phase.MATCH_DONE and g.streak_seat == 0 and g.streak == 1, "seat 1 has won once in a row")
	check(g.validate({"type": "next_round"}, 0) != "" and g.validate({"type": "next_match"}, 0) == "", "next comes the next match")
	events = g.execute({"type": "next_match"})
	check(types(events) == [BlackWhiteGame.EV_DUEL_STARTED, BlackWhiteGame.EV_ROUND_STARTED], "a new match starts")
	check(g.table == [0, 2] and g.waiting_seat == 1, "the winner (seat 1) plays the one who waited (seat 3); seat 2 waits")
	check(g.wins == [0, 0] and g.round_number == 1 and g.hands[0].size() == 9 and g.hands[1].size() == 9, "fresh scores and full hands")
	check(g.validate({"type": "place", "tile": 4}, 1) != "", "now seat 2 can't play")
	events = side_wins_match(g, 1)   # seat 3 beats seat 1
	check(g.streak_seat == 2 and g.streak == 1 and g.phase == BlackWhiteGame.Phase.MATCH_DONE, "seat 3 breaks the streak: 1 in a row")
	g.execute({"type": "next_match"})
	check(g.table == [2, 1] and g.waiting_seat == 0, "seat 3 stays on and plays seat 2")

	print("# a draw: the same two again")
	events = draw_match(g)
	check(types(events).has(BlackWhiteGame.EV_DUEL_ENDED) and g.last_match_winner == -1, "a drawn match")
	check(g.streak_seat == 2 and g.streak == 1, "the streak is kept")
	g.execute({"type": "next_match"})
	check(g.table == [2, 1] and g.waiting_seat == 0, "the same two play again")
	events = side_wins_match(g, 0)   # seat 3 again: two in a row
	check(types(events).has(BlackWhiteGame.EV_MATCH_ENDED) and g.phase == BlackWhiteGame.Phase.MATCH_OVER, "two wins in a row end the game")
	check(g.match_winner_id == 2 and g.matches.size() == 4, "seat 3 is the champion after four matches")

	print("# secrets with three players")
	var host := BlackWhiteGame.new()
	host.start_match(settings({"player_count": 3}), 9)
	var waiting := BlackWhiteGame.new()
	waiting.set_viewer(2)
	waiting.start_match(settings({"player_count": 3}), 9)
	check(waiting.hands[0].is_empty() and waiting.hands[1].is_empty(), "the waiting seat knows nobody's tiles")
	var batch := host.execute({"type": "place", "tile": 8})
	check(host.events_for_player(batch, 2)[0]["tile"] == BlackWhiteGame.NO_TILE, "nor which tile was placed")
	check(host.events_for_player(batch, 0)[0]["tile"] == 8, "the player who placed it knows")
	var snap := host.snapshot_for_player(2)
	check(snap["hands"][0].is_empty() and snap["hands"][1].is_empty(), "its snapshot hides both hands")
	waiting.apply_events(host.events_for_player(batch, 2))
	check(waiting.placed_color[0] == &"black", "but it sees the colour")
	var copy := BlackWhiteGame.new()
	copy.from_dict(g.to_dict())
	check(copy.to_dict() == g.to_dict(), "a three-player game round-trips through to_dict / from_dict")

	print("# shuffle tiles")
	var plain := BlackWhiteGame.new()
	plain.start_match(settings({}), 4)
	check(plain.players[0].layout == BlackWhiteGame.DEFAULT_LAYOUT, "without the option the tiles lie whites, then blacks")
	var mixed := 0
	for match_seed in 20:
		var s := BlackWhiteGame.new()
		s.start_match(settings({"shuffle_tiles": true}), match_seed)
		var shuffled: Array = Array(s.players[0].layout)
		if shuffled.count(&"white") == 4 and shuffled.count(&"black") == 5 and shuffled != Array(BlackWhiteGame.DEFAULT_LAYOUT):
			mixed += 1
	check(mixed >= 15, "with it the four whites and five blacks lie in a random order (%d of 20 differ)" % mixed)
	var sg := BlackWhiteGame.new()
	sg.start_match(settings({"shuffle_tiles": true}), 7)
	var layout: Array = sg.players[0].layout
	var white_spot := layout.find(&"white")
	var black_spot := layout.find(&"black")
	check(sg.validate({"type": "place", "tile": 3}, 0) != "", "a placement must say which spot it comes from")
	check(sg.validate({"type": "place", "tile": 3, "position": black_spot}, 0) != "", "the spot must hold that colour")
	check(sg.validate({"type": "place", "tile": 3, "position": white_spot}, 0) == "", "a white spot for a white tile is fine")
	batch = sg.execute({"type": "place", "tile": 3, "position": white_spot})
	check(sg.players[0].gone[white_spot], "that spot is now empty")
	var guest_view: Dictionary = sg.events_for_player(batch, 1)[0]
	check(guest_view["position"] == white_spot and guest_view["tile"] == BlackWhiteGame.NO_TILE, "the opponent sees the spot, not the number")
	var seen_copy := BlackWhiteGame.new()
	seen_copy.from_dict(sg.to_dict())
	check(seen_copy.players[0].gone == sg.players[0].gone and seen_copy.players[0].layout == sg.players[0].layout, "layouts and gaps survive a snapshot")

	print("# bots play three-player and shuffled games")
	for level in BotBrain.LEVEL_NAMES:
		var finished := 0
		for match_seed in 6:
			var game := BlackWhiteGame.new()
			game.start_match(settings({"player_count": 3, "shuffle_tiles": true, "coin_toss_first_round": true, "loser_goes_second": true}), match_seed)
			var brain := BlackAndWhiteBot.new()
			brain.level = BotBrain.level_from_name(level)
			brain.rng.seed = match_seed
			var steps := 0
			while not game.is_match_over() and steps < 2000:
				steps += 1
				if game.phase == BlackWhiteGame.Phase.ROUND_OVER:
					game.execute({"type": "next_round"})
					continue
				if game.phase == BlackWhiteGame.Phase.MATCH_DONE:
					game.execute({"type": "next_match"})
					continue
				var seat := brain.next_actor(game, [0, 1, 2])
				var command := brain.choose(game, seat)
				var problem := game.validate(command, seat)
				if problem != "":
					check(false, "%s bot: %s (%s)" % [level, problem, str(command)])
					break
				game.execute(command)
			if game.is_match_over():
				finished += 1
		check(finished == 6, "%s bots finish 6 three-player games" % level)

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
