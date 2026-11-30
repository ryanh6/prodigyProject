class_name GemMarketExchangeBot
extends BotBrain
## Plays Gem Market Exchange fairly. A bot runs next to the host's full copy of the game, so it could read
## every card; it doesn't. It reads only what its seat may know: its own card, the public swap log (who
## swapped with whom), and what it remembers from its own earlier swaps.
##
## For each option (swap with a player, with a common-zone card or with the discard; there is no passing) it takes many
## random guesses at where the cards it cannot see are, scores the card it would end up holding in each
## guess (including the +3 for taking an amethyst from a player and the common zone's effect on emerald, sapphire and
## ruby), and plays the option with the best average.
##
##   EASY    swaps with someone or something at random.
##           (A bot holding an amethyst can only swap with a player: the rules force it.)
##   MEDIUM  a few guesses per option; now and then plays its second-best idea. Remembers like HARD (below):
##           with no passing, a bot that forgot where its own good cards went would be little better than EASY.
##   HARD    many more guesses, never plays a worse idea, and it remembers: after it swaps with someone it knows what that player
##           now holds (its old card), until the log shows someone else swapped with them.

const SAMPLES_MEDIUM: int = 28
const SAMPLES_HARD: int = 48

## seat -> {"round", "processed" (log entries already read), "known" ({place: card}), "pending" ({} or the swap just made)}
var _memory: Dictionary = {}


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var seat := (logic as GemMarketExchangeGame).current_player_id()
	return seat if seat >= 0 and bot_seats.has(seat) else -1


func think_seconds(_logic: GameLogic, _seat: int) -> float:
	return rng.randf_range(0.5, 1.1)


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as GemMarketExchangeGame
	var options := _options(game, seat)
	if level == Level.EASY:
		return _command(options[rng.randi() % options.size()])

	var known: Dictionary = _recall(game, seat)
	var samples := SAMPLES_HARD if level == Level.HARD else SAMPLES_MEDIUM
	var totals := _estimate(game, seat, options, known, samples)
	var ranked: Array = []
	for position in options.size():
		ranked.append([totals[position] / float(samples) + rng.randf() * 0.0001, position])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var chosen: int = ranked[0][1]
	if level == Level.MEDIUM and ranked.size() > 1 and rng.randf() < 0.1:
		chosen = ranked[1][1]
	var option: Dictionary = options[chosen]
	_memory[seat]["pending"] = {   # remember this swap (MEDIUM and HARD)
		"log_index": game.swap_log.size(), "gave": game.card_of(seat), "place": _place(option),
	}
	return _command(option)


# --- Options -----------------------------------------------------------------------------------

## Everything this seat may do: a swap with each other player, then with each common-zone card and the discard
## (there is no passing). A seat holding an amethyst can only swap with a player, so for it the list is just the
## players. An option is {"zone": "player" | "common" | "discard", "index"}.
func _options(game: GemMarketExchangeGame, seat: int) -> Array:
	var forced := game.must_swap_with_player(seat)
	var options: Array = []
	for other in game.player_count:
		if other != seat:
			options.append({"zone": "player", "index": other})
	if not forced:
		for slot in GemMarketTable.COMMON_SLOTS:
			options.append({"zone": "common", "index": slot})
		options.append({"zone": "discard", "index": 0})
	return options


func _command(option: Dictionary) -> Dictionary:
	return {"type": "swap", "zone": option["zone"], "index": option["index"]}


## A place on the table as a key: "p3" (player 3's card), "c1" (common slot 1), "d" (the discard).
func _place(option: Dictionary) -> String:
	return _place_key(String(option["zone"]), int(option["index"]))


func _place_key(zone: String, index: int) -> String:
	match zone:
		"player":
			return "p%d" % index
		"common":
			return "c%d" % index
	return "d"


# --- Memory (HARD) -----------------------------------------------------------------------------

