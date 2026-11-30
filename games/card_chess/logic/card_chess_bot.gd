class_name CardChessBot
extends BotBrain
## Plays Card Chess by looking ahead on a CardChessSim (everything in this game is public, so there
## is nothing to hide from it).
##
##   EASY    random moves, though it takes a piece when it can half the time.
##   MEDIUM  looks two moves ahead and now and then plays its second best.
##   HARD    looks as far ahead as its time allows (about five moves) and, when it picks the cards,
##           tries every split of them.

const WIN_SCORE: float = 100000.0
const HARD_MAX_DEPTH: int = 6
const HARD_SECONDS: float = 0.45
const DRAFT_DEPTH: int = 2

var _deadline_ms: int = 0
var _out_of_time: bool = false


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as CardChessGame
	match game.phase:
		CardChessGame.Phase.DRAFT:
			return game.second_player_id if bot_seats.has(game.second_player_id) else -1
		CardChessGame.Phase.PLAYING:
			return game.current_player_id if bot_seats.has(game.current_player_id) else -1
	return -1


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as CardChessGame
	if game.phase == CardChessGame.Phase.DRAFT:
		return _draft(game, seat)
	return _move(game, seat)


# --- Drafting ------------------------------------------------------------------------

## The second player deals out the cards: two for itself, two for the opponent, one left waiting.
func _draft(game: CardChessGame, seat: int) -> Dictionary:
	var count: int = CardChessSim.card_count()
	var ids: Array[StringName] = CardLibrary.all_ids()
	var best_own: Array = []
	var best_other: Array = []
	if level == Level.EASY:
		var order: Array = range(count)
		order.shuffle()
		best_own = [order[0], order[1]]
		best_other = [order[2], order[3]]
	elif level == Level.MEDIUM:
		# The two cards that look strongest, with a little luck in it.
		var ranked: Array = []
		for card in count:
			ranked.append([CardChessSim.card_power(card) + rng.randf() * 2.0, card])
		ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		best_own = [ranked[0][1], ranked[1][1]]
		best_other = [ranked[2][1], ranked[3][1]]
	else:
		var start := CardChessSim.from_game(game)
		var worst_for_us: float = INF
		for own in _pairs(count):
			for other in _pairs_without(count, own):
				var left: int = _remaining(count, own, other)
				var sim := start.duplicate_position()
				sim.hands[seat] = own.duplicate()
				sim.hands[1 - seat] = other.duplicate()
				sim.waiting = left
				sim.current = 1 - seat   # the other player moves first
				# Their value at the start, looked at from their side: the lower, the better for us.
				_deadline_ms = Time.get_ticks_msec() + 4000
				_out_of_time = false
				var theirs: float = _negamax(sim, DRAFT_DEPTH, -INF, INF)
				if theirs < worst_for_us:
					worst_for_us = theirs
					best_own = own
					best_other = other
	var own_ids: Array = []
	var other_ids: Array = []
	for card in best_own:
		own_ids.append(ids[card])
	for card in best_other:
		other_ids.append(ids[card])
	return {"type": "draft", "own_cards": own_ids, "opponent_cards": other_ids}


func _pairs(count: int) -> Array:
	var result: Array = []
	for a in count:
		for b in range(a + 1, count):
			result.append([a, b])
	return result


func _pairs_without(count: int, taken: Array) -> Array:
	var result: Array = []
	for pair in _pairs(count):
		if not taken.has(pair[0]) and not taken.has(pair[1]):
			result.append(pair)
	return result


func _remaining(count: int, own: Array, other: Array) -> int:
	for card in count:
		if not own.has(card) and not other.has(card):
			return card
	return 0


# --- Moving ---------------------------------------------------------------------------

func _move(game: CardChessGame, seat: int) -> Dictionary:
	var sim := CardChessSim.from_game(game)
	var options: Array = sim.moves()
	if options.is_empty():
		return {}
	var chosen: Array
	match level:
		Level.EASY:
			chosen = _easy_move(sim, options)
		Level.MEDIUM:
			chosen = _medium_move(sim, options)
		_:
			chosen = _hard_move(sim, options)
	return {
		"type": "move",
		"from": _cell_position(sim, int(chosen[0])),
		"to": _cell_position(sim, int(chosen[1])),
		"card_index": int(chosen[2]),
	}


