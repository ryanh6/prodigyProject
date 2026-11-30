class_name CutlineGame
extends GameLogic
## CUTLINE. Eight players, four groups (A-D). Every group has a limit on the total value that counts and a
## limit on how many cards it holds (between them the groups hold exactly the 24 cards a round uses). Each
## player owns two sets of cards 1-6 (twelve cards) and places THREE of them every round: one card the first
## time round the table and two cards the second time (the second lap runs back the other way). Cards go
## down FACE DOWN: everybody can see who put a card in which group, but not its number. When all 24 are
## down every card is turned over and each group is counted from its highest card to its lowest; a card that
## would push the running total over the group's limit is cut and the count carries on with the next card.
## Equal values are counted in the order they were placed. A card that survives scores by its value:
##
##     value   1  2  3  4  5  6
##     points  1  4  5  6  3  2
##
## Then the groups are emptied and new limits are rolled. 2 to 4 rounds; with 4 every card is used.
## The highest score wins (equal top scores share the win).
##
## WHO PLACES WHEN (the "Placement order" option):
##   bidding   (default) every player starts with 20 coins for the whole match. Each round everybody bids in
##             secret; the highest bid wins the right to set the placement order, and pays what they bid
##             (ties are settled by a random draw). Coins left at the end are worth nothing.
##   shuffle   a new random order every round.
##   rotate    the same order (Player 1, 2, ... 8) every round, but the player who starts moves along one seat.
##
## SECRETS. A placed card's number is private to its owner until the round is counted, and so is a bid until
## all bids are in. This is an event-sync game: the host runs the rules and sees everything; every other
## peer is sent only the events it may see (`events_for_player`) and keeps a copy that knows only its own
## player's cards (`set_viewer`). A copy scrubs whatever it was not entitled to, even if an event carried it.
## Spectators and replays see everything (as in the other hidden-information games).
##
## Commands:  {"type": "bid", "player": seat, "amount": 0..coins}   a secret bid (bidding mode, every player once)
##            {"type": "set_order", "order": [seat, ...]}            the bid winner's placement order (all 8 seats)
##            {"type": "place", "card": 1..6, "group": 0..3}         the player whose turn it is
##            {"type": "next_round"}                                  after the round summary (the host, seat 0, only)
##            {"type": "timeout", "serial": n, "player": seat (optional)} the host's turn timer ran out (option
##                "Turn timer"). Bidding: everyone who hasn't bid bids 0 (a shared device, where they bid one after
##                another, names the one "player" bidding). Ordering: the bid winner's order is the seats in turn
##                from the winner. Placing: the player up places their remaining card(s) for this turn at random.
## Events:    match_started, round_started, bid_placed, bids_revealed, order_set, card_placed, turn_changed,
##            round_resolved, round_ended, match_ended

enum Phase { BIDDING, ORDERING, DRAFTING, ROUND_OVER, MATCH_OVER }

const EV_MATCH_STARTED := &"match_started"
const EV_ROUND_STARTED := &"round_started"
const EV_BID_PLACED := &"bid_placed"
const EV_BIDS_REVEALED := &"bids_revealed"
const EV_ORDER_SET := &"order_set"
const EV_CARD_PLACED := &"card_placed"
const EV_TURN_CHANGED := &"turn_changed"
const EV_ROUND_RESOLVED := &"round_resolved"
const EV_ROUND_ENDED := &"round_ended"
const EV_MATCH_ENDED := &"match_ended"

const ORDER_BIDDING := "bidding"
const ORDER_SHUFFLE := "shuffle"
const ORDER_ROTATE := "rotate"

const GROUP_COUNT: int = 4
## Cards each player places in a round: one on the first lap round the table, two on the second.
const FIRST_LAP_CARDS: int = 1
const SECOND_LAP_CARDS: int = 2
const CARDS_PER_ROUND: int = FIRST_LAP_CARDS + SECOND_LAP_CARDS
## Twelve cards, three a round.
const ROUND_CHOICES: Array[int] = [2, 3, 4]
## Points for a card that was registered, by its value.
const POINTS: Dictionary = {1: 1, 2: 4, 3: 5, 4: 6, 5: 3, 6: 2}
## The groups used by "Same every round" (for 8 players): {limit, capacity}. 24 cards in all.
const FIXED_GROUPS: Array[Dictionary] = [
	{"limit": 23, "capacity": 8}, {"limit": 19, "capacity": 7}, {"limit": 14, "capacity": 5}, {"limit": 11, "capacity": 4}]