## What this seat still knows about other places, brought up to date with the public log.
func _recall(game: GemMarketExchangeGame, seat: int) -> Dictionary:
	var memory: Dictionary = _memory.get(seat, {})
	if memory.is_empty() or int(memory["round"]) != game.round_number or int(memory["processed"]) > game.swap_log.size():
		memory = {"round": game.round_number, "processed": 0, "known": {}, "pending": {}}
		_memory[seat] = memory
	var known: Dictionary = memory["known"]
	var pending: Dictionary = memory["pending"]
	for position in range(int(memory["processed"]), game.swap_log.size()):
		var entry: Dictionary = game.swap_log[position]
		if entry["zone"] == "pass" or entry["zone"] == "timeout":   # nothing moved
			continue
		if not pending.is_empty() and position == int(pending["log_index"]):
			known[pending["place"]] = int(pending["gave"])   # I put my old card there
			pending = {}
			continue
		# Someone else swapped: both places they touched are now anything.
		known.erase("p%d" % int(entry["actor"]))
		known.erase(_place_key(String(entry["zone"]), int(entry["index"])))
	memory["processed"] = game.swap_log.size()
	memory["pending"] = {}
	return known.duplicate()


# --- Estimating --------------------------------------------------------------------------------

## For each option, its total score over `samples` random guesses about where the unseen cards are.
func _estimate(game: GemMarketExchangeGame, seat: int, options: Array, known: Dictionary, samples: int) -> Array:
	var mine := game.card_of(seat)
	# Places whose card this seat can't see, and the cards that could be in them.
	var places: Array[String] = []
	for other in game.player_count:
		if other != seat and not known.has("p%d" % other):
			places.append("p%d" % other)
	for slot in GemMarketTable.COMMON_SLOTS:
		if not known.has("c%d" % slot):
			places.append("c%d" % slot)
	if not known.has("d"):
		places.append("d")
	var pool: Array[int] = []
	for card in GemMarketCards.card_count():
		if card == mine:
			continue
		var seen := false
		for key in known:
			if int(known[key]) == card:
				seen = true
		if not seen:
			pool.append(card)
	if pool.size() != places.size():   # memory disagrees with the table: forget it
		known = {}
		places.clear()
		for other in game.player_count:
			if other != seat:
				places.append("p%d" % other)
		for slot in GemMarketTable.COMMON_SLOTS:
			places.append("c%d" % slot)
		places.append("d")
		pool.clear()
		for card in GemMarketCards.card_count():
			if card != mine:
				pool.append(card)

	var totals: Array = []
	totals.resize(options.size())
	totals.fill(0.0)
	for sample in samples:
		var layout: Dictionary = known.duplicate()
		var shuffled := pool.duplicate()
		for position in range(shuffled.size() - 1, 0, -1):
			var other_position := rng.randi() % (position + 1)
			var kept: int = shuffled[position]
			shuffled[position] = shuffled[other_position]
			shuffled[other_position] = kept
		for position in places.size():
			layout[places[position]] = shuffled[position]
		var common_cards: Array = [layout["c0"], layout["c1"], layout["c2"]]
		for position in options.size():
			totals[position] += _value(options[position], mine, layout, common_cards, game.is_cursed_mode())
	return totals


## What holding the card this option would leave the seat with is worth in one guess. In cursed mode the discard
## is the cursed zone: its card curses the gem of the same kind (and swapping with it puts my old card there).
func _value(option: Dictionary, mine: int, layout: Dictionary, common_cards: Array, cursed: bool = false) -> float:
	var curse: int = layout["d"] if cursed else GemMarketCards.UNKNOWN
	match String(option["zone"]):
		"player":
			var taken: int = layout["p%d" % int(option["index"])]
			var bonus := GemMarketCards.BOMB_BONUS if GemMarketCards.kind_of(taken) == GemMarketCards.AMETHYST else 0
			return float(GemMarketCards.card_points(taken, common_cards, curse) + bonus)
	if String(option["zone"]) == "discard":   # only the card taken matters (and, cursed, my old card now curses)
		return float(GemMarketCards.card_points(layout["d"], common_cards, mine if cursed else GemMarketCards.UNKNOWN))
	var slot: int = int(option["index"])
	var taken_from_common: int = common_cards[slot]
	var after: Array = common_cards.duplicate()
	after[slot] = mine   # my old card goes into the common zone
	return float(GemMarketCards.card_points(taken_from_common, after, curse))
