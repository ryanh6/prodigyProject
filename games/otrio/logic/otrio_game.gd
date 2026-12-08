class_name OtrioGame
extends GameLogic
## The rules of Otrio: tic-tac-toe for up to four, in rings. No UI, no networking.
##
## The board is 3 x 3 and every cell has three slots, one per ring size, so it can hold a small, a medium and a large
## ring at once (OtrioBoard). Each colour has three rings of each size (OtrioPlayer). Players take turns putting one ring
## of their colour, of any size they still have, into a free slot of that size.
##
## Scoring: getting your colour into three cells in a row (a row, a column or a diagonal), WHATEVER the rings' sizes,
## scores a point. The point is scored by the ring that completes the line, so a line counts once per board; one ring
## can complete several lines at once (a point each). Play goes on after a point. When the board is full (or nobody
## has a ring that fits any more), the board is cleared, every supply is refilled and the next round starts with the
## next player.
##
## The match (option "Win by"):
##   points   first to `target_score` points (5) wins; the match ends the moment someone gets there.
##   rounds   a fixed number of boards (`rounds`); the most points after the last one wins (ties share the win).
##
## Players: 2 to 4. With 3 or 4 each plays one colour. With 2, each plays two colours (seat 0 red and blue, seat 1
## green and orange), and the turn goes round the four colours (red, green, blue, orange), so the players alternate.
## A line must be ONE colour, so a two-player's two colours never combine into a line.
##
## Rules I chose where the brief didn't say:
##   * Round 1's first colour comes from the match seed; each later round starts with the next colour round the table,
##     so who starts rotates.
##   * A colour with no ring that fits any free slot is skipped (EV_TURN_SKIPPED). When no colour can play, the board
##     is over even if slots are free (it can only happen with rings of one size left).
##   * Turn timer (the shared option, off by default): out of time, a random legal ring is placed for that player from
##     the match's own random numbers, so replays repeat it.
##
## Commands:
##   {"type": "place", "player": p, "cell": 0..8, "size": 0..2}   the player whose colour is up
##   {"type": "timeout", "serial": turn_clock_serial()}           the host, turn timer on
##   {"type": "next_round"}                                       after a board's round summary
##
## No secrets: every peer runs the same commands (command sync). Every change of state goes through _emit(), so the
## events say exactly what changed.

enum Phase { PLAYING, ROUND_OVER, MATCH_OVER }

const COLOURS := 4
const MODE_POINTS := "points"
const MODE_ROUNDS := "rounds"
const DEFAULT_TARGET := 5
const DEFAULT_ROUNDS := 3
const MIN_ROUNDS := 1
const MAX_ROUNDS := 10

const REASON_FULL := "full"
const REASON_BLOCKED := "blocked"

const EV_ROUND_STARTED := &"round_started"
const EV_TURN_STARTED := &"turn_started"
const EV_PLACED := &"placed"
const EV_TURN_SKIPPED := &"turn_skipped"
const EV_ROUND_ENDED := &"round_ended"
const EV_MATCH_ENDED := &"match_ended"
# EV_TIMED_OUT ("timed_out") comes from GameLogic (the turn timer every game shares).

var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var player_count: int = 4
var phase: Phase = Phase.PLAYING
var round_number: int = 0
var board: OtrioBoard = OtrioBoard.new()
var players: Array[OtrioPlayer] = []
## The colours in play, in turn order (red, green, blue, orange; three players leave orange out).
var colour_order: Array[int] = []
## Where in colour_order this round started, and whose colour is up now.
var first_index: int = 0
var turn_index: int = 0
## Names the turn being played; changes with every turn (GameLogic.turn_clock_serial).
var turn_serial: int = 0
## The last ring put down this round: {"cell", "size", "colour"}, {} at the start of a board.
var last_move: Dictionary = {}
## Why the last board ended (REASON_FULL / REASON_BLOCKED), "" while one is being played.
var round_end_reason: String = ""
var winner_ids: Array = []

var scores: Array[int]:
	get:
		var list: Array[int] = []
		for player in players:
			list.append(player.score)
		return list


static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.section("Match") \
		.add_choice(&"match_mode", "Win by", [
			{"value": MODE_POINTS, "label": "First to a score"}, {"value": MODE_ROUNDS, "label": "Fixed rounds"}], MODE_POINTS,
			"Race to a number of points, or play a set number of boards and see who has the most.") \
		.add_choice(&"target_score", "Points to win", [3, 4, 5, 6, 7, 8, 10], DEFAULT_TARGET,
			"The first player to score this many lines wins at once.", "%d points") \
		.only_when(&"match_mode", MODE_POINTS) \
		.add_int(&"rounds", "Rounds", MIN_ROUNDS, MAX_ROUNDS, DEFAULT_ROUNDS,
			"How many boards are played. Most points after the last one wins. A board ends when it is full.") \
		.only_when(&"match_mode", MODE_ROUNDS) \
		.add_turn_timer(30)


# --- Starting -----------------------------------------------------------------------------------------------------