## Value allowed per card slot (limit / capacity). Cards are worth 1-6 (3.5 on average), so a ratio near 3 means
## the groups can't take everything and players have to fight for room. It starts at the first value in round 1
## and tightens to the second value in the last round, so later rounds are harder.
const LIMIT_PER_SLOT_FIRST: float = 3.0
const LIMIT_PER_SLOT_LAST: float = 2.3
## A rolled group holds between these many cards.
const MIN_CAPACITY: int = 4
const MAX_CAPACITY: int = 8

var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## -1: this copy may know everything (the host, hot-seat, replays, tests). SPECTATOR_ID: also everything.
## A seat (>= 0): only that player's own bid and cards.
var viewer_id: int = -1

var player_count: int = 8
var rounds_total: int = 4
var round_number: int = 1
var phase: Phase = Phase.DRAFTING
var players: Array[CutlinePlayer] = []
var groups: Array[CutlineGroup] = []
## The order one lap of the round runs in (empty until it is known: while bidding and ordering).
var base_order: Array[int] = []
## The seat at each step of the round: base_order, then base_order backwards (empty until known).
## The first lap's steps place one card each, the second lap's two.
var draft_order: Array[int] = []
## Which step of draft_order is next.
var turn_index: int = 0
## Cards already placed in the current step (0 or 1: a second-lap step places two).
var placed_in_step: int = 0
## Cards placed so far this round (the next card's "order").
var placed_count: int = 0
## Who won this round's bid (-1 until bids are in, and when nobody bids) and what they paid.
var bid_winner: int = -1
var bid_paid: int = 0
## Points each seat earned in the round that just ended (zeros while drafting).
var last_gains: Array[int] = []
## One entry per finished round: {"round": n, "gains": [points per seat]}.
var history: Array = []
var winner_ids: Array[int] = []


static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.add_choice(&"rounds", "Rounds", ROUND_CHOICES, 4,
			"How many rounds are played. Every player places three cards a round, so 4 rounds uses all twelve.", "%d rounds") \
		.add_choice(&"order", "Placement order", [
				{"value": ORDER_BIDDING, "label": "Bid coins for the order"},
				{"value": ORDER_SHUFFLE, "label": "New order every round"},
				{"value": ORDER_ROTATE, "label": "Same order, new starting player"}], ORDER_BIDDING,
			"Bid coins: everyone has 20 coins for the match and bids in secret each round; the top bidder pays their bid and decides the placement order. New order: a fresh random order every round. Same order: Player 1 to 8 every round, but the player who starts moves along one seat.") \
		.add_choice(&"limits", "Group limits", [
				{"value": "random", "label": "New limits every round"},
				{"value": "fixed", "label": "Same every round"}], "random",
			"Whether each round rolls new group limits (total value and card count), or every round uses the same four.") \
		.add_turn_timer(30)


static func points_for(value: int) -> int:
	return int(POINTS.get(value, 0))


func set_viewer(player_id: int) -> void:
	viewer_id = player_id


## One lap of `order`, then the same seats back again.
static func lap_order(order: Array) -> Array[int]:
	var result: Array[int] = []
	for seat in order:
		result.append(int(seat))
	for position in range(order.size() - 1, -1, -1):
		result.append(int(order[position]))
	return result


## The cards a step of the round places: one on the first lap, two on the second.
func cards_for_step(step: int) -> int:
	return FIRST_LAP_CARDS if step < player_count else SECOND_LAP_CARDS


func order_mode() -> String:
	return String(settings.get_value(&"order"))


func uses_bidding() -> bool:
	return order_mode() == ORDER_BIDDING


# --- Starting ---------------------------------------------------------------------------------

func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	rng.seed = match_seed   # every random choice comes from here, so all peers agree on round 1
	sequence = 0
	player_count = settings.player_count
	rounds_total = settings.get_int(&"rounds")
	round_number = 1
	phase = Phase.DRAFTING
	history.clear()
	winner_ids.clear()
	players.clear()
	for seat in player_count:
		var player := CutlinePlayer.new()
		player.deal()
		players.append(player)
	groups.clear()
	base_order.clear()
	draft_order.clear()
	var event := _roll_round(1)
	event["type"] = EV_MATCH_STARTED
	event["rounds_total"] = rounds_total
	return [_emit(event)]


