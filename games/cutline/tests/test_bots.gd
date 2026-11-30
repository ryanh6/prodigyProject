extends SceneTree
## Cutline's bots:
##   godot --headless --path . --script games/cutline/tests/test_bots.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func new_game(match_seed: int, rounds: int = 4, mode: String = "bidding") -> CutlineGame:
	var settings := TestSettings.of(&"cutline", {"rounds": rounds, "order": mode})
	var game := CutlineGame.new()
	game.start_match(settings, match_seed)
	return game

## Plays a whole match. `brains` maps seat -> BotBrain. Returns false if a bot ever made an illegal move.
func play(game: CutlineGame, brains: Array) -> bool:
	var steps := 0
	var everyone: Array = [0, 1, 2, 3, 4, 5, 6, 7]
	while not game.is_match_over() and steps < 1000:
		steps += 1
		if game.phase == CutlineGame.Phase.ROUND_OVER:
			game.execute({"type": "next_round"})
			continue
		var seat := (brains[0] as BotBrain).next_actor(game, everyone)
		if seat < 0:
			print("    nobody to act in phase ", game.phase)
			return false
		var command: Dictionary = (brains[seat] as BotBrain).choose(game, seat)
		if command.is_empty() or game.validate(command, seat) != "":
			print("    illegal: seat ", seat, " ", command)
			return false
		game.execute(command)
	return game.is_match_over()

