class_name BlackAndWhiteBot
extends BotBrain
## Plays Black and White fairly: it reads its own tiles and what is public (the colour the opponent
## placed, how many of each colour they have left, who won each round), never their hidden tiles.
##
##   EASY    a random tile.
##   MEDIUM  guesses the opponent's tile from its colour (or their colour counts) and plays the
##           lowest tile that probably wins, with the odd slip.
##   HARD    also works out which tiles the opponent can still hold from every round so far
##           (their colours and who beat whom), then does the same.

## How much a bot minds spending a high tile. Higher = more careful about saving big numbers.
const SAVE_WEIGHT_MEDIUM: float = 0.15
const SAVE_WEIGHT_HARD: float = 0.28
## A round that decides the match is played to win, whatever it costs.
const DECIDER_SAVE_FACTOR: float = 0.25
const MAX_SEARCH_NODES: int = 150000

var _nodes: int = 0


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as BlackWhiteGame
	if game.phase != BlackWhiteGame.Phase.PLACING:
		return -1
	var seat: int = game.table[game.current_player_id]   # sides of the table -> seats (three players)
	return seat if bot_seats.has(seat) else -1


## `seat` is the bot's seat; everything below works by side of the table (the same with two players).
func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as BlackWhiteGame
	var side := game.side_of(seat)
	if side < 0:
		return {}
	var hand: Array = game.players[side].hand   # its own tiles
	if hand.is_empty():
		return {}
	var tile := _pick_tile(game, side, hand)
	var command := {"type": "place", "tile": tile}
	if game.shuffles():
		# Any spot of the right colour: the bot has no screen, so where its numbers lie is up to it.
		var free := game.players[side].free_positions(BlackWhiteGame.color_of(tile))
		command["position"] = free[rng.randi_range(0, free.size() - 1)] if not free.is_empty() else -1
	return command


func _pick_tile(game: BlackWhiteGame, seat: int, hand: Array) -> int:
	if level == Level.EASY:
		return int(hand[rng.randi() % hand.size()])

	var opponent: int = 1 - seat
	var dist: Array[float] = _guess_opponent_tile(game, seat, opponent)
	var save_weight: float = SAVE_WEIGHT_HARD if level == Level.HARD else SAVE_WEIGHT_MEDIUM
	if game.players[seat].wins >= BlackWhiteGame.wins_needed() - 1 or game.players[opponent].wins >= BlackWhiteGame.wins_needed() - 1:
		save_weight *= DECIDER_SAVE_FACTOR

	var scored: Array = []   # [utility, tile]
	for tile in hand:
		var t: int = int(tile)
		var win: float = 0.0
		for x in t:
			win += dist[x]
		var utility: float = win + 0.5 * dist[t] - save_weight * (float(t) / 8.0)
		scored.append([utility + rng.randf() * 0.0001, t])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	# Medium slips now and then.
	if level == Level.MEDIUM and scored.size() > 1 and rng.randf() < 0.15:
		return int(scored[1][1])
	return int(scored[0][1])


## For each number 0 to 8, how likely the opponent's tile THIS round is that number.
func _guess_opponent_tile(game: BlackWhiteGame, seat: int, opponent: int) -> Array[float]:
	if level == Level.HARD:
		var inferred: Array[float] = _infer(game, seat, opponent)
		if not inferred.is_empty():
			return inferred
	return _from_colours(game, opponent)


## What anyone could work out: if the opponent already placed, their colour; if not, how many of
## each colour they hold.
func _from_colours(game: BlackWhiteGame, opponent: int) -> Array[float]:
	var weights: Array[float] = []
	weights.resize(BlackWhiteGame.TILE_COUNT)
	weights.fill(0.0)
	var placed: StringName = game.players[opponent].placed_color
	var black_weight: float
	var white_weight: float
	if placed == BlackWhiteGame.BLACK:
		black_weight = 1.0
		white_weight = 0.0
	elif placed == BlackWhiteGame.WHITE:
		black_weight = 0.0
		white_weight = 1.0
	else:
		black_weight = float(game.players[opponent].black_left)
		white_weight = float(game.players[opponent].white_left)
	for tile in BlackWhiteGame.TILE_COUNT:
		var black := BlackWhiteGame.color_of(tile) == BlackWhiteGame.BLACK
		weights[tile] = (black_weight / 5.0) if black else (white_weight / 4.0)
	return _normalised(weights)


## Every way the opponent's tiles could have gone, given what each finished round showed: the colour
## they played, and whether my tile (which I know) was higher, lower or equal. Counts, for each
## number, in how many of those ways it is the opponent's tile this round. Empty if it takes too long.
func _infer(game: BlackWhiteGame, seat: int, opponent: int) -> Array[float]:
	var allowed: Array = []   # per round: Array of tiles the opponent may have played
	for entry in game.history:
		var their_colour: StringName = entry["colors"][opponent]
		var mine: int = int(entry["tiles"][seat])
		var winner: int = int(entry["winner_id"])
		var options: Array[int] = []
		for tile in BlackWhiteGame.TILE_COUNT:
			if BlackWhiteGame.color_of(tile) != their_colour:
				continue
			if winner == seat and tile >= mine:
				continue
			if winner == opponent and tile <= mine:
				continue
			if winner == -1 and tile != mine:
				continue
			options.append(tile)
		allowed.append(options)
	var placed: StringName = game.players[opponent].placed_color
	var current_known: bool = placed != &""
	if current_known:
		var options: Array[int] = []
		for tile in BlackWhiteGame.TILE_COUNT:
			if BlackWhiteGame.color_of(tile) == placed:
				options.append(tile)
		allowed.append(options)

	var tally: Array[float] = []
	tally.resize(BlackWhiteGame.TILE_COUNT)
	tally.fill(0.0)
	_nodes = 0
	var used: Array[bool] = []
	used.resize(BlackWhiteGame.TILE_COUNT)
	used.fill(false)
	var assignment: Array[int] = []
	assignment.resize(allowed.size())
	if not _walk(allowed, 0, used, assignment, current_known, tally):
		return []
	var total: float = 0.0
	for value in tally:
		total += value
	if total <= 0.0:
		return []
	return _normalised(tally)


func _walk(allowed: Array, round_index: int, used: Array[bool], assignment: Array[int], current_known: bool, tally: Array[float]) -> bool:
	_nodes += 1
	if _nodes > MAX_SEARCH_NODES:
		return false
	if round_index == allowed.size():
		if current_known:
			tally[assignment[round_index - 1]] += 1.0
		else:
			var free: int = 0
			for tile in BlackWhiteGame.TILE_COUNT:
				if not used[tile]:
					free += 1
			for tile in BlackWhiteGame.TILE_COUNT:
				if not used[tile] and free > 0:
					tally[tile] += 1.0 / float(free)
		return true
	for tile in allowed[round_index]:
		var t: int = int(tile)
		if used[t]:
			continue
		used[t] = true
		assignment[round_index] = t
		var finished: bool = _walk(allowed, round_index + 1, used, assignment, current_known, tally)
		used[t] = false
		if not finished:
			return false
	return true


func _normalised(weights: Array[float]) -> Array[float]:
	var total: float = 0.0
	for value in weights:
		total += value
	var result: Array[float] = []
	result.resize(weights.size())
	for index in weights.size():
		result[index] = weights[index] / total if total > 0.0 else 1.0 / float(weights.size())
	return result
