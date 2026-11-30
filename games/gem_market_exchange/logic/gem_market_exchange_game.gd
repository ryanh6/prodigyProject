class_name GemMarketExchangeGame
extends GameLogic
## GEM MARKET EXCHANGE. Nine players and a deck of 13 gem cards (see GemMarketCards).
##
## Each round (three by default: the "Rounds" option) the 13 cards are dealt face down: one to each player, three to the common zone and one
## to the discard. Players may look only at their own card. In a snake draft (1..9, then 9..1) each player, on
## their turn, must swap their card with another player's (no permission needed), with one of the three common-zone
## cards, or with the discard: there is no passing. A player who holds an amethyst may only swap it with
## another player. Then every card is revealed. An amethyst or diamond scores what is printed on it. An emerald, sapphire or ruby card scores its number
## times how many cards of the same gem are in the common zone (so an Emerald +2 with two emeralds in the common
## zone is worth 4, and with none it is worth 0). Taking an amethyst from a player on your own turn is worth +3
## (revealed at the end of the round). Most points after the last round wins.
##
## CURSED MODE (option). The discard becomes the cursed zone. At the reveal, a player whose card is the same gem as
## the card in the cursed zone scores minus the number on their card instead (no multiplier): a cursed diamond 6
## scores -6, a cursed amethyst -6 scores +6. Swapping with the cursed zone works exactly like the discard.
##
## TURN TIMER (option, off by default; one minute per turn when on). The clock is the screen's: when the player up
## runs out of time the host sends "timeout" and that player's turn ends without a swap (they keep their card, even
## an amethyst). It is the only way a turn passes without a swap.
##
## WHO STARTS. Player 1 starts round 1. In every later round the snake starts with the player who ended the
## previous round holding the -6 amethyst (`next_start_seat`). If the -6 ended up in the common zone or the discard,
## nobody holds it and the same player starts again.
##
## The coordinator owns turn order, validation and the public record; the state lives in models:
## `players[seat]` (GemMarketPlayer: card, amethyst takes, score) and `table` (GemMarketTable: the common zone and
## the discard). `holdings`, `common`, `discard`, `bomb_takes`, `scores`, `last_gains` and `last_card_points`
## are read-only copies of them for the screen, the bots and the tests: change state through the models.
##
## SECRETS. Which card anyone holds is private, but who swapped with whom is public (`swap_log`). The host
## runs the rules and sees everything; every other peer gets only the events it may see
## (`events_for_player`) and keeps a copy that knows only its own player's card. A spectator or a replay sees
## everything, as in the other hidden-information games.
##
## The deal is random and secret, so it must not come from the match seed (every peer has that, and would deal
## the same cards). It comes from the `deal_seed` in the host's `next_round` command, which is recorded for
## replays but never sent to a guest (event sync sends guests events, not commands).
##
## Commands:  {"type": "next_round", "deal_seed": int}       deals the first (or next) round; the host only
##            {"type": "swap", "zone": "player", "index": seat}   swap with a player
##            {"type": "swap", "zone": "common", "index": 0..2}   swap with a common-zone card (not while holding an amethyst)
##            {"type": "swap", "zone": "discard", "index": 0}     swap with the discard (not while holding an amethyst)
##            {"type": "timeout", "serial": turn_serial()}        the player up ran out of time (the host only, turn timer on)
## (There is no passing: a "pass" command is refused, so a replay recorded when passing was allowed stops at its
## first pass. `passed` events are still understood by `_apply`.)
## Events:    round_started, swapped, timed_out, revealed

enum Phase { READY, SWAPPING, ROUND_OVER, MATCH_OVER }

const EV_ROUND_STARTED := &"round_started"
const EV_SWAPPED := &"swapped"
const EV_PASSED := &"passed"
const EV_REVEALED := &"revealed"
# EV_TIMED_OUT ("timed_out") comes from GameLogic (the turn timer every game shares).

## The default number of rounds (the "Rounds" option goes from MIN_ROUNDS to MAX_ROUNDS).
const ROUNDS: int = 3
const MIN_ROUNDS: int = 1
const MAX_ROUNDS: int = 10

var settings: GameSettings = GameSettings.create(settings_schema())
## -1: this copy may know everything (the host, hot-seat, replays, tests). SPECTATOR_ID: also everything.
## A seat (>= 0): only that player's own card.
var viewer_id: int = -1