func _cell_position(sim: CardChessSim, cell: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(cell % sim.size, cell / sim.size)


func _easy_move(sim: CardChessSim, options: Array) -> Array:
	if rng.randf() < 0.5:
		var captures: Array = options.filter(func(move: Array) -> bool: return sim.cells[move[1]] == 1 - sim.current)
		if not captures.is_empty():
			return captures[rng.randi() % captures.size()]
	return options[rng.randi() % options.size()]


## Two moves ahead; every move is scored, so it can sometimes play the second best.
func _medium_move(sim: CardChessSim, options: Array) -> Array:
	var scored: Array = []
	_deadline_ms = Time.get_ticks_msec() + 3000
	_out_of_time = false
	for move in options:
		scored.append([_score_move(sim, move, 2), move])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	if scored.size() > 1 and rng.randf() < 0.15 and float(scored[0][0]) < WIN_SCORE / 2.0:
		return scored[1][1]
	return scored[0][1]


## Deepens one move at a time until the time is up, keeping the best move of the last full pass.
func _hard_move(sim: CardChessSim, options: Array) -> Array:
	var best: Array = options[0]
	_deadline_ms = Time.get_ticks_msec() + int(HARD_SECONDS * 1000.0)
	var ordered: Array = options.duplicate()
	for depth in range(1, HARD_MAX_DEPTH + 1):
		_out_of_time = false
		var round_best: Array = ordered[0]
		var round_score: float = -INF
		var scored: Array = []
		for move in ordered:
			var score: float = _score_move(sim, move, depth, round_score)
			if _out_of_time:
				break
			scored.append([score, move])
			if score > round_score:
				round_score = score
				round_best = move
		if _out_of_time:
			break
		best = round_best
		# Start the next, deeper pass with the best moves first: that is what makes the pruning work.
		scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		ordered = scored.map(func(entry: Array) -> Array: return entry[1])
		if round_score >= WIN_SCORE / 2.0:
			break   # a forced win: no need to look further
	return best


## How good `move` is for the player making it, looking `depth` moves ahead (the move itself counts as 1).
## `floor` is the best score so far at the top, so hopeless moves can be dropped early.
func _score_move(sim: CardChessSim, move: Array, depth: int, floor_score: float = -INF) -> float:
	var player: int = sim.current
	var next: CardChessSim = sim.after(move)
	if next.winner != CardChessSim.NONE:
		return WIN_SCORE + float(depth) if next.winner == player else -WIN_SCORE - float(depth)
	if depth <= 1:
		return next.score_for(player)
	return -_negamax(next, depth - 1, -INF, -floor_score)


## The value of `sim` for the player about to move in it (alpha-beta).
func _negamax(sim: CardChessSim, depth: int, alpha: float, beta: float) -> float:
	if Time.get_ticks_msec() > _deadline_ms:
		_out_of_time = true
		return 0.0
	var player: int = sim.current
	var options: Array = sim.moves()
	if options.is_empty():
		return sim.score_for(player)
	# Look at captures and throne moves first.
	var keyed: Array = []
	var throne: int = sim.goal_throne(player)
	for move in options:
		var key: float = 0.0
		if sim.cells[move[1]] == 1 - player:
			key += 10.0
		if move[1] == throne:
			key += 8.0
		keyed.append([key, move])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])

	var best: float = -INF
	for entry in keyed:
		var next: CardChessSim = sim.after(entry[1])
		var value: float
		if next.winner != CardChessSim.NONE:
			value = WIN_SCORE + float(depth) if next.winner == player else -WIN_SCORE - float(depth)
		elif depth <= 1:
			value = next.score_for(player)
		else:
			value = -_negamax(next, depth - 1, -beta, -alpha)
			if _out_of_time:
				return 0.0
		if value > best:
			best = value
		alpha = maxf(alpha, best)
		if alpha >= beta:
			break
	return best
