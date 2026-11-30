class_name CutlineBot
extends BotBrain
## Plays Cutline fairly. A bot runs next to the host's full copy of the game, so it could read every placed
## card and every bid; it doesn't. It reads only what its seat may know: its own hand, its own face-down
## cards, its own coins, and what is public (who put a card in which group, the cards of finished rounds,
## everybody's coins). What each opponent can still hold is worked out as "twelve cards minus what they
## showed in earlier rounds", and the cards they have already put down this round are guessed from that, as a
## person keeping track would.
##
## PLACING. What it cannot know is what the cards it can't see are, or what the players after it will do. So it
## tries each (card, group) it could play against many random guesses at all of that, counts the groups
## each time, and plays the one that scores the most on average.
##   EASY    a random card into a random open group.
##   MEDIUM  a few guesses (the others play at random). Now and then it takes its second-best idea.
##   HARD    many more guesses, and the others are guessed to play sensibly: each looks at a few
##           options and takes the one that would score best right now.
## BIDDING. EASY bids small random amounts. The others bid around their fair share of the coins left, and
## spend most of them in the last round (coins left at the end are worth nothing).
## ORDERING. EASY orders at random. The others try every place in the order for themselves against guesses at
## the round, and put themselves where it is worth most.

const SAMPLES_MEDIUM: int = 10
const SAMPLES_HARD: int = 24
const ORDER_SAMPLES_MEDIUM: int = 4
const ORDER_SAMPLES_HARD: int = 10
## How many options a guessed opponent looks at (HARD).
const OPPONENT_LOOKS: int = 3


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as CutlineGame
	match game.phase:
		CutlineGame.Phase.BIDDING:
			for seat in game.player_count:
				if bot_seats.has(seat) and not game.players[seat].has_bid():
					return seat
		CutlineGame.Phase.ORDERING:
			return game.bid_winner if bot_seats.has(game.bid_winner) else -1
		CutlineGame.Phase.DRAFTING:
			var seat := game.current_player_id()
			return seat if seat >= 0 and bot_seats.has(seat) else -1
	return -1


func think_seconds(logic: GameLogic, _seat: int) -> float:
	match (logic as CutlineGame).phase:
		CutlineGame.Phase.BIDDING:
			return rng.randf_range(0.1, 0.35)
		CutlineGame.Phase.ORDERING:
			return rng.randf_range(0.8, 1.4)
	return rng.randf_range(0.3, 0.8)   # 24 placements a round: keep it brisk


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as CutlineGame
	match game.phase:
		CutlineGame.Phase.BIDDING:
			return {"type": "bid", "player": seat, "amount": _bid(game, seat)}
		CutlineGame.Phase.ORDERING:
			return {"type": "set_order", "order": _order(game, seat)}
		CutlineGame.Phase.DRAFTING:
			return _placement(game, seat)
	return {}


# --- Bidding -------------------------------------------------------------------------------------

func _bid(game: CutlineGame, seat: int) -> int:
	var coins := game.players[seat].coins
	if level == Level.EASY:
		return rng.randi_range(0, mini(coins, 4))
	var rounds_left := maxi(game.rounds_total - game.round_number + 1, 1)
	var amount := 0.0
	if rounds_left == 1:
		amount = coins * rng.randf_range(0.45 if level == Level.MEDIUM else 0.6, 1.0)
	else:
		amount = float(coins) / rounds_left * rng.randf_range(0.3, 1.6)
	return clampi(roundi(amount), 0, coins)


# --- Ordering ------------------------------------------------------------------------------------

func _order(game: CutlineGame, seat: int) -> Array[int]:
	var others: Array[int] = []
	for other in game.player_count:
		if other != seat:
			others.append(other)
	_shuffle(others)
	var position := rng.randi() % game.player_count
	if level != Level.EASY:
		var samples := ORDER_SAMPLES_HARD if level == Level.HARD else ORDER_SAMPLES_MEDIUM
		var best := -1.0
		for candidate in game.player_count:
			var total := 0.0
			for sample in samples:
				var trial: Array[int] = others.duplicate()
				_shuffle(trial)
				trial.insert(candidate, seat)
				total += _round_from_scratch(game, seat, trial, level == Level.HARD)
			var average := total / samples + rng.randf() * 0.001
			if average > best:
				best = average
				position = candidate
	var order: Array[int] = others.duplicate()
	order.insert(position, seat)
	return order


## What `seat` scores in one guess at a whole round played in `order` (every hand is its round-start hand).
func _round_from_scratch(game: CutlineGame, seat: int, order: Array[int], careful: bool) -> float:
	var piles: Array = []
	for group in game.groups:
		piles.append([])
	var hands: Array = []
	for other in game.player_count:
		hands.append(CutlinePlayer.unplayed(game.players[other].played))
	var steps := CutlineGame.lap_order(order)
	_finish_round(game, piles, hands, steps, 0, game.cards_for_step(0), 0, careful)
	return _points_of(game, piles, seat)


# --- Placing -------------------------------------------------------------------------------------

func _placement(game: CutlineGame, seat: int) -> Dictionary:
	var open := game.legal_groups()
	var hand: Array[int] = game.players[seat].hand
	if open.is_empty() or hand.is_empty():
		return {}
	if level == Level.EASY:
		return _place(hand[rng.randi() % hand.size()], open[rng.randi() % open.size()])

	var samples := SAMPLES_HARD if level == Level.HARD else SAMPLES_MEDIUM
	var worlds: Array = []
	for sample in samples:
		worlds.append(_world(game, seat))
	var scored: Array = []   # [expected points, card, group]
	var seen: Dictionary = {}
	for card in hand:
		if seen.has(card):
			continue
		seen[card] = true
		for group_index in open:
			var total := 0.0
			for world in worlds:
				total += _play_out(game, world, seat, card, group_index, level == Level.HARD)
			scored.append([total / float(samples) + rng.randf() * 0.001, card, group_index])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var pick: Array = scored[0]
	if level == Level.MEDIUM and scored.size() > 1 and rng.randf() < 0.12:
		pick = scored[1]
	return _place(int(pick[1]), int(pick[2]))


