extends SceneTree
## Otrio's rules without a screen: the board and its slots, lines of any sizes, turn order for 2, 3 and 4 players,
## skipped colours, the board clearing, both ways to win, timeouts, snapshots and bots playing whole matches:
##   godot --headless --path . --script games/otrio/tests/test_logic.gd

var failures := 0


func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)


func _init() -> void:
	run.call_deferred()


func settings(count: int, values: Dictionary = {}) -> GameSettings:
	var made := GameSettings.create(GameRegistry.find(&"otrio").settings_schema())
	made.set_value(SettingsSchema.PLAYERS_KEY, count)
	for key in values:
		made.set_value(key, values[key])
	return made


func new_game(count: int, values: Dictionary = {}, seed: int = 7) -> OtrioGame:
	var game := OtrioGame.new()
	game.start_match(settings(count, values), seed)
	return game


func types(events: Array) -> Array:
	return events.map(func(e: Dictionary) -> StringName: return StringName(e["type"]))


## Places for whoever is up; fails the test if refused.
func place(game: OtrioGame, cell: int, size: int) -> Array:
	var command := {"type": "place", "player": game.current_player(), "cell": cell, "size": size}
	var problem := game.validate(command, game.current_player())
	if problem != "":
		check(false, "place %d/%d accepted (%s)" % [cell, size, problem])
		return []
	return game.execute(command)


func run() -> void:
	board_rules()
	turns_and_colours()
	scoring()
	boards_and_matches()
	timeouts_and_snapshots()
	bots()
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


func board_rules() -> void:
	print("# the board: nine spaces, three slots each")
	var board := OtrioBoard.new()
	check(board.free_count() == 27 and not board.is_full(), "27 free slots on a new board")
	board.place(4, OtrioBoard.SMALL, 0)
	board.place(4, OtrioBoard.LARGE, 1)
	check(board.can_place(4, OtrioBoard.MEDIUM) == "" and board.can_place(4, OtrioBoard.SMALL) != "",
		"a space holds one ring of each size, any colours")
	check(board.can_place(9, 0) != "" and board.can_place(0, 3) != "" and board.can_place("4", 0) != "", "no such space or ring")
	check(board.has_colour(4, 0) and board.has_colour(4, 1) and not board.has_colour(4, 2), "a space knows which colours it holds")
	board.place(0, OtrioBoard.LARGE, 0)
	check(board.lines_completed_by(8, 0) == [[0, 4, 8]], "a line of one colour in any sizes (large, small, then anything) completes")
	check(board.lines_completed_by(4, 0).is_empty(), "a second ring of a colour already in the space completes nothing new")
	check(OtrioBoard.lines_through(4).size() == 4 and OtrioBoard.lines_through(0).size() == 3 and OtrioBoard.lines_through(1).size() == 2,
		"the centre is on four lines, a corner three, an edge two")
	var copy := OtrioBoard.from_dict(board.to_dict())
	check(copy.cells == board.cells, "the board round-trips")


