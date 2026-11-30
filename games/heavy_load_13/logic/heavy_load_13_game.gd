class_name HeavyLoad13Game
extends GameLogic
## The rules of Heavy 13. No UI, no networking.
##
## 3 to 7 players share three scales (red, blue, green). Each round every player
## secretly picks one number card (0-6) and one chip (red, blue, green or
## rainbow). A set is 7 cards and 7 chips (2 red, 2 blue, 2 green, 1 rainbow), one of each
## per round, and it refills after round 7. All picks are revealed, then cubes are placed in turn order: rainbow
## coins first, then highest number first; ties go to whoever is nearest the
## starting token, clockwise (increasing seat number). A cube weighs what its card
## says and goes on the scale matching the coin (rainbow: the player's choice).
## If a scale reaches 13 or more, the player who just placed takes every OTHER
## cube from it (their cube stays) and gets one penalty point per cube taken.
## A player may pass and place at the end of the round; passes form a stack, so
## the LAST player to pass places first among the passers.
## 14 rounds; everyone gets a fresh set of cards and coins after round 7.
## Highest score (penalties are negative, so closest to zero) wins.
## The starting token goes to the last player to receive penalty points (before any penalty it
## just moves one seat per round). Ranking ties: whoever received penalty points most recently ranks lower.
##
## Commands:
##   {"type": "pick", "player": p, "card": 0..6, "coin": "red|blue|green|rainbow"}
##   {"type": "place", "player": p, "scale": "red|blue|green"}   (scale needed for rainbow only)
##   {"type": "pass", "player": p}
##   {"type": "next_round"}
##   {"type": "timeout", "serial": turn_clock_serial(), "player": p (optional)}   the host's turn timer ran out
##       (option "Turn timer"). Picking: everyone not locked in yet gets a random card and chip (the clock restarts
##       whenever someone locks in; a shared device, where they pick one after another, names the one "player"
##       picking, and only they get a random pick). Placing: the player up places their cube without passing (a
##       rainbow chip goes on the lightest scale).
##
## STATE. `players[seat]` (HeavyLoadPlayer) and `scale_models[color]` (HeavyLoadScale) are the
## source of truth. This coordinator owns the round: phase, token, turn order, the pass stack,
## history and the events. `hands`, `coins`, `locked`, `picks`, `scores` and `scales` are
## read-only projections of the models; change state through a model (via an event).
##
## SECRETS. Until the last player locks in, nobody may know anyone else's pick.
## A copy made with set_viewer(p) only ever receives events with the others'
## picks removed (events_for_player). Everything else is public, including the
## cards and coins each player has left (they can be worked out from play anyway).
## A spectator (GameController.SPECTATOR_ID) isn't in the match, so it is sent every pick
## as it is locked in and sees them all.

enum Phase { PICKING, PLACING, ROUND_OVER, MATCH_OVER }

const LIMIT: int = 13
const TOTAL_ROUNDS: int = 14
const ROUNDS_PER_SET: int = 7
const CARD_COUNT: int = 7
const COINS_PER_KIND: int = 2
## Each player gets exactly one rainbow chip per set: 2 red + 2 blue + 2 green + 1 rainbow = 7 chips for 7 rounds.
const RAINBOW_COINS: int = 1
const RAINBOW := "rainbow"
const SCALES: Array[String] = ["red", "blue", "green"]
const COIN_KINDS: Array[String] = ["red", "blue", "green", "rainbow"]
const NO_CARD: int = HeavyLoadPlayer.NO_CARD
## Room for the place in a round's order of play when stamping a penalty with its round.
const STAMP_STRIDE: int = 100

const EV_ROUND_STARTED := &"round_started"
const EV_PICK_LOCKED := &"pick_locked"
const EV_REVEALED := &"revealed"
const EV_PASSED := &"passed"
const EV_PLACED := &"placed"
const EV_COLLAPSED := &"collapsed"
const EV_ROUND_ENDED := &"round_ended"
const EV_MATCH_ENDED := &"match_ended"

var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var viewer_id: int = -1

var player_count: int = 3
var phase: Phase = Phase.PICKING
var round_number: int = 0
var token: int = 0

