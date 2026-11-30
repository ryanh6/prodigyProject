extends SceneTree
## Gem Market Exchange's bots:
##   godot --headless --path . --script games/gem_market_exchange/tests/test_bots.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func new_game(overrides: Dictionary = {}) -> GemMarketExchangeGame:
	var g := GemMarketExchangeGame.new()
	g.start_match(TestSettings.of(&"gem_market_exchange", overrides), 1)
	return g

## Plays a whole match; `brains` maps seat -> BotBrain. Returns false if a bot ever made an illegal move.
func play(g: GemMarketExchangeGame, brains: Array, deal_seed: int) -> bool:
	var steps := 0
	var round_seed := deal_seed
	while not g.is_match_over() and steps < 100:
		steps += 1
		if g.phase == GemMarketExchangeGame.Phase.READY or g.phase == GemMarketExchangeGame.Phase.ROUND_OVER:
			round_seed += 1000
			g.execute({"type": "next_round", "deal_seed": round_seed})
			while g.phase == GemMarketExchangeGame.Phase.SWAPPING:
				var seat := g.current_player_id()
				var command: Dictionary = (brains[seat] as BotBrain).choose(g, seat)
				if command.is_empty() or g.validate(command, seat) != "":
					print("    illegal: seat ", seat, " ", command)
					return false
				g.execute(command)
	return g.is_match_over()