func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	rng.seed = match_seed
	sequence = 0
	player_count = clampi(settings.player_count, 2, COLOURS)
	colour_order = []
	for colour in (COLOURS if player_count == 2 else player_count):
		colour_order.append(colour)
	players = []
	for seat in player_count:
		players.append(OtrioPlayer.new(seat, colours_of_seat(seat, player_count)))
	board = OtrioBoard.new()
	round_number = 0
	turn_serial = 0
	winner_ids = []
	phase = Phase.PLAYING
	var first := rng.randi() % colour_order.size()
	return _begin_round(first)


## The colours seat `seat` plays: its own, or with two players its own and the one two places on.
static func colours_of_seat(seat: int, count: int) -> Array[int]:
	var list: Array[int] = [seat]
	if count == 2:
		list.append(seat + 2)
	return list


func _begin_round(first: int) -> Array:
	var events: Array = [_emit({"type": EV_ROUND_STARTED, "round_number": round_number + 1, "first_index": first})]
	events.append(_emit({"type": EV_TURN_STARTED, "turn_index": first, "colour": colour_order[first],
		"player_id": owner_of(colour_order[first])}))
	return events


# --- Queries ------------------------------------------------------------------------------------------------------

func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


func match_mode() -> String:
	return String(settings.get_value(&"match_mode"))


func plays_to_points() -> bool:
	return match_mode() != MODE_ROUNDS


func target_score() -> int:
	return settings.get_int(&"target_score")


func total_rounds() -> int:
	return clampi(settings.get_int(&"rounds"), MIN_ROUNDS, MAX_ROUNDS)


## The seat that plays `colour` (-1 for a colour nobody plays).
func owner_of(colour: int) -> int:
	for player in players:
		if player.plays(colour):
			return player.seat
	return -1


## The colour whose turn it is (-1 between boards).
func current_colour() -> int:
	if phase != Phase.PLAYING or colour_order.is_empty():
		return -1
	return colour_order[turn_index]


## The seat whose turn it is (-1 between boards).
func current_player() -> int:
	var colour := current_colour()
	return owner_of(colour) if colour >= 0 else -1


func rings_left(colour: int, size: int) -> int:
	var seat := owner_of(colour)
	return players[seat].rings_left(colour, size) if seat >= 0 else 0


## Every [cell, size] where `colour` may put a ring now (cells in order, small first).
func legal_moves(colour: int) -> Array:
	var moves: Array = []
	if owner_of(colour) < 0:
		return moves
	for cell in OtrioBoard.CELLS:
		for size in OtrioBoard.SIZES:
			if board.is_free(cell, size) and rings_left(colour, size) > 0:
				moves.append([cell, size])
	return moves


func can_play(colour: int) -> bool:
	if owner_of(colour) < 0:
		return false
	for size in OtrioBoard.SIZES:
		if rings_left(colour, size) > 0 and board.free_count(size) > 0:
			return true
	return false


## The sizes `colour` holds that still fit somewhere.
func playable_sizes(colour: int) -> Array[int]:
	var sizes: Array[int] = []
	for size in OtrioBoard.SIZES:
		if rings_left(colour, size) > 0 and board.free_count(size) > 0:
			sizes.append(size)
	return sizes


## The seats left to right in the order they play this round (the PlayerStrip follows it): round the colours from the
## one that started the board.
func play_order() -> Array[int]:
	var order: Array[int] = []
	for step in colour_order.size():
		var seat := owner_of(colour_order[(first_index + step) % colour_order.size()])
		if seat >= 0 and not order.has(seat):
			order.append(seat)
	return order


# --- Turn timer ---------------------------------------------------------------------------------------------------

func turn_seconds() -> int:
	return settings.turn_seconds()


func turn_clock_serial() -> int:
	return turn_serial if phase == Phase.PLAYING else -1


# --- Commands -----------------------------------------------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	match String(command.get("type", "")):
		"next_round":
			return "" if phase == Phase.ROUND_OVER else "The board isn't finished."
		GameLogic.TIMEOUT:
			return check_timeout(command, actor_id)
		"place":
			pass
		_:
			return "Unknown command."
	if phase != Phase.PLAYING:
		return "The board is finished." if phase == Phase.ROUND_OVER else "The match is over."
	var player: Variant = command.get("player")
	if not (player is int) or player < 0 or player >= player_count:
		return "Malformed command."
	if actor_id != -1 and actor_id != player:
		return "That isn't you."
	if player != current_player():
		return "It isn't your turn."
	var cell: Variant = command.get("cell")
	var size: Variant = command.get("size")
	var problem := board.can_place(cell, size)
	if problem != "":
		return problem
	if rings_left(current_colour(), size) <= 0:
		return "You have no rings that size left."
	return ""