func turns_and_colours() -> void:
	print("# who plays which colours, in what order")
	var four := new_game(4)
	check(four.players.size() == 4 and four.colour_order == [0, 1, 2, 3], "four players, four colours")
	check(four.players.all(func(p: OtrioPlayer) -> bool: return p.colours.size() == 1 and p.total_left(p.colours[0]) == 9),
		"each with three small, three medium and three large rings")
	var first := four.current_player()
	check(first == four.colour_order[four.first_index] and four.turn_clock_serial() >= 0, "the first colour comes from the seed and is on the clock")
	check(four.play_order()[0] == first and four.play_order().size() == 4, "the player strip's order starts with whoever starts the board")
	var nobody := (first + 1) % 4
	check(four.validate({"type": "place", "player": nobody, "cell": 0, "size": 0}, nobody) != "", "it isn't anyone else's turn")
	check(four.validate({"type": "place", "player": first, "cell": 0, "size": 0}, nobody) != "", "nobody plays for someone else online")
	place(four, 0, 0)
	check(four.current_player() == (first + 1) % 4, "the turn passes round the table")

	var three := new_game(3)
	check(three.colour_order == [0, 1, 2] and three.owner_of(3) == -1, "three players leave the fourth colour out")
	var two := new_game(2, {}, 11)
	check(two.colour_order == [0, 1, 2, 3] and two.players[0].colours == [0, 2] and two.players[1].colours == [1, 3],
		"two players play two colours each (red and blue, green and orange)")
	var seats: Array = []
	var colours: Array = []
	for step in 4:
		seats.append(two.current_player())
		colours.append(two.current_colour())
		place(two, step, 0)
	check(seats[0] != seats[1] and seats[0] == seats[2] and seats[1] == seats[3] and colours.duplicate() != colours.slice(0, 1) and \
		colours[0] != colours[2], "...and the turn goes colour by colour, so they alternate: %s / %s" % [seats, colours])
	check(two.play_order().size() == 2, "the strip shows two seats")


func scoring() -> void:
	print("# points")
	var game := new_game(3, {}, 3)
	game.first_index = 0
	game.turn_index = 0
	# Red (0) builds the top row in three sizes; green and blue play elsewhere.
	place(game, 0, OtrioBoard.SMALL)    # red
	place(game, 4, OtrioBoard.SMALL)    # green
	place(game, 8, OtrioBoard.SMALL)    # blue
	place(game, 1, OtrioBoard.LARGE)    # red
	place(game, 4, OtrioBoard.MEDIUM)   # green
	place(game, 8, OtrioBoard.MEDIUM)   # blue
	var events := place(game, 2, OtrioBoard.MEDIUM)   # red completes 0-1-2
	var placed: Dictionary = events[0]
	check(placed["type"] == OtrioGame.EV_PLACED and int(placed["points"]) == 1 and placed["lines"] == [[0, 1, 2]],
		"three in a row in mixed sizes scores a point")
	check(game.players[0].score == 1 and game.players[0].round_gain == 1, "red has 1 point")
	check(game.phase == OtrioGame.Phase.PLAYING and types(events).has(OtrioGame.EV_TURN_STARTED), "play goes on after a point")
	place(game, 5, OtrioBoard.SMALL)   # green
	place(game, 6, OtrioBoard.SMALL)   # blue
	events = place(game, 2, OtrioBoard.LARGE)   # red again in a space it already has
	check(int(events[0]["points"]) == 0 and game.players[0].score == 1, "the same line doesn't score twice")

	print("# one ring, two lines")
	var double := new_game(4, {}, 5)
	double.board.place(0, 0, 2)
	double.board.place(8, 0, 2)
	double.board.place(1, 0, 2)
	double.board.place(7, 0, 2)
	double.turn_index = 2   # blue's turn
	var both := place(double, 4, OtrioBoard.LARGE)
	check(int(both[0]["points"]) == 2 and double.players[2].score == 2, "a ring that completes a diagonal and a column scores 2")


