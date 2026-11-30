class_name HeavyLoad13Bot
extends BotBrain
## Plays Heavy 13 fairly. Cards and coins left are public, but other players' picks are secret until
## the reveal, so while picking the bot only guesses at them (it deals the others random picks from
## what they still hold and sees how its own choice fares); once everything is revealed it knows how
## the round will go and picks the best moment to place or pass.
##
##   EASY    random picks, random scales, never passes.
##   MEDIUM  tries each pick against a few guesses at what the others will pick, avoiding penalties.
##   HARD    more guesses, also likes making others take penalties, and saves its rainbow coin.

const SCALE_COUNT: int = 3
const RAINBOW_INDEX: int = 3
const PLACE: int = 0
const PASS: int = 1

const SAMPLES_MEDIUM: int = 12
const SAMPLES_HARD: int = 36
## How much it minds using its rainbow coin up (in penalty points).
const RAINBOW_COST_MEDIUM: float = 0.25
const RAINBOW_COST_HARD: float = 0.45
## How much hard bots like it when others take penalties.
const OTHERS_WEIGHT_HARD: float = 0.25


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as HeavyLoad13Game
	match game.phase:
		HeavyLoad13Game.Phase.PICKING:
			for seat in bot_seats:
				if not game.players[int(seat)].locked:
					return int(seat)
		HeavyLoad13Game.Phase.PLACING:
			var actor: int = game.current_actor()
			if bot_seats.has(actor):
				return actor
	return -1


func think_seconds(logic: GameLogic, _seat: int) -> float:
	var game := logic as HeavyLoad13Game
	if game.phase == HeavyLoad13Game.Phase.PICKING:
		return rng.randf_range(0.6, 2.2)
	return rng.randf_range(0.7, 1.3)


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as HeavyLoad13Game
	if game.phase == HeavyLoad13Game.Phase.PICKING:
		return _pick(game, seat)
	return _place_or_pass(game, seat)


# --- Picking --------------------------------------------------------------------------

func _pick(game: HeavyLoad13Game, seat: int) -> Dictionary:
	var me: HeavyLoadPlayer = game.players[seat]
	var cards: Array = me.hand.duplicate()
	var kinds: Array = []
	for kind in HeavyLoad13Game.COIN_KINDS:
		if me.has_coin(kind):
			kinds.append(kind)
	if cards.is_empty() or kinds.is_empty():
		return {}
	if level == Level.EASY:
		return _pick_command(seat, int(cards[rng.randi() % cards.size()]), String(kinds[rng.randi() % kinds.size()]))

	var sample_count: int = SAMPLES_HARD if level == Level.HARD else SAMPLES_MEDIUM
	var samples: Array = []
	for index in sample_count:
		samples.append(_guess_others(game, seat))
	var rainbow_cost: float = RAINBOW_COST_HARD if level == Level.HARD else RAINBOW_COST_MEDIUM

	var scored: Array = []   # [cost (lower is better), card, kind]
	for card in cards:
		for kind in kinds:
			var total: float = 0.0
			for guess in samples:
				total += _round_cost(game, seat, int(card), String(kind), guess)
			var cost: float = total / float(samples.size())
			if kind == HeavyLoad13Game.RAINBOW:
				cost += rainbow_cost
			scored.append([cost + rng.randf() * 0.001, int(card), String(kind)])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var choice: Array = scored[0]
	if level == Level.MEDIUM and scored.size() > 1 and rng.randf() < 0.15:
		choice = scored[1]
	return _pick_command(seat, int(choice[1]), String(choice[2]))


func _pick_command(seat: int, card: int, coin: String) -> Dictionary:
	return {"type": "pick", "player": seat, "card": card, "coin": coin}


## A guess at everyone else's picks: for each other player, a random card from their hand and a coin
## from their purse. Returns {seat: {"card": int, "coin": String}}.
func _guess_others(game: HeavyLoad13Game, seat: int) -> Dictionary:
	var guess: Dictionary = {}
	for other in game.player_count:
		if other == seat:
			continue
		var player: HeavyLoadPlayer = game.players[other]
		if player.hand.is_empty():
			continue
		var card: int = int(player.hand[rng.randi() % player.hand.size()])
		var pool: Array = []
		for kind in HeavyLoad13Game.COIN_KINDS:
			for copy in player.coin_count(kind):
				pool.append(kind)
		var coin: String = String(pool[rng.randi() % pool.size()]) if not pool.is_empty() else "red"
		guess[other] = {"card": card, "coin": coin}
	return guess


## What the round costs `seat` if everyone picks as in `guess` and `seat` picks card/coin: its own
## penalty points (and, for hard bots, a reward for penalties that fall on others).
func _round_cost(game: HeavyLoad13Game, seat: int, card: int, coin: String, guess: Dictionary) -> float:
	var picks: Array = []
	for player in game.player_count:
		picks.append({"card": card, "coin": coin} if player == seat else guess.get(player, {"card": 0, "coin": "red"}))
	var order: Array = HeavyLoad13Game.compute_order(picks, game.token, game.player_count)
	var queue: Array = order.map(func(id) -> int: return int(id))
	var penalties: Array = _play_out(game, queue, [], picks, -1, [])
	var cost: float = float(penalties[seat])
	if level == Level.HARD and game.player_count > 1:
		var others: float = 0.0
		for player in game.player_count:
			if player != seat:
				others += float(penalties[player])
		cost -= OTHERS_WEIGHT_HARD * others / float(game.player_count - 1)
	return cost