# --- Queries ----------------------------------------------------------------------------------

func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


## The seat whose card is next, or -1 when nobody is placing.
## One lap of the placement order once the bid has decided it, otherwise seat order (see GameLogic.play_order).
func play_order() -> Array[int]:
	return base_order.duplicate()


func current_player_id() -> int:
	if phase != Phase.DRAFTING or turn_index >= draft_order.size():
		return -1
	return draft_order[turn_index]


## How many cards the player whose turn it is still has to place in this turn (1 or 2; 0 when nobody is placing).
func cards_to_place_now() -> int:
	if current_player_id() < 0:
		return 0
	return cards_for_step(turn_index) - placed_in_step


## Cards a seat still has to place this round (0 once its turns are done).
func cards_left(seat: int) -> int:
	if phase != Phase.DRAFTING:
		return 0
	var left := 0
	for step in range(turn_index, draft_order.size()):
		if draft_order[step] == seat:
			left += cards_for_step(step)
	return left - (placed_in_step if current_player_id() == seat else 0)


## The groups that still have room, by index (empty when nobody is placing).
func legal_groups() -> Array[int]:
	var open: Array[int] = []
	if phase != Phase.DRAFTING:
		return open
	for group in groups:
		if not group.is_full():
			open.append(group.index)
	return open


## Everyone's score, in seat order.
func scores() -> Array[int]:
	var result: Array[int] = []
	for player in players:
		result.append(player.score)
	return result


## True once every player has placed a bid this round.
func all_bid() -> bool:
	for player in players:
		if not player.has_bid():
			return false
	return true


## The lowest seat that has not bid yet this round, or -1.
func next_bidder() -> int:
	if phase != Phase.BIDDING:
		return -1
	for seat in player_count:
		if not players[seat].has_bid():
			return seat
	return -1


# --- Turn timer (GameLogic) -------------------------------------------------------------------

func turn_seconds() -> int:
	return settings.turn_seconds()


## Every command starts a fresh clock: each bid (on a shared device they bid one after another), setting the order,
## and each card placed.
func turn_clock_serial() -> int:
	return sequence if phase in [Phase.BIDDING, Phase.ORDERING, Phase.DRAFTING] else -1


## Out of time (the host's rules only, which see every hand). Random choices come from the match's rng, so a replay
## makes the same ones.
func _do_timeout(command: Dictionary) -> Array:
	match phase:
		Phase.BIDDING:
			var late: Array = []
			for seat in player_count:
				if not players[seat].has_bid() and (not command.has("player") or int(command["player"]) == seat):
					late.append(seat)
			var events: Array = [timed_out_event(late, "They bid 0 coins.")]
			for seat in late:
				events.append(_emit({"type": EV_BID_PLACED, "player_id": seat, "amount": 0}))
			if all_bid():
				events.append(_emit(_bids_event()))
			return events
		Phase.ORDERING:
			var order: Array[int] = []
			for step in player_count:
				order.append((bid_winner + step) % player_count)
			return [timed_out_event([bid_winner], "The order goes round the table from them."),
				_emit({"type": EV_ORDER_SET, "player_id": bid_winner, "base_order": order, "draft_order": lap_order(order)})]
	var seat := current_player_id()
	var count := cards_to_place_now()
	var events: Array = [timed_out_event([seat], "Their card was placed at random." if count == 1 else "Their cards were placed at random.")]
	for card_number in count:
		if current_player_id() != seat:
			break
		var hand := players[seat].hand
		var open := legal_groups()
		events.append_array(_do_place(hand[rng.randi_range(0, hand.size() - 1)], open[rng.randi_range(0, open.size() - 1)]))
	return events