var player_count: int = 9
var round_number: int = 0
var phase: Phase = Phase.READY
var players: Array[GemMarketPlayer] = []
var table: GemMarketTable = GemMarketTable.new()
## The seat that acts at each step of the round (a snake: 0..8 then 8..0).
var draft_order: Array[int] = []
var turn_index: int = 0
## What happened this round, in public: {"actor", "zone": "player" | "common" | "discard" | "timeout", "index"}
## ("pass" in rounds recorded when passing was allowed).
var swap_log: Array = []
## One entry per finished round: {"round": n, "gains": [points per seat]}.
var history: Array = []
var winner_ids: Array[int] = []
## Who starts the next round: the seat that held the -6 amethyst at the last reveal (the starter again when
## nobody did). Seat 0 before the first reveal.
var next_start_seat: int = 0

# Read-only copies of the models' state (a card is UNKNOWN where this copy may not see it).
var holdings: Array[int]:
	get: return _collect(func(player: GemMarketPlayer) -> int: return player.card)
var common: Array[int]:
	get: return table.common.duplicate()
var discard: int:
	get: return table.discard
var bomb_takes: Array[int]:
	get: return _collect(func(player: GemMarketPlayer) -> int: return player.bomb_takes)
var scores: Array[int]:
	get: return _collect(func(player: GemMarketPlayer) -> int: return player.score)
## What each seat earned in the round that just ended (zeros before the first reveal).
var last_gains: Array[int]:
	get: return _collect(func(player: GemMarketPlayer) -> int: return player.round_gain)
## What each seat's card alone was worth in the round that just ended (without amethyst bonuses).
var last_card_points: Array[int]:
	get: return _collect(func(player: GemMarketPlayer) -> int: return player.round_card_points)


static func settings_schema() -> SettingsSchema:
	# Player 1 starts round 1, then whoever held the -6 amethyst starts each round (not an option).
	return SettingsSchema.new() \
		.add_int(&"rounds", "Rounds", MIN_ROUNDS, MAX_ROUNDS, ROUNDS, "How many rounds the match lasts. Most points after the last round wins.") \
		.add_bool(&"cursed", "Cursed mode", false, "The discard becomes the cursed zone: at the reveal, a card of the same gem as the cursed card scores minus its number (a cursed amethyst's negative turns positive).") \
		.add_turn_timer(60)


## Seconds each turn may take, or 0 for no timer.
func turn_seconds() -> int:
	return settings.turn_seconds()


## Names the turn being played (changes with every turn and round): a timeout must name it, so a late one (the
## player moved just as the time ran out) changes nothing.
func turn_serial() -> int:
	return round_number * 1000 + turn_index


## The turn on the clock (GameLogic): the turn being played while swapping, otherwise nobody.
func turn_clock_serial() -> int:
	return turn_serial() if phase == Phase.SWAPPING else -1


## How many rounds this match lasts.
func total_rounds() -> int:
	return clampi(int(settings.values.get(&"rounds", ROUNDS)), MIN_ROUNDS, MAX_ROUNDS)   # older saves lack it: 3


## How many cards are in the deck right now (face down, out of play): all of them before the first deal, then
## whatever a round's deal leaves over (none with the original 13 cards).
func cards_in_deck() -> int:
	if phase == Phase.READY:
		return GemMarketCards.card_count()
	return GemMarketCards.cards_left_over(player_count)


## True in cursed mode: the discard is the cursed zone.
func is_cursed_mode() -> bool:
	return bool(settings.values.get(&"cursed", false))


## The card that curses at the reveal (the discard in cursed mode), or UNKNOWN when nothing does.
func cursed_card() -> int:
	return table.discard if is_cursed_mode() else GemMarketCards.UNKNOWN


func set_viewer(player_id: int) -> void:
	viewer_id = player_id


## The seat order of one round: `first` first, then round the table, then back again.
static func snake_order(count: int, first: int = 0) -> Array[int]:
	var forward: Array[int] = []
	for step in count:
		forward.append(posmod(first + step, count))
	var order: Array[int] = forward.duplicate()
	var backward := forward.duplicate()
	backward.reverse()
	order.append_array(backward)
	return order


# --- Starting ---------------------------------------------------------------------------------