var players: Array[HeavyLoadPlayer] = []
var scale_models: Dictionary = {}   # color -> HeavyLoadScale
## Players still to place, in order; and the pass stack (the back places next).
var queue: Array = []
var passed: Array = []
## The full turn order of the current round as revealed (never shrinks while placing). The UI uses
## it to line the player row up in turn order; empty until the reveal.
var reveal_order: Array = []
## This round's placements: {"player", "scale", "weight", "taken"}.
var plays: Array = []
## One entry per finished round: {"round", "token", "picks", "plays"}.
var history: Array = []
var winner_ids: Array = []
var next_cube_id: int = 1

## Read-only projections of the models, in the shape the screen and tests read.
var hands: Array:
	get: return players.map(func(player: HeavyLoadPlayer) -> Array: return player.hand.duplicate())
var coins: Array:
	get: return players.map(func(player: HeavyLoadPlayer) -> Dictionary: return player.coins.duplicate())
var locked: Array:
	get: return players.map(func(player: HeavyLoadPlayer) -> bool: return player.locked)
var picks: Array:
	get: return players.map(func(player: HeavyLoadPlayer) -> Dictionary: return player.pick.duplicate())
var scores: Array:
	get: return players.map(func(player: HeavyLoadPlayer) -> int: return player.score)
## scale -> Array of cubes {"id", "weight", "owner"}
var scales: Dictionary:
	get:
		var result := {}
		for color in SCALES:
			result[color] = scale_models[color].cubes.duplicate(true)
		return result


static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.add_bool(&"random_token", "Random starting token", false, "When off, Player 1 holds the token in round 1. It moves to the next player every round.") \
		.add_bool(&"clear_each_round", "Clear scales each round", false, "Variant: empty all three scales (no penalty) at the start of every round.") \
		.add_turn_timer(30)


func set_viewer(player_id: int) -> void:
	viewer_id = player_id


# --- Starting ---------------------------------------------------------------------

func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	rng.seed = match_seed
	sequence = 0
	player_count = settings.player_count
	phase = Phase.PICKING
	round_number = 0
	history = []
	winner_ids = []
	next_cube_id = 1
	_build_models()
	_deal_all()
	var first := rng.randi() % player_count if settings.get_bool(&"random_token") else 0
	return [_emit({"type": EV_ROUND_STARTED, "round_number": 1, "token": first, "new_set": false})]


func _build_models() -> void:
	players = []
	for seat in player_count:
		players.append(HeavyLoadPlayer.new())
	scale_models = {}
	for color in SCALES:
		scale_models[color] = HeavyLoadScale.new(color)


func _deal_all() -> void:
	var purse := {}
	for kind in COIN_KINDS:
		purse[kind] = RAINBOW_COINS if kind == RAINBOW else COINS_PER_KIND
	for player in players:
		player.deal(CARD_COUNT, purse)


# --- Queries ------------------------------------------------------------------------

func scale_total(scale: String) -> int:
	return scale_models[scale].total()


## The player who must act now, or -1.
## The placing order while cubes are being placed (and until the next round begins), otherwise seat order
## (see GameLogic.play_order).
func play_order() -> Array[int]:
	var order: Array[int] = []
	if (phase == Phase.PLACING or phase == Phase.ROUND_OVER) and reveal_order.size() == player_count:
		order.assign(reveal_order)
	return order


func current_actor() -> int:
	if phase != Phase.PLACING:
		return -1
	if not queue.is_empty():
		return int(queue[0])
	if not passed.is_empty():
		return int(passed.back())
	return -1


func card_of(player_id: int) -> int:
	return players[player_id].card()


func coin_of(player_id: int) -> String:
	return players[player_id].coin()


## The player who most recently received penalty points (in the latest collapse of the latest round
## that had one), or -1 if nobody has been penalized yet. Worked out from the history, so it needs no
## state of its own and every copy of the game agrees.
func last_penalized() -> int:
	var stamps := penalty_stamps()
	var best := -1
	for seat in player_count:
		if stamps[seat] >= 0 and (best == -1 or stamps[seat] > stamps[best]):
			best = seat
	return best


## Who holds the starting token next round: the last player to receive penalty points; until
## someone has, the token just moves one seat clockwise.
func next_token() -> int:
	var holder := last_penalized()
	return holder if holder >= 0 else (token + 1) % player_count