# --- Commands ---------------------------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	match String(command.get("type", "")):
		TIMEOUT:
			var named: Variant = command.get("player")
			if named != null and (not (named is int) or named < 0 or named >= player_count or phase != Phase.BIDDING \
					or players[named].has_bid()):
				return "That player isn't bidding."
			return check_timeout(command, actor_id)
		"next_round":
			if phase != Phase.ROUND_OVER:
				return "The round isn't over."
			# Online only the host (seat 0) closes the round summary for everyone.
			return "" if actor_id == -1 or actor_id == 0 else "Only the host starts the next round."
		"bid":
			if phase != Phase.BIDDING:
				return "Nobody is bidding right now."
			if typeof(command.get("player")) != TYPE_INT or typeof(command.get("amount")) != TYPE_INT:
				return "Choose how much to bid."
			var bidder: int = command["player"]
			if bidder < 0 or bidder >= player_count:
				return "There is no such player."
			if actor_id != -1 and actor_id != bidder:
				return "You can only bid for yourself."
			if players[bidder].has_bid():
				return "You have already bid."
			var amount: int = command["amount"]
			if amount < 0 or amount > players[bidder].coins:
				return "You can bid between 0 and %d coins." % players[bidder].coins
			return ""
		"set_order":
			if phase != Phase.ORDERING:
				return "The order can't be set right now."
			if actor_id != -1 and actor_id != bid_winner:
				return "Only the winner of the bid sets the order."
			var order: Variant = command.get("order")
			if not (order is Array) or (order as Array).size() != player_count:
				return "Put every player in the order."
			var seen: Dictionary = {}
			for seat in order as Array:
				if typeof(seat) != TYPE_INT or int(seat) < 0 or int(seat) >= player_count or seen.has(int(seat)):
					return "Put every player in the order exactly once."
				seen[int(seat)] = true
			return ""
		"place":
			if phase != Phase.DRAFTING:
				return "No cards can be placed right now."
			if actor_id != -1 and actor_id != current_player_id():
				return "It isn't your turn."
			if typeof(command.get("card")) != TYPE_INT or typeof(command.get("group")) != TYPE_INT:
				return "Choose a card and a group."
			var card: int = command["card"]
			var group_index: int = command["group"]
			if group_index < 0 or group_index >= groups.size():
				return "There is no such group."
			if not players[current_player_id()].has_card(card):
				return "You don't have that card."
			if groups[group_index].is_full():
				return "Group %s is full." % groups[group_index].group_name()
			return ""
		_:
			return "Unknown command."


func execute(command: Dictionary) -> Array:
	sequence += 1
	match String(command["type"]):
		"next_round":
			return [_emit(_roll_round(round_number + 1))]
		"bid":
			var events: Array = [_emit({"type": EV_BID_PLACED, "player_id": int(command["player"]), "amount": int(command["amount"])})]
			if all_bid():
				events.append(_emit(_bids_event()))
			return events
		TIMEOUT:
			return _do_timeout(command)
		"set_order":
			var order: Array[int] = []
			for seat in command["order"] as Array:
				order.append(int(seat))
			return [_emit({"type": EV_ORDER_SET, "player_id": bid_winner, "base_order": order, "draft_order": lap_order(order)})]
	return _do_place(int(command["card"]), int(command["group"]))


func _do_place(card: int, group_index: int) -> Array:
	var seat := current_player_id()
	var step_done := placed_in_step + 1 >= cards_for_step(turn_index)
	var events: Array = [_emit({"type": EV_CARD_PLACED, "player_id": seat, "card": card, "group": group_index,
			"order": placed_count, "turn_index": turn_index, "step_done": step_done})]
	if turn_index >= draft_order.size():
		events.append_array(_resolve_round())
	elif step_done:
		events.append({"type": EV_TURN_CHANGED, "player_id": draft_order[turn_index]})
	return events


# --- Rounds -----------------------------------------------------------------------------------

## Everything a new round needs, rolled from the seed (so only the host does it, apart from round 1): the
## groups, and the order if it isn't bid for. Public, so it is the same event for every peer.
func _roll_round(number: int) -> Dictionary:
	var order: Array[int] = []
	var first_phase := Phase.BIDDING
	match order_mode():
		ORDER_SHUFFLE:
			order = _shuffled_seats()
			first_phase = Phase.DRAFTING
		ORDER_ROTATE:
			for step in player_count:
				order.append(posmod(number - 1 + step, player_count))
			first_phase = Phase.DRAFTING
	var rolled := _roll_groups(number)
	var snapshots: Array = []
	for group in rolled:
		snapshots.append({"index": group.index, "limit": group.limit, "capacity": group.capacity})
	return {"type": EV_ROUND_STARTED, "round_number": number, "phase": int(first_phase),
			"base_order": order, "draft_order": lap_order(order) if not order.is_empty() else [], "groups": snapshots}