func start_match(new_settings: GameSettings, _match_seed: int) -> Array:
	settings = new_settings.copy()
	sequence = 0
	player_count = settings.player_count
	round_number = 0
	phase = Phase.READY
	players = []
	for seat in player_count:
		players.append(GemMarketPlayer.new())
	table = GemMarketTable.new()
	draft_order = []
	turn_index = 0
	swap_log = []
	history = []
	winner_ids = []
	next_start_seat = 0
	return []


# --- Queries ----------------------------------------------------------------------------------

## The first lap of this round's snake (the round's starter, then round the table); before the deal, the lap the
## next round will use (see GameLogic.play_order).
func play_order() -> Array[int]:
	if draft_order.size() >= player_count:
		return draft_order.slice(0, player_count)
	return snake_order(player_count, next_start_seat).slice(0, player_count)


## The seat that acts now, or -1.
func current_player_id() -> int:
	if phase != Phase.SWAPPING or turn_index >= draft_order.size():
		return -1
	return draft_order[turn_index]


func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


## The card a seat holds, or UNKNOWN where this copy may not see it.
func card_of(seat: int) -> int:
	return players[seat].card


func turns_left(seat: int) -> int:
	var left := 0
	for step in range(turn_index, draft_order.size()):
		if draft_order[step] == seat:
			left += 1
	return left


## True when this seat holds an amethyst (as far as this copy of the game knows): it may only swap with another player.
func must_swap_with_player(seat: int) -> bool:
	return seat >= 0 and seat < players.size() and GemMarketCards.is_bomb(players[seat].card)


func is_revealed() -> bool:
	return phase == Phase.ROUND_OVER or phase == Phase.MATCH_OVER


# --- Commands ---------------------------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	match String(command.get("type", "")):
		"next_round":
			if phase != Phase.READY and phase != Phase.ROUND_OVER:
				return "The round isn't over."
			if typeof(command.get("deal_seed")) != TYPE_INT:
				return "Malformed deal."
			# Only the host deals: a guest must never be able to start (or learn) a deal.
			return "" if actor_id == -1 or actor_id == 0 else "Only the host deals the cards."
		"timeout":
			if phase != Phase.SWAPPING and (actor_id == -1 or actor_id == 0):
				return "Nobody is swapping right now."
			return check_timeout(command, actor_id)
		"pass":
			var pass_problem := _check_turn(actor_id)
			return pass_problem if pass_problem != "" else "There is no passing: swap with a player, a common card or the discard."
		"swap":
			var problem := _check_turn(actor_id)
			if problem != "":
				return problem
			var zone := String(command.get("zone", "")) if typeof(command.get("zone")) in [TYPE_STRING, TYPE_STRING_NAME] else ""
			if typeof(command.get("index")) != TYPE_INT:
				return "Choose who to swap with."
			var index: int = command["index"]
			match zone:
				"player":
					if index < 0 or index >= player_count:
						return "There is no such player."
					if index == current_player_id():
						return "You can't swap with yourself."
				"common":
					if index < 0 or index >= GemMarketTable.COMMON_SLOTS:
						return "There is no such common card."
					if must_swap_with_player(current_player_id()):
						return "You hold an amethyst: you must swap it with another player."
				"discard":
					if index != 0:
						return "There is only one discard."
					if must_swap_with_player(current_player_id()):
						return "You hold an amethyst: you must swap it with another player."
				_:
					return "Choose who to swap with."
			return ""
		_:
			return "Unknown command."


func _check_turn(actor_id: int) -> String:
	if phase != Phase.SWAPPING:
		return "Nobody is swapping right now."
	if actor_id != -1 and actor_id != current_player_id():
		return "It isn't your turn."
	return ""


func execute(command: Dictionary) -> Array:
	sequence += 1
	match String(command["type"]):
		"next_round":
			var dealt := GemMarketCards.deal_from_seed(int(command["deal_seed"]), player_count)
			var next_number := round_number + 1
			var first := 0 if next_number == 1 else next_start_seat
			return [_emit({
				"type": EV_ROUND_STARTED, "round_number": next_number,
				"order": snake_order(player_count, first),
				"holdings": dealt["holdings"], "common": dealt["common"], "discard": dealt["discard"],
			})]
		"timeout":
			var timed_out: Array = [_emit({"type": EV_TIMED_OUT, "player_id": current_player_id()})]
			timed_out.append_array(_finish_if_done())
			return timed_out
		"pass":
			var events: Array = [_emit({"type": EV_PASSED, "player_id": current_player_id()})]
			events.append_array(_finish_if_done())
			return events
		_:
			return _do_swap(String(command["zone"]), int(command["index"]))