func _init() -> void:
	var descriptor := GameRegistry.find(&"cutline")
	check(descriptor.supports_bots(), "Cutline has bots")
	check(descriptor.settings_schema().has_key(SettingsSchema.BOT_LEVEL_KEY), "so it gets the bot difficulty option")

	print("# each level plays whole legal matches, in every placement order")
	for level_name in ["easy", "medium", "hard"]:
		var brain := BotBrain.for_descriptor(descriptor, level_name)
		var brains: Array = []
		for seat in 8:
			brains.append(brain)
		var started := Time.get_ticks_msec()
		var ok := true
		var modes := ["bidding", "shuffle", "rotate"]
		var matches := 3 if level_name == "hard" else 6
		var moves := 0
		for index in matches:
			var rounds := 2 + index % 3
			ok = ok and play(new_game(70 + index, rounds, modes[index % 3]), brains)
			moves += rounds * 24
		check(ok, "%s: %d matches played to the end, every move legal (about %d ms a placement)" % [level_name, matches, (Time.get_ticks_msec() - started) / maxi(moves, 1)])

	print("# next_actor only names a bot that has to act")
	var brain := BotBrain.for_descriptor(descriptor, "medium")
	var game := new_game(1, 4, "rotate")
	check(brain.next_actor(game, [0, 3]) == 0 and brain.next_actor(game, [3, 4]) == -1, "it is Player 1's turn: a bot at seat 0 acts, bots at 3 and 4 wait")
	game.execute({"type": "place", "card": 2, "group": 0})
	check(brain.next_actor(game, [0, 1]) == 1, "then Player 2")
	var bidding := new_game(1)
	check(brain.next_actor(bidding, [3, 4]) == 3, "while bidding any bot that hasn't bid may act")
	bidding.execute({"type": "bid", "player": 3, "amount": 1})
	check(brain.next_actor(bidding, [3, 4]) == 4 and brain.next_actor(bidding, [3]) == -1, "...but not twice")
	for seat in [0, 1, 2, 4, 5, 6, 7]:
		bidding.execute({"type": "bid", "player": seat, "amount": 0 if seat != 6 else 2})
	check(bidding.phase == CutlineGame.Phase.ORDERING and brain.next_actor(bidding, [0, 1]) == -1 and brain.next_actor(bidding, [6]) == 6, "when ordering only the winner acts")
	var all_done := new_game(2, 4, "rotate")
	while all_done.phase == CutlineGame.Phase.DRAFTING:
		var seat := all_done.current_player_id()
		all_done.execute({"type": "place", "card": all_done.players[seat].hand[0], "group": all_done.legal_groups()[0]})
	check(brain.next_actor(all_done, [0, 1, 2, 3, 4, 5, 6, 7]) == -1, "nobody acts while the round summary is up")

	print("# bids and orders are legal")
	for level_name in ["easy", "medium", "hard"]:
		var b := BotBrain.for_descriptor(descriptor, level_name)
		var g := new_game(5)
		var legal := true
		for seat in 8:
			legal = legal and g.validate(b.choose(g, seat), seat) == ""
		check(legal, "%s: every bot's first bid is within its coins" % level_name)
	var last_round := new_game(6, 2)
	for seat in 8:
		last_round.players[seat].coins = 9
	last_round.round_number = 2
	var spend := 0
	var trials := BotBrain.for_descriptor(descriptor, "hard")
	for trial in 20:
		spend += int(trials.choose(last_round, 0)["amount"])
	check(spend / 20.0 > 5.0, "in the last round a Hard bot spends most of its coins (they are worth nothing after): average %.1f of 9" % (spend / 20.0))

	print("# a bot never changes the real game")
	var before := game.to_dict()
	for level_name in ["easy", "medium", "hard"]:
		BotBrain.for_descriptor(descriptor, level_name).choose(game, game.current_player_id())
	check(game.to_dict() == before, "choosing leaves the game untouched")

	print("# fair play: a bot never reads other players' hands, face-down cards or bids")
	var scrambled := new_game(4, 4, "rotate")
	for index in 6:   # some cards already down, so the bot has something to guess at
		var up := scrambled.current_player_id()
		scrambled.execute({"type": "place", "card": scrambled.players[up].hand[index], "group": scrambled.legal_groups()[0]})
	var junk := CutlineGame.new()
	junk.from_dict(scrambled.to_dict())
	var viewer := junk.current_player_id()
	var noise := RandomNumberGenerator.new()
	noise.seed = 3
	for seat in 8:
		if seat != viewer:
			junk.players[seat].hand.clear()
			junk.players[seat].hand.append(1)
			for position in junk.players[seat].placed.size():
				junk.players[seat].placed[position] = noise.randi_range(1, 6)
	for group in junk.groups:
		for entry in group.entries:
			if int(entry["seat"]) != viewer:
				entry["value"] = noise.randi_range(1, 6)
	for level_name in ["medium", "hard"]:
		var b1 := BotBrain.for_descriptor(descriptor, level_name)
		var b2 := BotBrain.for_descriptor(descriptor, level_name)
		b1.rng.seed = 99
		b2.rng.seed = 99
		check(b1.choose(scrambled, scrambled.current_player_id()) == b2.choose(junk, viewer), "%s: the same choice whatever the others' hands and face-down numbers are" % level_name)
	var bid_game := new_game(8)
	bid_game.execute({"type": "bid", "player": 0, "amount": 11})
	var bid_junk := CutlineGame.new()
	bid_junk.from_dict(bid_game.to_dict())
	bid_junk.players[0].bid = 2
	var c1 := BotBrain.for_descriptor(descriptor, "hard")
	var c2 := BotBrain.for_descriptor(descriptor, "hard")
	c1.rng.seed = 5
	c2.rng.seed = 5
	check(c1.choose(bid_game, 3) == c2.choose(bid_junk, 3), "a bid doesn't depend on what others have secretly bid")

	print("# strength: one bot among seven Easy ones")
	var hard_brain := BotBrain.for_descriptor(descriptor, "hard")
	var easy_brain := BotBrain.for_descriptor(descriptor, "easy")
	var medium_brain := BotBrain.for_descriptor(descriptor, "medium")
	for challenger in [["Hard", hard_brain, 6], ["Medium", medium_brain, 8]]:
		var hard_total := 0.0
		var easy_total := 0.0
		var games := int(challenger[2])
		for index in games:
			var g := new_game(300 + index, 3, "rotate" if index % 2 == 0 else "bidding")
			var brains: Array = []
			for seat in 8:
				brains.append(challenger[1] if seat == index % 8 else easy_brain)
			play(g, brains)
			hard_total += g.players[index % 8].score
			for seat in 8:
				if seat != index % 8:
					easy_total += g.players[seat].score / 7.0
		print("    %s averaged %.1f points, an Easy bot %.1f" % [challenger[0], hard_total / games, easy_total / games])
		check(hard_total > easy_total * 1.05, "%s scores more than the Easy bots around it" % challenger[0])

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