func execute(command: Dictionary) -> Array:
	var events: Array = []
	match String(command.get("type", "")):
		"place":
			events.append_array(_place(int(command["cell"]), int(command["size"])))
		GameLogic.TIMEOUT:
			var colour := current_colour()
			var moves := legal_moves(colour)
			events.append(timed_out_event([current_player()], "A ring was placed for them."))
			var move: Array = moves[rng.randi() % moves.size()]   # the turn started only because a move exists
			events.append_array(_place(int(move[0]), int(move[1])))
		"next_round":
			events.append_array(_begin_round((first_index + 1) % colour_order.size()))
	sequence += 1
	return events


## The colour up puts a ring of `size` in `cell`; points for the lines it completes; then the next turn, the end of
## the board, or the end of the match.
func _place(cell: int, size: int) -> Array:
	var colour := current_colour()
	var seat := owner_of(colour)
	var lines := board.lines_completed_by(cell, colour)
	var events: Array = [_emit({
		"type": EV_PLACED, "player_id": seat, "colour": colour, "cell": cell, "size": size,
		"lines": lines, "points": lines.size(),
	})]
	if plays_to_points() and players[seat].score >= target_score():
		events.append(_emit({"type": EV_MATCH_ENDED, "winner_ids": [seat]}))
		return events
	events.append_array(_next_turn())
	return events


## Round the colours from the one that just played to the next that can; none can: the board is over.
func _next_turn() -> Array:
	var events: Array = []
	for step in range(1, colour_order.size() + 1):
		var index := (turn_index + step) % colour_order.size()
		var colour := colour_order[index]
		if can_play(colour):
			events.append(_emit({"type": EV_TURN_STARTED, "turn_index": index, "colour": colour, "player_id": owner_of(colour)}))
			return events
		if step < colour_order.size() and board.free_count() > 0 and _anyone_can_play():
			events.append(_emit({"type": EV_TURN_SKIPPED, "colour": colour, "player_id": owner_of(colour)}))
	events.append_array(_end_round())
	return events


func _anyone_can_play() -> bool:
	return colour_order.any(func(colour: int) -> bool: return can_play(colour))


func _end_round() -> Array:
	var gains: Array = []
	for player in players:
		gains.append(player.round_gain)
	var events: Array = [_emit({
		"type": EV_ROUND_ENDED, "round_number": round_number, "gains": gains,
		"reason": REASON_FULL if board.is_full() else REASON_BLOCKED,
	})]
	if not plays_to_points() and round_number >= total_rounds():
		var best := -1
		for player in players:
			best = maxi(best, player.score)
		var leaders: Array = []
		for player in players:
			if player.score == best:
				leaders.append(player.seat)
		events.append(_emit({"type": EV_MATCH_ENDED, "winner_ids": leaders}))
	return events


func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			first_index = int(event["first_index"])
			turn_index = first_index
			board.clear()
			for player in players:
				player.refill()
				player.round_gain = 0
			last_move = {}
			round_end_reason = ""
			phase = Phase.PLAYING
		EV_TURN_STARTED:
			turn_index = int(event["turn_index"])
			turn_serial += 1
		EV_PLACED:
			var colour := int(event["colour"])
			board.place(int(event["cell"]), int(event["size"]), colour)
			players[int(event["player_id"])].take(colour, int(event["size"]))
			players[int(event["player_id"])].add_points(int(event["points"]))
			last_move = {"cell": int(event["cell"]), "size": int(event["size"]), "colour": colour}
		EV_ROUND_ENDED:
			round_end_reason = String(event["reason"])
			phase = Phase.ROUND_OVER
		EV_MATCH_ENDED:
			winner_ids = Array(event["winner_ids"]).map(func(id): return int(id))
			phase = Phase.MATCH_OVER


# --- Snapshots ----------------------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"settings": settings.to_dict(),
		"player_count": player_count,
		"phase": int(phase),
		"round_number": round_number,
		"board": board.to_dict(),
		"players": players.map(func(player: OtrioPlayer) -> Dictionary: return player.to_dict()),
		"colour_order": colour_order.duplicate(),
		"first_index": first_index,
		"turn_index": turn_index,
		"turn_serial": turn_serial,
		"last_move": last_move.duplicate(),
		"round_end_reason": round_end_reason,
		"winner_ids": winner_ids.duplicate(),
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"sequence": sequence,
	}


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	player_count = int(data["player_count"])
	phase = int(data["phase"]) as Phase
	round_number = int(data["round_number"])
	board = OtrioBoard.from_dict(data["board"])
	players = []
	for saved in data["players"]:
		players.append(OtrioPlayer.from_dict(saved))
	colour_order.assign(Array(data["colour_order"]).map(func(c): return int(c)))
	first_index = int(data["first_index"])
	turn_index = int(data["turn_index"])
	turn_serial = int(data["turn_serial"])
	var move: Dictionary = data["last_move"]
	last_move = {}
	if not move.is_empty():
		last_move = {"cell": int(move["cell"]), "size": int(move["size"]), "colour": int(move["colour"])}
	round_end_reason = String(data["round_end_reason"])
	winner_ids = Array(data["winner_ids"]).map(func(id): return int(id))
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	sequence = int(data["sequence"])
