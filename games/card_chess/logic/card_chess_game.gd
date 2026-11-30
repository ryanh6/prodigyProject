class_name CardChessGame
extends GameLogic
## The rules of Card Chess. No UI, no networking.
##
## Commands (Dictionaries) it understands:
##   {"type": "draft", "own_cards": [ids], "opponent_cards": [ids]}
##       sent by the second player, who picks all the cards
##   {"type": "move", "from": Vector2i, "to": Vector2i, "card_index": int}
##       sent by the player whose turn it is
##   {"type": "next_round"}
##       after a round ends (but the match isn't over)
##   {"type": "timeout", "serial": turn_clock_serial()}
##       the host's turn timer ran out (option "Turn timer"). In the draft the cards are dealt at random; in play
##       the player up loses their turn (no move, no card used). A throne held through that turn still wins.
##
## Events (Dictionaries with a "type") are listed as EV_* constants below.

enum Phase { DRAFT, PLAYING, ROUND_OVER, MATCH_OVER }

const HAND_SIZE: int = 2
const NO_CELL := Vector2i(-1, -1)

const EV_ROUND_STARTED := &"round_started"
const EV_DRAFT_COMPLETED := &"draft_completed"
const EV_PIECE_MOVED := &"piece_moved"
const EV_PIECE_CAPTURED := &"piece_captured"
const EV_CARDS_SWAPPED := &"cards_swapped"
const EV_THRONE_CLAIMED := &"throne_claimed"
const EV_TURN_CHANGED := &"turn_changed"
const EV_ROUND_ENDED := &"round_ended"
const EV_MATCH_ENDED := &"match_ended"

var settings: GameSettings = GameSettings.create(settings_schema())
var tracker: MatchTracker = MatchTracker.new()
var board: Board = Board.new()
var players: Array[PlayerState] = [PlayerState.new(0), PlayerState.new(1)]

var phase: Phase = Phase.DRAFT
var current_player_id: int = 0
## Who moves second this round. The second player also picks all the cards at
## the start of the round, which is what makes going second worth something.
var second_player_id: int = 1
## Why the second player is who it is: &"default", &"coin_toss", &"round_loser"
## or &"unchanged". Only used to explain it to the players.
var turn_order_reason: StringName = &"default"
## Source of every random decision. Seeded identically on all peers.
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var waiting_card: StringName = &""
## The player currently sitting on the opponent's throne (-1 = nobody).
var throne_claimant_id: int = -1
var last_winner_id: int = -1


# --- Starting ---------------------------------------------------------------

## The options this game adds to the framework's own (see GameLogic.settings_schema).
static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.add_best_of() \
		.add_choice(&"board_size", "Board size", Board.VALID_SIZES, Board.VALID_SIZES[0],
			"How many squares wide and tall the board is.", "%d x %d") \
		.add_turn_timer(60) \
		.add_turn_order()


func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	tracker.setup(settings, players.size())
	rng.seed = match_seed
	sequence = 0
	last_winner_id = -1

	# Round 1: coin toss, or the classic "Player 2 goes second".
	if settings.get_bool(&"coin_toss_first_round"):
		second_player_id = rng.randi() % 2
		turn_order_reason = &"coin_toss"
	else:
		second_player_id = 1
		turn_order_reason = &"default"
	return _begin_round()


func _begin_round() -> Array:
	# Later rounds: the loser goes second, if that option is on. (last_winner_id
	# is still the previous round's winner here; it is cleared below.)
	if tracker.round_number > 0:
		if settings.get_bool(&"loser_goes_second") and last_winner_id != -1:
			second_player_id = 1 - last_winner_id
			turn_order_reason = &"round_loser"
		else:
			turn_order_reason = &"unchanged"

	board.reset(settings.get_int(&"board_size"))
	for player in players:
		player.hand.clear()

	phase = Phase.DRAFT
	current_player_id = 1 - second_player_id   # the first player moves first
	waiting_card = &""
	throne_claimant_id = -1
	last_winner_id = -1
	tracker.start_round()
	return [{
		"type": EV_ROUND_STARTED,
		"round_number": tracker.round_number,
		"second_player_id": second_player_id,
		"reason": turn_order_reason,
	}]


# --- Queries (safe for views to call) -----------------------------------------