## Per seat: when they last received penalty points, as a number that grows with time (round number
## and place in that round's order of play), or -1 if never. `up_to_round` ignores later rounds,
## so the standings from before a round can be rebuilt (-1 = all finished rounds, 0 = none).
func penalty_stamps(up_to_round: int = -1) -> Array[int]:
	var stamps: Array[int] = []
	stamps.resize(player_count)
	stamps.fill(-1)
	for entry in history:
		if up_to_round >= 0 and int(entry["round"]) > up_to_round:
			continue
		var plays_in_round: Array = entry["plays"]
		for index in plays_in_round.size():
			if int(plays_in_round[index]["taken"]) > 0:
				stamps[int(plays_in_round[index]["player"])] = int(entry["round"]) * STAMP_STRIDE + index
	return stamps


func legal_scales(player_id: int) -> Array[String]:
	var result: Array[String] = []
	var coin := coin_of(player_id)
	if coin == RAINBOW:
		result.assign(SCALES)
	elif coin != "":
		result.append(coin)
	return result


## Only the very last stage (everyone left has passed) can't pass again.
func can_pass(player_id: int) -> bool:
	return phase == Phase.PLACING and not queue.is_empty() and int(queue[0]) == player_id


## What placing `weight` on `scale` would do: {"total", "collapses", "takes"}.
func preview(scale: String, weight: int) -> Dictionary:
	var total := scale_total(scale) + weight
	var collapses := total >= LIMIT
	return {"total": total, "collapses": collapses, "takes": scale_models[scale].size() if collapses else 0}


## Turn order from a set of picks: rainbow coins first, then highest number first;
## ties by clockwise distance from the token.
static func compute_order(pick_list: Array, token_holder: int, count: int) -> Array:
	var ids: Array = range(count)
	ids.sort_custom(func(a: int, b: int) -> bool:
		var rainbow_a: bool = String(pick_list[a]["coin"]) == RAINBOW
		var rainbow_b: bool = String(pick_list[b]["coin"]) == RAINBOW
		if rainbow_a != rainbow_b:
			return rainbow_a
		var card_a: int = int(pick_list[a]["card"])
		var card_b: int = int(pick_list[b]["card"])
		if card_a != card_b:
			return card_a > card_b
		return posmod(a - token_holder, count) < posmod(b - token_holder, count))
	return ids


# --- Turn timer (GameLogic) --------------------------------------------------------------

func turn_seconds() -> int:
	return settings.turn_seconds()


## Every command starts a fresh clock: while picking, each lock-in restarts it (on a shared device the players pick
## one after another, each with their own time); while placing, each cube has its own.
func turn_clock_serial() -> int:
	return sequence if phase == Phase.PICKING or phase == Phase.PLACING else -1


## The lightest scale (the first of SCALES on a tie): where a timed-out rainbow cube goes.
func lightest_scale() -> String:
	var best := SCALES[0]
	for color in SCALES:
		if scale_total(color) < scale_total(best):
			best = color
	return best


## Out of time (the host's rules only, which see every hand). Random picks come from the match's rng, so a
## replay picks the same.
func _do_timeout(command: Dictionary) -> Array:
	if phase == Phase.PICKING:
		var late: Array = []
		for seat in player_count:
			if not players[seat].locked and (not command.has("player") or int(command["player"]) == seat):
				late.append(seat)
		var events: Array = [timed_out_event(late, "A random card and chip were picked.")]
		for seat in late:
			var player := players[seat]
			var chips: Array = []
			for kind in COIN_KINDS:
				if player.has_coin(kind):
					chips.append(kind)
			var card: int = int(player.hand[rng.randi_range(0, player.hand.size() - 1)])
			events.append_array(_do_pick(seat, card, String(chips[rng.randi_range(0, chips.size() - 1)])))
		return events
	var actor := current_actor()
	var events: Array = [timed_out_event([actor], "Their cube was placed for them.")]
	events.append_array(_do_place(actor, lightest_scale()))
	return events