func _shuffled_seats() -> Array[int]:
	var seats: Array[int] = []
	for seat in player_count:
		seats.append(seat)
	for position in range(seats.size() - 1, 0, -1):
		var other := rng.randi() % (position + 1)
		var kept := seats[position]
		seats[position] = seats[other]
		seats[other] = kept
	return seats


## Four empty groups. Between them they hold exactly as many cards as the players will place, so the last
## placer always has somewhere to put theirs.
func _roll_groups(number: int = 1) -> Array[CutlineGroup]:
	var slots := player_count * CARDS_PER_ROUND
	var base := slots / GROUP_COUNT
	var capacities: Array[int] = []
	for index in GROUP_COUNT:
		capacities.append(base + (1 if index < slots % GROUP_COUNT else 0))
	var rolled: Array[CutlineGroup] = []
	if settings.get_value(&"limits") == "fixed":
		if player_count == 8:
			for index in GROUP_COUNT:
				rolled.append(CutlineGroup.new(index, int(FIXED_GROUPS[index]["limit"]), int(FIXED_GROUPS[index]["capacity"])))
			return rolled
		var fixed_limits := _descending_limits(capacities, (LIMIT_PER_SLOT_FIRST + LIMIT_PER_SLOT_LAST) / 2.0, false)
		for index in GROUP_COUNT:
			rolled.append(CutlineGroup.new(index, fixed_limits[index], capacities[index]))
		return rolled
	var low := maxi(mini(base, MIN_CAPACITY), 1)
	var high := maxi(base, MAX_CAPACITY)
	for attempt in GROUP_COUNT * 4:   # shuffle card slots between groups
		var from := rng.randi() % GROUP_COUNT
		var to := rng.randi() % GROUP_COUNT
		if from != to and capacities[from] > low and capacities[to] < high:
			capacities[from] -= 1
			capacities[to] += 1
	# A always holds the most cards and D the fewest.
	capacities.sort_custom(func(a: int, b: int) -> bool: return a > b)
	var progress := 0.0 if rounds_total <= 1 else clampf(float(number - 1) / float(rounds_total - 1), 0.0, 1.0)
	var ratio := lerpf(LIMIT_PER_SLOT_FIRST, LIMIT_PER_SLOT_LAST, progress)
	var limits := _descending_limits(capacities, ratio, true)
	for index in GROUP_COUNT:
		rolled.append(CutlineGroup.new(index, limits[index], capacities[index]))
	return rolled


## One limit per group (capacities are already A to D, biggest first): about `ratio` points a card slot, with a
## little jitter if `jitter`. The limits always get strictly lower from A to D.
func _descending_limits(capacities: Array[int], ratio: float, jitter: bool) -> Array[int]:
	var limits: Array[int] = []
	for capacity in capacities:
		limits.append(_limit_for(capacity, ratio) + (rng.randi_range(-1, 1) if jitter else 0))
	limits.sort_custom(func(a: int, b: int) -> bool: return a > b)
	for index in range(1, limits.size()):
		if limits[index] >= limits[index - 1]:
			limits[index] = limits[index - 1] - 1
	if limits[limits.size() - 1] < 3:   # tiny tables: lift everything so the last group can still count a card
		var lift := 3 - limits[limits.size() - 1]
		for index in limits.size():
			limits[index] += lift
	return limits


## About `ratio` points of value a card slot.
static func _limit_for(capacity: int, ratio: float) -> int:
	return roundi(capacity * ratio)


func _zeros() -> Array[int]:
	var zeros: Array[int] = []
	zeros.resize(player_count)
	zeros.fill(0)
	return zeros


## Settles the bids: the highest wins and pays it; ties go to a random one of the tied bidders.
func _bids_event() -> Dictionary:
	var bids: Array[int] = []
	var best := -1
	for player in players:
		bids.append(player.bid)
		best = maxi(best, player.bid)
	var tied: Array[int] = []
	for seat in player_count:
		if bids[seat] == best:
			tied.append(seat)
	var winner: int = tied[rng.randi() % tied.size()] if tied.size() > 1 else tied[0]
	var coins_after: Array[int] = []
	for seat in player_count:
		coins_after.append(players[seat].coins - (best if seat == winner else 0))
	return {"type": EV_BIDS_REVEALED, "bids": bids, "winner": winner, "paid": best, "tied": tied.size() > 1, "coins": coins_after}