## Where `from` can go with the card in hand slot `card_index`. Used by the host
## to validate and by every client to draw highlights.
func get_legal_moves(player_id: int, from: Vector2i, card_index: int) -> Array[Vector2i]:
	var none: Array[Vector2i] = []
	if phase != Phase.PLAYING or player_id != current_player_id:
		return none

	var hand := players[player_id].hand
	if card_index < 0 or card_index >= hand.size():
		return none

	var piece := board.piece_at(from)
	if piece == null or piece.owner_id != player_id:
		return none

	return CardLibrary.get_card(hand[card_index]).get_moves(board, piece)


# --- Turn timer (GameLogic) -----------------------------------------------------

func turn_seconds() -> int:
	return settings.turn_seconds()


## The draft and every move are timed; each command starts the next one's clock.
func turn_clock_serial() -> int:
	return sequence if phase == Phase.DRAFT or phase == Phase.PLAYING else -1


# --- Commands -----------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	match String(command.get("type", "")):
		TIMEOUT:
			return check_timeout(command, actor_id)
		"draft":
			return _validate_draft(command, actor_id)
		"move":
			return _validate_move(command, actor_id)
		"next_round":
			if phase != Phase.ROUND_OVER:
				return "The round isn't over."
			return ""
	return "Unknown command."


func execute(command: Dictionary) -> Array:
	var events: Array = []
	match String(command.get("type", "")):
		"draft":
			events = _do_draft(command)
		"move":
			events = _do_move(command)
		"next_round":
			events = _begin_round()
		TIMEOUT:
			events = _do_timeout()
	sequence += 1
	return events


## Out of time. Drafting: the second player's cards are dealt at random (from the match's rng, so every peer and
## every replay deals the same). Playing: the player up loses their turn.
func _do_timeout() -> Array:
	if phase == Phase.DRAFT:
		var ids: Array = CardLibrary.all_ids().duplicate()   # a copy: never shuffle the library itself
		for index in range(ids.size() - 1, 0, -1):
			var other := rng.randi_range(0, index)
			var swap: Variant = ids[index]
			ids[index] = ids[other]
			ids[other] = swap
		var events: Array = [timed_out_event([second_player_id], "The cards were dealt at random.")]
		events.append_array(_do_draft({
			"own_cards": ids.slice(0, HAND_SIZE),
			"opponent_cards": ids.slice(HAND_SIZE, HAND_SIZE * 2),
		}))
		return events
	var player_id := current_player_id
	var events: Array = [timed_out_event([player_id], "Their turn is skipped.")]
	events.append_array(_check_throne(player_id, NO_CELL))   # a throne held through this turn still wins
	if phase == Phase.PLAYING:
		current_player_id = 1 - current_player_id
		events.append({"type": EV_TURN_CHANGED, "player_id": current_player_id})
	return events


func _validate_draft(command: Dictionary, actor_id: int) -> String:
	if phase != Phase.DRAFT:
		return "Not drafting right now."
	if actor_id != -1 and actor_id != second_player_id:
		return "Only the second player picks the cards."

	var own: Variant = command.get("own_cards")
	var other: Variant = command.get("opponent_cards")
	if not (own is Array and other is Array):
		return "Malformed draft."
	if own.size() != HAND_SIZE or other.size() != HAND_SIZE:
		return "Each player needs exactly %d cards." % HAND_SIZE

	var seen: Dictionary = {}
	for card in own + other:
		var card_id := StringName(str(card))
		if not CardLibrary.has_card(card_id) or seen.has(card_id):
			return "Invalid card selection."
		seen[card_id] = true
	return ""


func _validate_move(command: Dictionary, actor_id: int) -> String:
	if phase != Phase.PLAYING:
		return "Not playing right now."
	if actor_id != -1 and actor_id != current_player_id:
		return "Not your turn."

	var from: Variant = command.get("from")
	var to: Variant = command.get("to")
	var card_index: Variant = command.get("card_index")
	if not (from is Vector2i and to is Vector2i and card_index is int):
		return "Malformed move."
	if not get_legal_moves(current_player_id, from, card_index).has(to):
		return "Illegal move."
	return ""