# --- Commands --------------------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	var kind := String(command.get("type", ""))
	if kind == TIMEOUT:
		var named: Variant = command.get("player")
		if named != null and (not (named is int) or named < 0 or named >= player_count or phase != Phase.PICKING \
				or players[named].locked):
			return "That player isn't picking."
		return check_timeout(command, actor_id)
	if kind == "next_round":
		return "" if phase == Phase.ROUND_OVER else "The round isn't over."
	if kind != "pick" and kind != "place" and kind != "pass":
		return "Unknown command."
	var player: Variant = command.get("player")
	if not (player is int) or player < 0 or player >= player_count:
		return "Malformed command."
	if actor_id != -1 and actor_id != player:
		return "That isn't you."
	match kind:
		"pick":
			if phase != Phase.PICKING:
				return "Not picking right now."
			if players[player].locked:
				return "You already locked in."
			var card: Variant = command.get("card")
			var coin: Variant = command.get("coin")
			if not (card is int) or not (typeof(coin) == TYPE_STRING or typeof(coin) == TYPE_STRING_NAME):
				return "Malformed pick."
			if not players[player].has_card(card):
				return "You don't have that card."
			if not COIN_KINDS.has(String(coin)) or not players[player].has_coin(String(coin)):
				return "You don't have that coin."
		"place":
			if phase != Phase.PLACING:
				return "Not placing right now."
			if current_actor() != player:
				return "It isn't your turn."
			var chosen := String(command.get("scale", ""))
			if coin_of(player) == RAINBOW:
				if not SCALES.has(chosen):
					return "Pick a scale for your rainbow coin."
			elif chosen != "" and chosen != coin_of(player):
				return "Your coin only fits the %s scale." % coin_of(player)
		"pass":
			if not can_pass(player):
				return "You can't pass now."
	return ""


func execute(command: Dictionary) -> Array:
	var events: Array = []
	match String(command.get("type", "")):
		"pick":
			events = _do_pick(int(command["player"]), int(command["card"]), String(command["coin"]))
		"place":
			events = _do_place(int(command["player"]), String(command.get("scale", "")))
		"pass":
			events.append(_emit({"type": EV_PASSED, "player_id": int(command["player"])}))
		TIMEOUT:
			events = _do_timeout(command)
		"next_round":
			events.append(_emit({
				"type": EV_ROUND_STARTED,
				"round_number": round_number + 1,
				"token": next_token(),
				"new_set": round_number % ROUNDS_PER_SET == 0,
			}))
	sequence += 1
	return events


func _do_pick(player: int, card: int, coin: String) -> Array:
	var events: Array = [_emit({"type": EV_PICK_LOCKED, "player_id": player, "card": card, "coin": coin})]
	if players.any(func(player: HeavyLoadPlayer) -> bool: return not player.locked):
		return events
	events.append(_emit({
		"type": EV_REVEALED,
		"picks": picks,
		"order": compute_order(picks, token, player_count),
	}))
	return events


func _do_place(player: int, scale_choice: String) -> Array:
	var coin := coin_of(player)
	var scale := scale_choice if coin == RAINBOW else coin
	var weight := card_of(player)
	var before: Array = scale_models[scale].cubes.duplicate(true)
	var cube_id := next_cube_id
	var events: Array = [_emit({
		"type": EV_PLACED, "player_id": player, "scale": scale, "weight": weight,
		"cube_id": cube_id, "total": scale_total(scale) + weight,
	})]
	if int(events[0]["total"]) >= LIMIT and not before.is_empty():
		events.append(_emit({
			"type": EV_COLLAPSED, "player_id": player, "scale": scale,
			"kept_id": cube_id, "taken": before,
		}))
	if current_actor() == -1:
		events.append(_emit({"type": EV_ROUND_ENDED, "round_number": round_number}))
		if round_number >= TOTAL_ROUNDS:
			var best: int = scores.max()
			var winners: Array = []
			for id in player_count:
				if players[id].score == best:
					winners.append(id)
			events.append(_emit({"type": EV_MATCH_ENDED, "winner_ids": winners}))
	return events


## Every change goes through here, on the host and on every other copy alike.
func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			token = int(event["token"])
			if bool(event["new_set"]):
				_deal_all()
			if settings.get_bool(&"clear_each_round"):
				for scale in scale_models.values():
					scale.clear()
			for player in players:
				player.start_round()
			queue = []
			passed = []
			reveal_order = []
			plays = []
			phase = Phase.PICKING
		EV_PICK_LOCKED:
			players[int(event["player_id"])].lock(int(event["card"]), String(event["coin"]))
		EV_REVEALED:
			for seat in player_count:
				players[seat].reveal(event["picks"][seat])
			queue = Array(event["order"]).map(func(id): return int(id))
			reveal_order = queue.duplicate()
			passed = []
			plays = []
			phase = Phase.PLACING
		EV_PASSED:
			var player := int(event["player_id"])
			queue.erase(player)
			passed.append(player)
		EV_PLACED:
			var player := int(event["player_id"])
			if not queue.is_empty():
				queue.pop_front()
			else:
				passed.pop_back()
			var cube := {"id": int(event["cube_id"]), "weight": int(event["weight"]), "owner": player}
			scale_models[String(event["scale"])].add(cube)
			next_cube_id = maxi(next_cube_id, cube["id"] + 1)
			plays.append({"player": player, "scale": String(event["scale"]), "weight": cube["weight"], "taken": 0})
		EV_COLLAPSED:
			var count: int = event["taken"].size()
			scale_models[String(event["scale"])].collapse(int(event["kept_id"]))
			players[int(event["player_id"])].penalize(count)
			plays[plays.size() - 1]["taken"] = count
		EV_ROUND_ENDED:
			history.append({"round": round_number, "token": token, "picks": picks, "plays": plays.duplicate(true)})
			phase = Phase.ROUND_OVER
		EV_MATCH_ENDED:
			winner_ids = Array(event["winner_ids"]).map(func(id): return int(id))
			phase = Phase.MATCH_OVER