func _place(card: int, group_index: int) -> Dictionary:
	return {"type": "place", "card": card, "group": group_index}


## One guess at everything this seat cannot see. The piles hold every card on the table: this seat's own
## are known, and each other seat's cards already put down this round are dealt out of what they could hold
## (their hand when the round began). `hands` is what each seat still holds, in the same guess.
func _world(game: CutlineGame, seat: int) -> Dictionary:
	var hands: Array = []
	var put_down: Array = []   # per seat: the values of the cards on the table, in placement order
	for other in game.player_count:
		if other == seat:
			hands.append(game.players[seat].hand.duplicate())
			put_down.append(game.players[seat].placed.duplicate())   # my own face-down cards: I know them
		else:
			var pool: Array[int] = CutlinePlayer.unplayed(game.players[other].played)
			_shuffle(pool)
			var count: int = game.players[other].placed.size()   # how many, not which
			put_down.append(pool.slice(0, count))
			hands.append(pool.slice(count))
	var table: Array = []
	for group in game.groups:
		for entry in group.entries:
			table.append({"seat": int(entry["seat"]), "order": int(entry["order"]), "group": group.index})
	table.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["order"]) < int(b["order"]))
	var used: Array = []
	used.resize(game.player_count)
	used.fill(0)
	var piles: Array = []
	for group in game.groups:
		piles.append([])
	for item in table:
		var owner: int = item["seat"]
		var value: int = (put_down[owner] as Array)[used[owner]]
		used[owner] += 1
		(piles[int(item["group"])] as Array).append({"value": value, "order": int(item["order"]), "seat": owner})
	return {"piles": piles, "hands": hands}


## One guess at how the round ends if `seat` plays `card` into `group_index` now: what `seat` scores.
func _play_out(game: CutlineGame, world: Dictionary, seat: int, card: int, group_index: int, careful: bool) -> float:
	var piles: Array = []
	for pile in world["piles"]:
		piles.append((pile as Array).duplicate())
	var hands: Array = []
	for hand in world["hands"]:
		hands.append((hand as Array).duplicate())
	var order: int = game.placed_count
	piles[group_index].append({"value": card, "order": order, "seat": seat})
	(hands[seat] as Array).erase(card)
	var from_step := game.turn_index
	var left := game.cards_to_place_now() - 1
	if left <= 0:
		from_step += 1
		left = game.cards_for_step(from_step) if from_step < game.draft_order.size() else 0
	_finish_round(game, piles, hands, game.draft_order, from_step, left, order + 1, careful)
	return _points_of(game, piles, seat)


## Plays the rest of the round on `piles` and `hands` (copies; they are changed): from step `from_step` of
## `steps`, where `first_count` cards are still to place, every seat plays at random, or a little more
## sensibly when `careful`.
func _finish_round(game: CutlineGame, piles: Array, hands: Array, steps: Array, from_step: int, first_count: int, order_start: int, careful: bool) -> void:
	var order := order_start
	for step in range(from_step, steps.size()):
		var other: int = steps[step]
		var count: int = first_count if step == from_step else game.cards_for_step(step)
		for _card in count:
			var hand: Array = hands[other]
			if hand.is_empty():
				continue
			var open: Array = []
			for index in piles.size():
				if (piles[index] as Array).size() < game.groups[index].capacity:
					open.append(index)
			if open.is_empty():
				return
			var choice_card: int = hand[rng.randi() % hand.size()]
			var choice_group: int = open[rng.randi() % open.size()]
			if careful:
				var best := -1.0
				for look in OPPONENT_LOOKS:
					var try_card: int = hand[rng.randi() % hand.size()]
					var try_group: int = open[rng.randi() % open.size()]
					var worth := _worth_now(piles[try_group], game.groups[try_group].limit, try_card, order, other) + rng.randf() * 0.01
					if worth > best:
						best = worth
						choice_card = try_card
						choice_group = try_group
			piles[choice_group].append({"value": choice_card, "order": order, "seat": other})
			hand.erase(choice_card)
			order += 1


## What `seat` scores when the piles are counted.
func _points_of(game: CutlineGame, piles: Array, seat: int) -> float:
	var mine := 0.0
	for index in piles.size():
		var pile: Array = piles[index]
		var counted := CutlineGroup.resolve_entries(pile, game.groups[index].limit)
		var registered: Array = counted["registered"]
		for position in pile.size():
			if bool(registered[position]) and int(pile[position]["seat"]) == seat:
				mine += CutlineGame.points_for(int(pile[position]["value"]))
	return mine


## Points `card` would earn for `seat` if the group were counted right now with it added.
func _worth_now(pile: Array, limit: int, card: int, order: int, seat: int) -> float:
	var trial: Array = pile.duplicate()
	trial.append({"value": card, "order": order, "seat": seat})
	var counted := CutlineGroup.resolve_entries(trial, limit)
	var registered: Array = counted["registered"]
	return float(CutlineGame.points_for(card)) if bool(registered[trial.size() - 1]) else 0.0


func _shuffle(values: Array) -> void:
	for position in range(values.size() - 1, 0, -1):
		var other := rng.randi() % (position + 1)
		var kept: Variant = values[position]
		values[position] = values[other]
		values[other] = kept