# --- Placing -----------------------------------------------------------------------------

func _place_or_pass(game: HeavyLoad13Game, seat: int) -> Dictionary:
	var options: Array = []   # each: [kind, scale index]
	for scale in game.legal_scales(seat):
		options.append([PLACE, HeavyLoad13Game.SCALES.find(scale)])
	if game.can_pass(seat) and level != Level.EASY:
		options.append([PASS, -1])
	if level == Level.EASY:
		var scale_options: Array = options.filter(func(o: Array) -> bool: return o[0] == PLACE)
		var easy: Array = scale_options[rng.randi() % scale_options.size()]
		return _place_command(seat, int(easy[1]))

	var picks: Array = []
	for player in game.player_count:
		picks.append({"card": game.card_of(player), "coin": game.coin_of(player)})
	var best: Array = options[0]
	var best_cost: float = INF
	for option in options:
		var penalties: Array = _play_out(game, game.queue.duplicate(), game.passed.duplicate(), picks, seat, option)
		var cost: float = float(penalties[seat])
		if level == Level.HARD and game.player_count > 1:
			var others: float = 0.0
			for player in game.player_count:
				if player != seat:
					others += float(penalties[player])
			cost -= OTHERS_WEIGHT_HARD * others / float(game.player_count - 1)
		cost += rng.randf() * 0.001
		if cost < best_cost:
			best_cost = cost
			best = option
	if level == Level.MEDIUM and options.size() > 1 and rng.randf() < 0.1:
		best = options[rng.randi() % options.size()]
	if int(best[0]) == PASS:
		return {"type": "pass", "player": seat}
	return _place_command(seat, int(best[1]))


func _place_command(seat: int, scale_index: int) -> Dictionary:
	return {"type": "place", "player": seat, "scale": HeavyLoad13Game.SCALES[scale_index]}


# --- Playing a round out ----------------------------------------------------------------

## Plays the rest of a round on a copy of the scales: everyone follows the same simple habit (place
## where it costs least, pass if every place costs something and passing is allowed), except that
## `me` first does `forced` ([kind, scale index]) if it is not empty. Returns each seat's penalty.
func _play_out(game: HeavyLoad13Game, queue: Array, passed: Array, picks: Array, me: int, forced: Array) -> Array:
	var totals: Array = []
	var counts: Array = []
	for color in HeavyLoad13Game.SCALES:
		totals.append(game.scale_total(color))
		counts.append(game.scale_models[color].size())
	var penalties: Array = []
	penalties.resize(game.player_count)
	penalties.fill(0)
	var forced_pending: bool = not forced.is_empty()

	while true:
		var actor: int
		var in_queue: bool = not queue.is_empty()
		if in_queue:
			actor = int(queue[0])
		elif not passed.is_empty():
			actor = int(passed.back())
		else:
			break
		var weight: int = int(picks[actor]["card"])
		var coin_index: int = HeavyLoad13Game.COIN_KINDS.find(String(picks[actor]["coin"]))
		var move: Array
		if actor == me and forced_pending:
			move = forced
			forced_pending = false
		else:
			move = _habit(weight, coin_index, totals, counts, in_queue)
		if int(move[0]) == PASS and in_queue:
			queue.pop_front()
			passed.append(actor)
			continue
		if in_queue:
			queue.pop_front()
		else:
			passed.pop_back()
		var scale: int = int(move[1])
		if scale < 0 or (coin_index < SCALE_COUNT and scale != coin_index):
			scale = coin_index if coin_index < SCALE_COUNT else 0
		if totals[scale] + weight >= HeavyLoad13Game.LIMIT and counts[scale] > 0:
			penalties[actor] += counts[scale]
			totals[scale] = weight
			counts[scale] = 1
		else:
			totals[scale] += weight
			counts[scale] += 1
	return penalties


## What a player normally does: [PLACE, scale index] or [PASS, -1].
func _habit(weight: int, coin_index: int, totals: Array, counts: Array, can_pass: bool) -> Array:
	var best_scale: int = -1
	var best_penalty: int = 1 << 30
	var best_total: int = -1
	var choices: Array = [coin_index] if coin_index < SCALE_COUNT else [0, 1, 2]
	for scale in choices:
		var after: int = int(totals[scale]) + weight
		var penalty: int = int(counts[scale]) if (after >= HeavyLoad13Game.LIMIT and int(counts[scale]) > 0) else 0
		var safe_total: int = after if after < HeavyLoad13Game.LIMIT else -1
		if penalty < best_penalty or (penalty == best_penalty and safe_total > best_total):
			best_penalty = penalty
			best_total = safe_total
			best_scale = int(scale)
	if best_penalty > 0 and can_pass:
		return [PASS, -1]
	return [PLACE, best_scale]