func boards_and_matches() -> void:
	print("# a full board clears and the next round starts with the next player")
	var game := new_game(3, {&"match_mode": OtrioGame.MODE_ROUNDS, &"rounds": 2}, 21)
	var starter := game.first_index
	var last: Array = []
	var guard := 0
	while game.phase == OtrioGame.Phase.PLAYING and guard < 40:
		var moves := game.legal_moves(game.current_colour())
		last = place(game, int(moves[0][0]), int(moves[0][1]))
		guard += 1
	check(guard == 27 and game.board.is_full(), "three players fill the 27 slots exactly (%d rings)" % guard)
	check(game.phase == OtrioGame.Phase.ROUND_OVER and types(last).has(OtrioGame.EV_ROUND_ENDED) and game.turn_clock_serial() == -1,
		"the board is over, and nobody is on the clock")
	check(game.validate({"type": "place", "player": 0, "cell": 0, "size": 0}, -1) != "", "no placing between boards")
	var events := game.execute({"type": "next_round"})
	check(types(events) == [OtrioGame.EV_ROUND_STARTED, OtrioGame.EV_TURN_STARTED] and game.round_number == 2, "next_round starts board 2")
	check(game.board.free_count() == 27 and game.players.all(func(p: OtrioPlayer) -> bool: return p.total_left(p.colours[0]) == 9 and p.round_gain == 0),
		"the board is cleared and every supply refilled")
	check(game.first_index == (starter + 1) % 3, "the next colour starts")
	guard = 0
	while game.phase == OtrioGame.Phase.PLAYING and guard < 40:
		var moves := game.legal_moves(game.current_colour())
		last = place(game, int(moves[0][0]), int(moves[0][1]))
		guard += 1
	check(game.phase == OtrioGame.Phase.MATCH_OVER and types(last).has(OtrioGame.EV_MATCH_ENDED), "fixed rounds: the match ends after the last board")
	var best: int = game.scores.max()
	check(game.winner_ids.all(func(seat: int) -> bool: return game.scores[seat] == best) and not game.winner_ids.is_empty(),
		"the most points wins (ties share): %s with %s" % [game.winner_ids, game.scores])

	print("# four players: the board fills with rings to spare")
	var four := new_game(4, {}, 2)
	var count := 0
	while four.phase == OtrioGame.Phase.PLAYING and count < 40:
		var moves := four.legal_moves(four.current_colour())
		place(four, int(moves[moves.size() - 1][0]), int(moves[moves.size() - 1][1]))
		count += 1
	check(four.phase != OtrioGame.Phase.PLAYING and (four.board.is_full() or four.is_match_over()), "the board ends full (or someone won first) after %d rings" % count)

	print("# a colour with no ring that fits is skipped")
	var stuck := new_game(3, {}, 4)
	stuck.turn_index = 0
	for cell in OtrioBoard.CELLS:   # every large slot full
		stuck.board.place(cell, OtrioBoard.LARGE, 1 if cell % 2 == 0 else 2)
	stuck.players[1].stock[1] = [1, 1, 0]
	stuck.players[2].stock[2] = [0, 0, 3]   # blue has only large rings left: nothing fits
	var played := place(stuck, 0, OtrioBoard.SMALL)
	var skipped := played.filter(func(e: Dictionary) -> bool: return e["type"] == OtrioGame.EV_TURN_SKIPPED)
	check(stuck.current_colour() == 1 and skipped.is_empty(), "green can still play")
	played = place(stuck, 1, OtrioBoard.SMALL)
	skipped = played.filter(func(e: Dictionary) -> bool: return e["type"] == OtrioGame.EV_TURN_SKIPPED)
	check(skipped.size() == 1 and int(skipped[0]["colour"]) == 2 and stuck.current_colour() == 0, "blue is skipped, red is up again")

	print("# first to a score")
	var race := new_game(4, {&"target_score": 3}, 9)
	check(race.plays_to_points() and race.target_score() == 3, "Points to win: 3")
	race.players[0].score = 2
	race.turn_index = 0
	race.board.place(0, 0, 0)
	race.board.place(1, 0, 0)
	var won := place(race, 2, OtrioBoard.LARGE)
	check(types(won).has(OtrioGame.EV_MATCH_ENDED) and race.winner_ids == [0] and race.is_match_over(), "reaching the target wins at once, mid-board")
	check(race.validate({"type": "next_round"}, -1) != "", "nothing follows the end of the match")

	print("# the options")
	var schema := GameRegistry.find(&"otrio").settings_schema()
	var defaults := GameSettings.create(schema)
	check(defaults.get_value(&"match_mode") == OtrioGame.MODE_POINTS and defaults.get_int(&"target_score") == 5, "first to 5 points by default")
	check(schema.find(&"target_score").shown_when == &"match_mode" and schema.find(&"rounds").shown_value == OtrioGame.MODE_ROUNDS,
		"Points to win shows only in first-to-a-score mode, Rounds only in fixed-rounds mode")
	check(schema.find(&"target_score").is_shown_in(defaults) and not schema.find(&"rounds").is_shown_in(defaults), "...as the options screen asks")
	check(schema.has_key(&"turn_timer") and schema.has_key(&"turn_seconds") and defaults.turn_seconds() == 0, "the shared turn timer, off by default")