func _do_swap(zone: String, index: int) -> Array:
	var actor := current_player_id()
	var mine := card_of(actor)
	var theirs: int = card_of(index) if zone == "player" else (table.common[index] if zone == "common" else table.discard)
	var bonus := zone == "player" and GemMarketCards.kind_of(theirs) == GemMarketCards.AMETHYST
	var events: Array = [_emit({
		"type": EV_SWAPPED, "player_id": actor, "zone": zone, "index": index,
		"actor_got": theirs,    # the card the actor now holds (only the actor may see it)
		"other_got": mine,      # the card now in the other place (the actor and, for a player, that player may see it)
		"bonus": bonus,
	})]
	events.append_array(_finish_if_done())
	return events


## After a turn: if that was the last one, count the round.
func _finish_if_done() -> Array:
	if turn_index < draft_order.size():
		return []
	var card_points_now: Array[int] = []
	var gains: Array[int] = []
	var new_scores: Array[int] = []
	for player in players:
		card_points_now.append(GemMarketCards.card_points(player.card, table.common, cursed_card()))
		gains.append(player.gain_with(table.common, cursed_card()))
		new_scores.append(player.score + gains[-1])
	var final := round_number >= total_rounds()
	var winners: Array[int] = []
	if final:
		var best: int = new_scores.max()
		for seat in player_count:
			if new_scores[seat] == best:
				winners.append(seat)
	return [_emit({
		"type": EV_REVEALED, "round_number": round_number,
		"holdings": holdings, "common": common, "discard": discard,
		"bomb_takes": bomb_takes, "card_points": card_points_now, "gains": gains,
		"scores": new_scores, "final": final, "winner_ids": winners,
	})]


# --- Applying events (on the host and on every other copy alike) ------------------------------

func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			phase = Phase.SWAPPING
			draft_order = _ints(event["order"])
			turn_index = 0
			swap_log = []
			for seat in player_count:
				players[seat].start_round(int(event["holdings"][seat]))
			table.deal(event["common"], int(event["discard"]))
		EV_SWAPPED:
			var actor := int(event["player_id"])
			var index := int(event["index"])
			players[actor].take(int(event["actor_got"]), bool(event["bonus"]))
			match String(event["zone"]):
				"player":
					players[index].card = int(event["other_got"])
				"common":
					table.put(index, int(event["other_got"]))
				_:
					table.put_discard(int(event["other_got"]))
			swap_log.append({"actor": actor, "zone": String(event["zone"]), "index": index})
			turn_index += 1
		EV_PASSED:
			swap_log.append({"actor": int(event["player_id"]), "zone": "pass", "index": -1})
			turn_index += 1
		EV_TIMED_OUT:   # out of time: no swap, the card stays where it is
			swap_log.append({"actor": int(event["player_id"]), "zone": "timeout", "index": -1})
			turn_index += 1
		EV_REVEALED:
			for seat in player_count:
				var player := players[seat]
				player.card = int(event["holdings"][seat])
				player.bomb_takes = int(event["bomb_takes"][seat])
				player.settle(int(event["card_points"][seat]), int(event["gains"][seat]), int(event["scores"][seat]))
			table.deal(event["common"], int(event["discard"]))
			history.append({"round": round_number, "gains": last_gains})
			winner_ids = _ints(event["winner_ids"])
			# The holder of the -6 amethyst starts the next round (nobody holds it when it is in the common zone
			# or the discard: then the same player starts again).
			var started_by: int = draft_order[0] if not draft_order.is_empty() else 0
			next_start_seat = started_by
			for seat in player_count:
				if int(event["holdings"][seat]) == GemMarketCards.BOMB_MINUS_6:
					next_start_seat = seat
			phase = Phase.MATCH_OVER if bool(event["final"]) else Phase.ROUND_OVER
	_scrub()


