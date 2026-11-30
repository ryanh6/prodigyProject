extends SceneTree
## Gradation with three players (winner stays on) and with the shuffle option:
##   godot --headless --path . --script games/gradation/tests/test_three_players.gd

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
	return TestSettings.of(&"gradation", all)

const STRONG := [0, 1, 2, 3, 4, 9, 9]   # = 28
const WEAK := [0, 0, 1, 1, 2, 2, 3]     # = 9
const EVEN := [0, 1, 2, 3, 4, 5, 6]

## Both sides number their tiles, then `winner` (a side) takes four rounds with its 9, 9, 4, 3.
func side_wins_match(g: GradationGame, winner: int) -> Array:
	var events: Array = []
	for side in 2:
		events.append_array(g.execute({"type": "assign", "player": side, "numbers": STRONG if side == winner else WEAK}))
	var winner_slots := [6, 5, 4, 3]
	var loser_slots := [0, 1, 2, 3]
	for i in GradationGame.wins_needed():
		var first := g.current_player_id
		for side in [first, 1 - first]:
			var slot: int = winner_slots[i] if side == winner else loser_slots[i]
			events.append_array(g.execute(_place(g, side, slot)))
		if g.phase == GradationGame.Phase.ROUND_OVER:
			g.execute({"type": "next_round"})
	return events

## A place command, with a spot of the right colour when the tiles are shuffled.
func _place(g: GradationGame, side: int, slot: int) -> Dictionary:
	var command := {"type": "place", "tile": slot}
	if g.shuffles():
		command["position"] = g.players[side].free_positions(GradationGame.color_of_slot(slot))[0]
	return command

func draw_match(g: GradationGame) -> Array:
	var events: Array = []
	for side in 2:
		events.append_array(g.execute({"type": "assign", "player": side, "numbers": EVEN}))
	for slot in GradationGame.TILE_COUNT:
		events.append_array(g.execute(_place(g, g.current_player_id, slot)))
		events.append_array(g.execute(_place(g, g.current_player_id, slot)))
		if g.phase == GradationGame.Phase.ROUND_OVER:
			g.execute({"type": "next_round"})
	return events

func _init() -> void:
	print("# three players: winner stays on")
	var g := GradationGame.new()
	g.start_match(settings({"player_count": 3}), 3)
	check(g.table == [0, 1] and g.waiting_seat == 2, "seats 1 and 2 play, seat 3 waits")
	check(g.validate({"type": "assign", "player": 0, "numbers": EVEN}, 2) != "", "the waiting seat can't number anyone's tiles")
	var events := side_wins_match(g, 0)
	check(types(events).has(GradationGame.EV_DUEL_ENDED) and g.phase == GradationGame.Phase.MATCH_DONE, "the first match is over, the game isn't")
	check(g.streak_seat == 0 and g.streak == 1, "seat 1: one in a row")
	events = g.execute({"type": "next_match"})
	check(types(events) == [GradationGame.EV_DUEL_STARTED, GradationGame.EV_NUMBERING_STARTED], "the next match starts with numbering again")
	check(g.table == [0, 2] and g.waiting_seat == 1 and g.phase == GradationGame.Phase.NUMBERING, "seat 1 plays seat 3; seat 2 waits")
	check(not g.players[0].assigned and not g.players[1].assigned, "both renumber their tiles")
	check(g.validate({"type": "assign", "player": 1, "numbers": EVEN}, 2) == "", "seat 3 numbers side 2 now")
	events = side_wins_match(g, 0)
	check(types(events).has(GradationGame.EV_MATCH_ENDED) and g.match_winner_id == 0, "seat 1 wins twice in a row: the game is over")

	print("# a draw: the same two again")
	g = GradationGame.new()
	g.start_match(settings({"player_count": 3}), 5)
	draw_match(g)
	check(g.phase == GradationGame.Phase.MATCH_DONE and g.last_match_winner == -1 and g.streak == 0, "a drawn match, no streak")
	g.execute({"type": "next_match"})
	check(g.table == [0, 1] and g.waiting_seat == 2, "the same two play again")

	print("# secrets with three players")
	var host := GradationGame.new()
	host.start_match(settings({"player_count": 3}), 9)
	var batch := host.execute({"type": "assign", "player": 0, "numbers": STRONG})
	check(host.events_for_player(batch, 2)[0]["tiles"].is_empty(), "the waiting seat isn't told anyone's numbers")
	check(host.events_for_player(batch, 0)[0]["tiles"] == GradationGame.sorted_numbers(STRONG), "the owner is")
	batch = host.execute({"type": "assign", "player": 1, "numbers": WEAK})
	batch = host.execute({"type": "place", "tile": 6})
	check(host.events_for_player(batch, 2)[0]["number"] == GradationGame.NO_TILE, "nor the number placed")
	check(host.snapshot_for_player(2)["players"][0]["tiles"].is_empty() and host.snapshot_for_player(2)["players"][1]["tiles"].is_empty(), "its snapshot hides both")
	var copy := GradationGame.new()
	copy.from_dict(host.to_dict())
	check(copy.to_dict() == host.to_dict(), "round-trips through to_dict / from_dict")

	print("# shuffle tiles")
	var plain := GradationGame.new()
	plain.start_match(settings({}), 1)
	check(plain.players[0].layout == GradationGame.SLOT_COLORS, "without the option the tiles lie as a gradient")
	var s := GradationGame.new()
	s.start_match(settings({"shuffle_tiles": true}), 11)
	var shuffled: Array = Array(s.players[0].layout)
	check(shuffled.count(&"black") == 2 and shuffled.count(&"white") == 1, "with it: the same colours")
	s.execute({"type": "assign", "player": 0, "numbers": STRONG})
	s.execute({"type": "assign", "player": 1, "numbers": WEAK})
	var black_spots := s.players[0].free_positions(&"black")
	var white_spot := s.players[0].free_positions(&"white")[0]
	check(s.validate({"type": "place", "tile": 6}, 0) != "", "a placement must say which spot")
	check(s.validate({"type": "place", "tile": 6, "position": white_spot}, 0) != "", "a black tile can't come from a white spot")
	batch = s.execute({"type": "place", "tile": 6, "position": black_spots[0]})
	check(s.players[0].gone[black_spots[0]], "the spot is empty now")
	var seen: Dictionary = s.events_for_player(batch, 1)[0]
	check(seen["position"] == black_spots[0] and seen["tile"] == GradationGame.NO_TILE and seen["number"] == GradationGame.NO_TILE,
		"the opponent sees the spot, not the tile or its number")

	print("# bots play three-player and shuffled games")
	for level in BotBrain.LEVEL_NAMES:
		var finished := 0
		for match_seed in 5:
			var game := GradationGame.new()
			game.start_match(settings({"player_count": 3, "shuffle_tiles": true, "coin_toss_first_round": true, "loser_goes_second": true}), match_seed)
			var brain := GradationBot.new()
			brain.level = BotBrain.level_from_name(level)
			brain.rng.seed = match_seed
			var steps := 0
			while not game.is_match_over() and steps < 1500:
				steps += 1
				if game.phase == GradationGame.Phase.ROUND_OVER:
					game.execute({"type": "next_round"})
					continue
				if game.phase == GradationGame.Phase.MATCH_DONE:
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
		check(finished == 5, "%s bots finish 5 three-player games" % level)

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