func timeouts_and_snapshots() -> void:
	print("# out of time")
	var game := new_game(4, {&"turn_timer": true, &"turn_seconds": 20}, 13)
	var seat := game.current_player()
	var serial := game.turn_clock_serial()
	check(game.turn_seconds() == 20 and game.validate({"type": "timeout", "serial": serial}, 1) != "", "only the host keeps the clock")
	var events := game.execute({"type": "timeout", "serial": serial})
	check(types(events)[0] == GameLogic.EV_TIMED_OUT and events[0]["player_ids"] == [seat], "the timeout says who ran out of time")
	check(types(events).has(OtrioGame.EV_PLACED) and game.board.free_count() == 26, "...and a random ring is placed for them")
	check(game.turn_clock_serial() != serial and game.validate({"type": "timeout", "serial": serial}, 0) != "", "a late timeout is refused")
	var again := new_game(4, {&"turn_timer": true}, 13)
	var repeat := again.execute({"type": "timeout", "serial": again.turn_clock_serial()})
	check(var_to_str(repeat) == var_to_str(events), "the random ring comes from the seed, so a replay repeats it")

	print("# snapshots")
	var copy := OtrioGame.new()
	copy.from_dict(game.to_dict())
	check(var_to_str(copy.to_dict()) == var_to_str(game.to_dict()), "a snapshot round-trips")
	var a := game.execute({"type": "timeout", "serial": game.turn_clock_serial()})
	var b := copy.execute({"type": "timeout", "serial": copy.turn_clock_serial()})
	check(var_to_str(a) == var_to_str(b), "...and plays on identically")


func bots() -> void:
	print("# bots")
	var levels := {}
	for level in [BotBrain.Level.EASY, BotBrain.Level.MEDIUM, BotBrain.Level.HARD]:
		for count in [2, 3, 4]:
			var game := new_game(count, {}, 100 + count)
			var brain := OtrioBot.new()
			brain.level = level
			brain.rng.seed = 5
			var steps := 0
			var ok := true
			while not game.is_match_over() and steps < 2000:
				if game.phase == OtrioGame.Phase.ROUND_OVER:
					game.execute({"type": "next_round"})
					continue
				var seat := brain.next_actor(game, range(count))
				var command := brain.choose(game, seat)
				if game.validate(command, seat) != "":
					ok = false
					break
				game.execute(command)
				steps += 1
			check(ok and game.is_match_over(), "%s bots finish a %d-player match (%d rings, rounds %d)" % [BotBrain.LEVEL_NAMES[level], count, steps, game.round_number])
	print("# a bot takes a point and blocks the next player")
	var game := new_game(4, {}, 1)
	game.turn_index = 0
	game.board.place(0, 0, 0)
	game.board.place(1, 0, 0)
	var brain := OtrioBot.new()
	brain.level = BotBrain.Level.MEDIUM
	var command := brain.choose(game, 0)
	check(int(command["cell"]) == 2, "medium completes its line")
	var block := new_game(4, {}, 1)
	block.turn_index = 0
	block.board.place(3, 0, 1)   # green (next) holds 3 and 4: 5 would score
	block.board.place(4, 0, 1)
	block.players[1].stock[1] = [0, 0, 1]   # ...but only with its last large ring
	brain.level = BotBrain.Level.HARD
	command = brain.choose(block, 0)
	check(int(command["cell"]) == 5 and int(command["size"]) == OtrioBoard.LARGE, "hard fills the one slot green needed (cell %d size %d)" % [command["cell"], command["size"]])