## A copy limited to one player forgets anything that isn't theirs while cards are face down, whatever
## it was told, so a copy can never be a leak even if an event carried too much.
func _scrub() -> void:
	if viewer_id < 0 or phase != Phase.SWAPPING:
		return
	for seat in players.size():
		if seat != viewer_id:
			players[seat].forget()
	table.forget()


# --- What each player may be told -------------------------------------------------------------

## Event sync: the host runs the rules and sends every other peer only the events it may see. (With
## command sync the host would forward the commands themselves, `deal_seed` included, and every peer would
## deal the same secret cards.)
func uses_event_sync() -> bool:
	return true


func events_for_player(events: Array, player_id: int) -> Array:
	if player_id < 0:   # hot-seat, a spectator or a replay sees everything
		return events
	var allowed: Array = []
	for event in events:
		var copy: Dictionary = (event as Dictionary).duplicate(true)
		match StringName(copy["type"]):
			EV_ROUND_STARTED:
				var mine: int = int(copy["holdings"][player_id])
				copy["holdings"] = _filled(copy["holdings"].size(), GemMarketCards.UNKNOWN)
				copy["holdings"][player_id] = mine
				copy["common"] = _filled(GemMarketTable.COMMON_SLOTS, GemMarketCards.UNKNOWN)
				copy["discard"] = GemMarketCards.UNKNOWN
			EV_SWAPPED:
				var actor := int(copy["player_id"])
				var other_seat := int(copy["index"]) if String(copy["zone"]) == "player" else -1
				if player_id != actor:
					copy["actor_got"] = GemMarketCards.UNKNOWN
					copy["bonus"] = false
				if player_id != actor and player_id != other_seat:
					copy["other_got"] = GemMarketCards.UNKNOWN
		allowed.append(copy)
	return allowed


func apply_events(events: Array) -> void:
	for event in events:
		_apply(event)
	sequence += 1


## A snapshot for one player: while cards are face down, only their own card and public information.
func snapshot_for_player(player_id: int) -> Dictionary:
	var data := to_dict()
	if player_id < 0 or phase != Phase.SWAPPING:
		return data
	for seat in player_count:
		if seat != player_id:
			var player_data: Dictionary = data["players"][seat]
			player_data["card"] = GemMarketCards.UNKNOWN
			player_data["bomb_takes"] = 0
	data["table"] = GemMarketTable.new().to_dict()   # a new table is all UNKNOWN
	return data


# --- Snapshots --------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var player_data: Array = []
	for player in players:
		player_data.append(player.to_dict())
	return {
		"settings": settings.to_dict(),
		"player_count": player_count,
		"round_number": round_number,
		"phase": int(phase),
		"players": player_data,
		"table": table.to_dict(),
		"draft_order": draft_order.duplicate(),
		"turn_index": turn_index,
		"swap_log": swap_log.duplicate(true),
		"history": history.duplicate(true),
		"winner_ids": winner_ids.duplicate(),
		"next_start_seat": next_start_seat,
		"sequence": sequence,
	}


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	player_count = int(data["player_count"])
	round_number = int(data["round_number"])
	phase = int(data["phase"]) as Phase
	players = []
	for entry in data["players"]:
		players.append(GemMarketPlayer.from_dict(entry))
	table = GemMarketTable.from_dict(data["table"])
	draft_order = _ints(data["draft_order"])
	turn_index = int(data["turn_index"])
	swap_log = []
	for entry in data["swap_log"]:
		swap_log.append({"actor": int(entry["actor"]), "zone": String(entry["zone"]), "index": int(entry["index"])})
	history = []
	for entry in data["history"]:
		history.append({"round": int(entry["round"]), "gains": _ints(entry["gains"])})
	winner_ids = _ints(data["winner_ids"])
	next_start_seat = int(data.get("next_start_seat", 0))
	sequence = int(data["sequence"])


# --- Small helpers ----------------------------------------------------------------------------

## One int per player, read with `pick` (a Callable taking a GemMarketPlayer).
func _collect(pick: Callable) -> Array[int]:
	var result: Array[int] = []
	for player in players:
		result.append(int(pick.call(player)))
	return result


static func _filled(count: int, value: int) -> Array[int]:
	var result: Array[int] = []
	result.resize(count)
	result.fill(value)
	return result


static func _ints(values: Array) -> Array[int]:
	var result: Array[int] = []
	for value in values:
		result.append(int(value))
	return result