func _init() -> void:
	var descriptor := GameRegistry.find(&"gem_market_exchange")
	check(descriptor.supports_bots() and descriptor.settings_schema().has_key(SettingsSchema.BOT_LEVEL_KEY), "it has bots, with the difficulty option")

	print("# each level plays whole legal matches (nine bots)")
	for level_name in ["easy", "medium", "hard"]:
		var brain := BotBrain.for_descriptor(descriptor, level_name)
		var brains: Array = []
		for seat in 9:
			brains.append(brain)
		var ok := true
		var started := Time.get_ticks_msec()
		var matches := 2 if level_name == "hard" else 4
		for index in matches:
			ok = ok and play(new_game(), brains, 10 + index)
		var per_move := float(Time.get_ticks_msec() - started) / float(matches * 3 * 18)
		check(ok, "%s: %d matches played to the end, every move legal (about %d ms a move)" % [level_name, matches, per_move])

	print("# next_actor only names a bot whose turn it is")
	var medium := BotBrain.for_descriptor(descriptor, "medium")
	var g := new_game()
	check(medium.next_actor(g, [0, 1]) == -1, "nobody acts before the first deal")
	g.execute({"type": "next_round", "deal_seed": 3})
	check(medium.next_actor(g, [0, 3]) == 0 and medium.next_actor(g, [3, 4]) == -1, "Player 1 is up: a bot at seat 0 acts, bots at 3 and 4 wait")
	g.execute({"type": "swap", "zone": "discard", "index": 0})
	check(medium.next_actor(g, [0, 1]) == 1, "then Player 2")
	while g.phase == GemMarketExchangeGame.Phase.SWAPPING:
		g.execute({"type": "swap", "zone": "discard", "index": 0})
	check(medium.next_actor(g, [0, 1, 2, 3, 4, 5, 6, 7, 8]) == -1, "nobody acts while the round summary is up")

	print("# a bot never reads the game's other cards")
	var base := new_game()
	base.execute({"type": "next_round", "deal_seed": 42})
	for i in 7:
		base.execute({"type": "swap", "zone": "discard", "index": 0})
	var viewer := base.current_player_id()
	# A second copy where every card the bot isn't allowed to see is something else entirely.
	var scrambled := GemMarketExchangeGame.new()
	scrambled.from_dict(base.to_dict())
	var hidden: Array[int] = []
	for card in 13:
		if card != base.holdings[viewer]:
			hidden.append(card)
	hidden.reverse()
	var places: Array = []
	for seat in 9:
		if seat != viewer:
			places.append(["p", seat])
	for slot in 3:
		places.append(["c", slot])
	places.append(["d", 0])
	for position in places.size():
		var place: Array = places[position]
		if place[0] == "p":
			scrambled.players[place[1]].card = hidden[position]
		elif place[0] == "c":
			scrambled.table.put(place[1], hidden[position])
		else:
			scrambled.table.discard = hidden[position]
	check(scrambled.holdings[viewer] == base.holdings[viewer] and (scrambled.holdings != base.holdings or scrambled.common != base.common), "the scrambled copy has the same own card but different hidden cards")
	for level_name in ["easy", "medium", "hard"]:
		var matching := 0
		for trial in 12:
			var b1 := BotBrain.for_descriptor(descriptor, level_name)
			var b2 := BotBrain.for_descriptor(descriptor, level_name)
			b1.rng.seed = 500 + trial
			b2.rng.seed = 500 + trial
			if b1.choose(base, viewer) == b2.choose(scrambled, viewer):
				matching += 1
		check(matching == 12, "%s: the same choice whatever the hidden cards are (12 of 12)" % level_name)

	print("# a bot always swaps, even holding the best card")
	var keeper := new_game()
	keeper.execute({"type": "next_round", "deal_seed": 8})
	keeper.players[0].card = 2   # Player 1 holds the +5 diamond: the best card there is
	var hard := BotBrain.for_descriptor(descriptor, "hard")
	var legal_swaps := 0
	for trial in 10:
		var keeper_move := hard.choose(keeper, 0)
		if keeper_move["type"] == "swap" and keeper.validate(keeper_move, 0) == "":
			legal_swaps += 1
	check(legal_swaps == 10, "there is no passing: Hard holding the +5 diamond still makes a legal swap")
	var bomb_holder := new_game()
	bomb_holder.execute({"type": "next_round", "deal_seed": 8})
	bomb_holder.players[0].card = 1   # the -6 bomb
	var swaps := 0
	for trial in 10:
		if hard.choose(bomb_holder, 0)["type"] == "swap":
			swaps += 1
	check(swaps == 10, "Hard holding the -6 bomb always tries to swap it away")

	print("# a bot holding a bomb obeys the rule: only a player to swap with")
	var forced_ok := true
	var forced_games := [bomb_holder]
	var bomb4 := new_game()
	bomb4.execute({"type": "next_round", "deal_seed": 12})
	bomb4.players[0].card = 0   # the -4 bomb
	forced_games.append(bomb4)
	for level_name in ["easy", "medium", "hard"]:
		var forced_brain := BotBrain.for_descriptor(descriptor, level_name)
		for forced_game in forced_games:
			for trial in 25:
				var forced_move := forced_brain.choose(forced_game, 0)
				forced_ok = forced_ok and forced_game.validate(forced_move, 0) == "" and forced_move["zone"] == "player"
	check(forced_ok, "at every level, 150 choices with a bomb in hand: always a legal swap with a player")
	var free := new_game()
	free.execute({"type": "next_round", "deal_seed": 8})
	free.players[0].card = 3   # a diamond: nothing forces anything
	var easy_zones := {}
	var easy_free := BotBrain.for_descriptor(descriptor, "easy")
	for trial in 200:
		var easy_move := easy_free.choose(free, 0)
		easy_zones[String(easy_move.get("zone", "pass"))] = true
	check(easy_zones.has("common") and easy_zones.has("discard") and easy_zones.has("player") and not easy_zones.has("pass"), "without a bomb a bot swaps with players, the common zone and the discard, and never passes")
	var never_pass := true
	for level_name in ["medium", "hard"]:
		var no_pass_brain := BotBrain.for_descriptor(descriptor, level_name)
		for trial in 20:
			never_pass = never_pass and no_pass_brain.choose(free, 0)["type"] == "swap"
	check(never_pass, "Medium and Hard never pass either")

	print("# memory (Hard): after swapping, it knows what that player holds until someone else touches them")
	var mem := new_game()
	mem.execute({"type": "next_round", "deal_seed": 9})
	var remembering := BotBrain.for_descriptor(descriptor, "hard") as GemMarketExchangeBot
	var bot_card: int = mem.card_of(0)
	remembering._memory[0] = {"round": 1, "processed": 0, "known": {}, "pending": {"log_index": 0, "gave": bot_card, "place": "p3"}}
	mem.execute({"type": "swap", "zone": "player", "index": 3})
	var known: Dictionary = remembering._recall(mem, 0)
	check(known.get("p3", -9) == bot_card, "after Player 1 swapped with Player 4 it knows Player 4 now holds the card it gave")
	mem.execute({"type": "swap", "zone": "discard", "index": 0})   # Player 2
	mem.execute({"type": "swap", "zone": "discard", "index": 0})   # Player 3
	check(remembering._recall(mem, 0).get("p3", -9) == bot_card, "...and still knows after unrelated turns")
	mem.execute({"type": "swap", "zone": "player", "index": 5})   # Player 4 swaps with Player 6
	check(not remembering._recall(mem, 0).has("p3"), "...but forgets once Player 4 swaps with someone")
	var mem2 := new_game()
	mem2.execute({"type": "next_round", "deal_seed": 9})
	var rem2 := BotBrain.for_descriptor(descriptor, "hard") as GemMarketExchangeBot
	rem2._memory[0] = {"round": 1, "processed": 0, "known": {}, "pending": {"log_index": 0, "gave": mem2.card_of(0), "place": "p3"}}
	mem2.execute({"type": "swap", "zone": "player", "index": 3})
	rem2._recall(mem2, 0)
	mem2.execute({"type": "swap", "zone": "player", "index": 3})   # Player 2 swaps with Player 4 too
	check(not rem2._recall(mem2, 0).has("p3"), "...or once someone swaps with Player 4")
	rem2._memory[0]["round"] = 1
	while mem2.phase == GemMarketExchangeGame.Phase.SWAPPING:
		mem2.execute({"type": "swap", "zone": "discard", "index": 0})
	mem2.execute({"type": "next_round", "deal_seed": 10})
	check(rem2._recall(mem2, 0).is_empty(), "memory is cleared at the start of a new round")

	print("# memory knows about the discard too")
	var mem3 := new_game()
	mem3.execute({"type": "next_round", "deal_seed": 9})
	mem3.players[0].card = 2
	var rem3 := BotBrain.for_descriptor(descriptor, "hard") as GemMarketExchangeBot
	rem3._memory[0] = {"round": 1, "processed": 0, "known": {}, "pending": {"log_index": 0, "gave": 2, "place": "d"}}
	mem3.execute({"type": "swap", "zone": "discard", "index": 0})
	check(rem3._recall(mem3, 0).get("d", -9) == 2, "after swapping with the discard it knows the discard holds the card it gave")
	mem3.execute({"type": "swap", "zone": "discard", "index": 0})   # Player 2 takes it
	check(not rem3._recall(mem3, 0).has("d"), "...until someone else swaps with the discard")

	print("# strength: one bot among eight Easy ones (3 rounds)")
	# Every turn is a forced swap (there is no passing), so the gaps are small and the scores noisy: even over 1800
	# matches the measured edge moves between about +0.2 and +0.7 points a match depending on the seeds. Seeded, so the
	# result is the same every run. What this checks is only that each one does better than Easy on average; making
	# Medium and Hard clearly stronger is on the roadmap (ROADMAP.md, "Stronger bots").
	var easy := BotBrain.for_descriptor(descriptor, "easy")
	easy.rng.seed = 1
	for challenger in [["Hard", "hard"], ["Medium", "medium"]]:
		var brain := BotBrain.for_descriptor(descriptor, String(challenger[1]))
		brain.rng.seed = 2
		var diffs: Array = []
		for index in 1800:
			var game := new_game()
			var brains: Array = []
			var seat_of_challenger := index % 9
			for seat in 9:
				brains.append(brain if seat == seat_of_challenger else easy)
			play(game, brains, 9000 + index)
			var others := 0.0
			for seat in 9:
				if seat != seat_of_challenger:
					others += game.scores[seat] / 8.0
			diffs.append(game.scores[seat_of_challenger] - others)
		var mean := 0.0
		for d in diffs:
			mean += d
		mean /= diffs.size()
		var variance := 0.0
		for d in diffs:
			variance += (d - mean) * (d - mean)
		var margin := 1.96 * sqrt(variance / (diffs.size() - 1) / diffs.size())
		print("    %s scores %+.2f points a match more than an Easy bot (95%% range %+.2f .. %+.2f, %d matches)" % [challenger[0], mean, mean - margin, mean + margin, diffs.size()])
		check(mean > 0.0, "%s scores more than the Easy bots around it, on average" % challenger[0])

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