## All 24 cards are down: turn them over and count every group.
func _resolve_round() -> Array:
	var gains := _zeros()
	var resolved: Array = []
	for group in groups:
		var counted := CutlineGroup.resolve_entries(group.entries, group.limit)
		var registered: Array = counted["registered"]
		var rows: Array = []
		for position in group.entries.size():
			var row: Dictionary = (group.entries[position] as Dictionary).duplicate()
			row["registered"] = bool(registered[position])
			row["points"] = points_for(int(row["value"])) if row["registered"] else 0
			gains[int(row["seat"])] += int(row["points"])
			rows.append(row)
		resolved.append({"index": group.index, "limit": group.limit, "capacity": group.capacity,
				"total": int(counted["total"]), "entries": rows})
	var events: Array = [_emit({"type": EV_ROUND_RESOLVED, "round_number": round_number, "groups": resolved, "gains": gains.duplicate()})]
	var final := round_number >= rounds_total
	events.append(_emit({"type": EV_ROUND_ENDED, "round_number": round_number, "scores": scores(), "final": final}))
	if final:
		events.append(_emit({"type": EV_MATCH_ENDED, "winner_ids": _winners()}))
	return events


func _winners() -> Array[int]:
	var best := -1
	for player in players:
		best = maxi(best, player.score)
	var winners: Array[int] = []
	for seat in player_count:
		if players[seat].score == best:
			winners.append(seat)
	return winners


# --- Applying events (on the host and on every other copy alike) ------------------------------

func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_MATCH_STARTED, EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			if event.has("rounds_total"):
				rounds_total = int(event["rounds_total"])
			phase = int(event["phase"]) as Phase
			groups.clear()
			for entry in event["groups"]:
				groups.append(CutlineGroup.new(int(entry["index"]), int(entry["limit"]), int(entry["capacity"])))
			base_order = _ints(event["base_order"])
			draft_order = _ints(event["draft_order"])
			turn_index = 0
			placed_in_step = 0
			placed_count = 0
			bid_winner = -1
			bid_paid = 0
			last_gains = _zeros()
			for player in players:
				player.start_round()
		EV_BID_PLACED:
			players[int(event["player_id"])].bid = int(event["amount"])
		EV_BIDS_REVEALED:
			for seat in player_count:
				players[seat].bid = int(event["bids"][seat])
				players[seat].coins = int(event["coins"][seat])
			bid_winner = int(event["winner"])
			bid_paid = int(event["paid"])
			phase = Phase.ORDERING
		EV_ORDER_SET:
			base_order = _ints(event["base_order"])
			draft_order = _ints(event["draft_order"])
			turn_index = 0
			placed_in_step = 0
			phase = Phase.DRAFTING
		EV_CARD_PLACED:
			var seat := int(event["player_id"])
			players[seat].take_card(int(event["card"]))
			groups[int(event["group"])].add(seat, int(event["card"]), int(event["order"]))
			placed_count += 1
			placed_in_step += 1
			if bool(event["step_done"]):
				turn_index += 1
				placed_in_step = 0
		EV_ROUND_RESOLVED:
			var by_seat: Array = []
			for seat in player_count:
				by_seat.append([])
			for entry in event["groups"]:
				var group := groups[int(entry["index"])]
				group.entries.clear()
				for row in entry["entries"]:
					group.entries.append({"seat": int(row["seat"]), "value": int(row["value"]), "order": int(row["order"]),
							"registered": bool(row["registered"]), "points": int(row["points"])})
					(by_seat[int(row["seat"])] as Array).append(row)
				group.resolved = true
			for seat in player_count:
				var rows: Array = by_seat[seat]
				rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["order"]) < int(b["order"]))
				players[seat].reveal_round(rows.map(func(row: Dictionary) -> int: return int(row["value"])))
				players[seat].score += int(event["gains"][seat])
			last_gains = _ints(event["gains"])
			history.append({"round": int(event["round_number"]), "gains": last_gains.duplicate()})
			# Everything is face up now (a limited copy must not scrub it again).
			phase = Phase.MATCH_OVER if round_number >= rounds_total else Phase.ROUND_OVER
		EV_ROUND_ENDED:
			phase = Phase.MATCH_OVER if bool(event["final"]) else Phase.ROUND_OVER
		EV_MATCH_ENDED:
			winner_ids = _ints(event["winner_ids"])
	_scrub()