# --- Hidden information -------------------------------------------------------------------

func uses_event_sync() -> bool:
	return true


## Other players' picks are removed until the reveal. A spectator gets every pick.
func events_for_player(events: Array, player_id: int) -> Array:
	if player_id == GameController.SPECTATOR_ID:
		return events.duplicate(true)
	var result: Array = []
	for event in events:
		var copy: Dictionary = event.duplicate()
		if StringName(copy["type"]) == EV_PICK_LOCKED and int(copy["player_id"]) != player_id:
			copy["card"] = NO_CARD
			copy["coin"] = ""
		result.append(copy)
	return result


func apply_events(events: Array) -> void:
	for event in events:
		_apply(event)
	sequence += 1


# --- Snapshots --------------------------------------------------------------------------------

func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


func to_dict() -> Dictionary:
	var scale_data := {}
	for color in SCALES:
		scale_data[color] = scale_models[color].to_dict()
	return {
		"settings": settings.to_dict(),
		"viewer_id": viewer_id,
		"player_count": player_count,
		"phase": int(phase),
		"round_number": round_number,
		"token": token,
		"players": players.map(func(player: HeavyLoadPlayer) -> Dictionary: return player.to_dict()),
		"scales": scale_data,
		"queue": queue.duplicate(),
		"passed": passed.duplicate(),
		"reveal_order": reveal_order.duplicate(),
		"plays": plays.duplicate(true),
		"history": history.duplicate(true),
		"winner_ids": winner_ids.duplicate(),
		"next_cube_id": next_cube_id,
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"sequence": sequence,
	}


func snapshot_for_player(player_id: int) -> Dictionary:
	var data := to_dict()
	data["viewer_id"] = player_id
	if player_id == GameController.SPECTATOR_ID:
		return data   # a spectator sees every pick
	if phase == Phase.PICKING:
		for other in player_count:
			if other != player_id:
				data["players"][other]["pick"] = {}
	return data


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	viewer_id = int(data["viewer_id"])
	player_count = int(data["player_count"])
	phase = int(data["phase"]) as Phase
	round_number = int(data["round_number"])
	token = int(data["token"])
	players = []
	for player_data in data["players"]:
		players.append(HeavyLoadPlayer.from_dict(player_data))
	scale_models = {}
	for color in SCALES:
		scale_models[color] = HeavyLoadScale.from_dict(data["scales"][color])
	queue = Array(data["queue"]).map(func(id): return int(id))
	passed = Array(data["passed"]).map(func(id): return int(id))
	reveal_order = Array(data.get("reveal_order", [])).map(func(id): return int(id))
	plays = _fix_plays(data["plays"])
	history = []
	for entry in data["history"]:
		var fixed_picks: Array = []
		for pick in entry["picks"]:
			fixed_picks.append({"card": int(pick["card"]), "coin": String(pick["coin"])})
		history.append({"round": int(entry["round"]), "token": int(entry["token"]), "picks": fixed_picks, "plays": _fix_plays(entry["plays"])})
	winner_ids = Array(data["winner_ids"]).map(func(id): return int(id))
	next_cube_id = int(data["next_cube_id"])
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	sequence = int(data["sequence"])


func _fix_plays(list: Array) -> Array:
	var result: Array = []
	for play in list:
		result.append({"player": int(play["player"]), "scale": String(play["scale"]), "weight": int(play["weight"]), "taken": int(play["taken"])})
	return result