func _do_draft(command: Dictionary) -> Array:
	var own: Array[StringName] = _to_card_ids(command["own_cards"])
	var other: Array[StringName] = _to_card_ids(command["opponent_cards"])

	players[second_player_id].hand.assign(own)
	players[1 - second_player_id].hand.assign(other)

	# The one card nobody picked waits beside the board.
	for card_id in CardLibrary.all_ids():
		if not own.has(card_id) and not other.has(card_id):
			waiting_card = card_id
			break

	phase = Phase.PLAYING
	return [{
		"type": EV_DRAFT_COMPLETED,
		"waiting_card": waiting_card,
	}]


func _do_move(command: Dictionary) -> Array:
	var player_id := current_player_id
	var from: Vector2i = command["from"]
	var to: Vector2i = command["to"]
	var card_index: int = command["card_index"]

	var events: Array = []
	var piece := board.piece_at(from)
	var captured := board.move_piece(piece, to)

	events.append({"type": EV_PIECE_MOVED, "piece_id": piece.id, "from": from, "to": to})
	if captured != null:
		events.append({"type": EV_PIECE_CAPTURED, "piece_id": captured.id, "at": to})

	events.append(_rotate_cards(player_id, card_index))

	if board.count_team_pieces(1 - player_id) == 0:
		events.append_array(_end_round(player_id, "elimination"))
		return events

	events.append_array(_check_throne(player_id, to))

	if phase == Phase.PLAYING:
		current_player_id = 1 - current_player_id
		events.append({"type": EV_TURN_CHANGED, "player_id": current_player_id})
	return events


## The played card goes to the waiting spot; the waiting card takes its place.
func _rotate_cards(player_id: int, card_index: int) -> Dictionary:
	var hand := players[player_id].hand
	var used: StringName = hand[card_index]
	hand[card_index] = waiting_card
	waiting_card = used
	return {
		"type": EV_CARDS_SWAPPED,
		"player_id": player_id,
		"hand_index": card_index,
		"used_card": used,
		"incoming_card": hand[card_index],
	}


## Hold the opponent's throne for one full opponent turn to win the round.
func _check_throne(player_id: int, new_location: Vector2i) -> Array:
	var events: Array = []

	if throne_claimant_id != -1:
		var occupant := board.piece_at(board.goal_throne(throne_claimant_id))
		if occupant != null and occupant.owner_id == throne_claimant_id:
			return _end_round(throne_claimant_id, "throne")
		throne_claimant_id = -1

	if new_location == board.goal_throne(player_id):
		throne_claimant_id = player_id
		events.append({"type": EV_THRONE_CLAIMED, "player_id": player_id, "at": new_location})
	return events


func _end_round(winner_id: int, reason: String) -> Array:
	last_winner_id = winner_id
	var match_won := tracker.record_round_win(winner_id)
	phase = Phase.MATCH_OVER if match_won else Phase.ROUND_OVER

	var events: Array = [{"type": EV_ROUND_ENDED, "winner_id": winner_id, "reason": reason}]
	if match_won:
		events.append({"type": EV_MATCH_ENDED, "winner_id": winner_id})
	return events


func _to_card_ids(raw: Array) -> Array[StringName]:
	var result: Array[StringName] = []
	for entry in raw:
		result.append(StringName(str(entry)))
	return result


# --- Snapshots (late joins, resync after a mismatch, save games) ---------------

func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


func to_dict() -> Dictionary:
	var hands: Array = []
	for player in players:
		var ids: Array = []
		for card_id in player.hand:
			ids.append(String(card_id))
		hands.append(ids)

	return {
		"settings": settings.to_dict(),
		"tracker": tracker.to_dict(),
		"board": board.to_dict(),
		"hands": hands,
		"waiting_card": String(waiting_card),
		"phase": int(phase),
		"current_player_id": current_player_id,
		"second_player_id": second_player_id,
		"turn_order_reason": String(turn_order_reason),
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"throne_claimant_id": throne_claimant_id,
		"last_winner_id": last_winner_id,
		"sequence": sequence,
	}


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	tracker.from_dict(data["tracker"])
	board.from_dict(data["board"])
	for index in players.size():
		players[index].hand.assign(_to_card_ids(data["hands"][index]))
	waiting_card = StringName(data["waiting_card"])
	phase = int(data["phase"]) as Phase
	current_player_id = int(data["current_player_id"])
	second_player_id = int(data["second_player_id"])
	turn_order_reason = StringName(data["turn_order_reason"])
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	throne_claimant_id = int(data["throne_claimant_id"])
	last_winner_id = int(data["last_winner_id"])
	sequence = int(data["sequence"])