## A copy limited to one player forgets anything that isn't theirs while it is secret, whatever it was told,
## so a copy can never be a leak even if an event carried too much.
func _scrub() -> void:
	if viewer_id < 0 or (phase != Phase.BIDDING and phase != Phase.DRAFTING):
		return
	for seat in players.size():
		if seat != viewer_id:
			players[seat].forget_secrets(phase == Phase.BIDDING)
	if phase == Phase.DRAFTING:
		for group in groups:
			for entry in group.entries:
				if int(entry["seat"]) != viewer_id:
					entry["value"] = CutlinePlayer.UNKNOWN


# --- What each player may be told -------------------------------------------------------------

## Event sync: the host runs the rules and sends every other peer only the events it may see.
func uses_event_sync() -> bool:
	return true


func events_for_player(events: Array, player_id: int) -> Array:
	if player_id < 0:   # hot-seat, a spectator or a replay sees everything
		return events
	var allowed: Array = []
	for event in events:
		var copy: Dictionary = (event as Dictionary).duplicate(true)
		match StringName(copy["type"]):
			EV_BID_PLACED:
				if int(copy["player_id"]) != player_id:
					copy["amount"] = CutlinePlayer.BID_HIDDEN
			EV_CARD_PLACED:
				if int(copy["player_id"]) != player_id:
					copy["card"] = CutlinePlayer.UNKNOWN
		allowed.append(copy)
	return allowed


func apply_events(events: Array) -> void:
	for event in events:
		_apply(event)
	sequence += 1


## A snapshot for one player: while things are secret, only their own bid and cards plus public information.
func snapshot_for_player(player_id: int) -> Dictionary:
	var data := to_dict()
	if player_id < 0 or (phase != Phase.BIDDING and phase != Phase.DRAFTING):
		return data
	for seat in player_count:
		if seat != player_id:
			var scrubbed := CutlinePlayer.new()
			scrubbed.from_dict(data["players"][seat])
			scrubbed.forget_secrets(phase == Phase.BIDDING)
			data["players"][seat] = scrubbed.to_dict()
	if phase == Phase.DRAFTING:
		for group_data in data["groups"]:
			for entry in group_data["entries"]:
				if int(entry["seat"]) != player_id:
					entry["value"] = CutlinePlayer.UNKNOWN
	return data


# --- Snapshots --------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var player_data: Array = []
	for player in players:
		player_data.append(player.to_dict())
	var group_data: Array = []
	for group in groups:
		group_data.append(group.to_dict())
	return {
		"settings": settings.to_dict(),
		"player_count": player_count,
		"rounds_total": rounds_total,
		"round_number": round_number,
		"phase": int(phase),
		"players": player_data,
		"groups": group_data,
		"base_order": base_order.duplicate(),
		"draft_order": draft_order.duplicate(),
		"turn_index": turn_index,
		"placed_in_step": placed_in_step,
		"placed_count": placed_count,
		"bid_winner": bid_winner,
		"bid_paid": bid_paid,
		"last_gains": last_gains.duplicate(),
		"history": history.duplicate(true),
		"winner_ids": winner_ids.duplicate(),
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"sequence": sequence,
	}


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	player_count = int(data["player_count"])
	rounds_total = int(data["rounds_total"])
	round_number = int(data["round_number"])
	phase = int(data["phase"]) as Phase
	players.clear()
	for entry in data["players"]:
		var player := CutlinePlayer.new()
		player.from_dict(entry)
		players.append(player)
	groups.clear()
	for entry in data["groups"]:
		groups.append(CutlineGroup.from_dict(entry))
	base_order = _ints(data["base_order"])
	draft_order = _ints(data["draft_order"])
	turn_index = int(data["turn_index"])
	placed_in_step = int(data["placed_in_step"])
	placed_count = int(data["placed_count"])
	bid_winner = int(data["bid_winner"])
	bid_paid = int(data["bid_paid"])
	last_gains = _ints(data["last_gains"])
	history = (data["history"] as Array).duplicate(true)
	winner_ids = _ints(data["winner_ids"])
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	sequence = int(data["sequence"])


static func _ints(values: Array) -> Array[int]:
	var result: Array[int] = []
	for value in values:
		result.append(int(value))
	return result
