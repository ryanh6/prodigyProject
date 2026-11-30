class_name BlackWhiteGame
extends GameLogic
## The rules of Black and White (from the TV show The Genius). No UI, no networking.
##
## Both players hold tiles 0-8. Even tiles are black, odd tiles are white. Each
## round both players place one tile face down, taking turns; the higher number
## wins the round, equal numbers tie. Tiles are never revealed. The player who
## places second sees the *colour* of the first tile. First to win a majority
## of the rounds (5 of 9) wins the match.
##
## THREE PLAYERS (option "Players": 3). Winner stays on: two players play a match while the third waits; the
## winner then plays the one who waited, and so on, until somebody wins two matches in a row. A drawn match is
## played again by the same two. `table` says which seats are playing (side 0 and side 1); everything about the
## match being played (players, current_player_id, history, ...) is by SIDE, not by seat. With two players the
## table is always [0, 1], so sides and seats are the same.
##
## SHUFFLE TILES (option). Each player's tiles lie in a random order of colours (`layout`, public, rolled per
## match) instead of whites then blacks, and the opponent sees exactly which position a tile was played from
## (`position` in the place command and the event). Which number sits at which position is decided on the owner's
## own screen and never leaves it, so the position tells nobody anything. Without the option the position is the
## last free tile of that colour, which says nothing either.
##
## Commands (Dictionaries):
##   {"type": "place", "tile": 0..8, "position": p}   the player whose turn it is ("position" only with shuffle)
##   {"type": "next_round"}            after a round has been resolved
##   {"type": "next_match"}            three players: after a match, the next one (the winner against whoever waited)
##   {"type": "timeout", "serial": n}   the host's turn timer ran out (option "Turn timer"): a random tile from
##                                      the player's hand is placed for them (its number stays secret as usual)
##
## SECRETS. Which number someone placed is private to the player who placed it. A copy of
## the game made with set_viewer(seat) never learns the other players' numbers:
## it only ever receives events with those removed (events_for_player). Everything
## else (colours, who won each round, scores) is public. A copy with viewer -1
## (the host, local play, tests) knows everything, and so does a spectator's copy
## (viewer GameController.SPECTATOR_ID). A seat that is waiting its turn in a three-player game sees only what is
## public. UI code must only read a player's private fields (hands, placed_tile, history tiles) for the side it is
## showing, or for both sides when the screen is a spectator's.

enum Phase { PLACING, ROUND_OVER, MATCH_OVER, MATCH_DONE }
## (MATCH_DONE: three players, a match is over but the game isn't: waiting for "next_match".)

const TILE_COUNT: int = 9
const BLACK := &"black"
const WHITE := &"white"
const NO_TILE: int = -1
const NOT_OVER: int = -2
## Where the tiles lie without the shuffle option: the four whites (1 3 5 7), then the five blacks (0 2 4 6 8).
const DEFAULT_LAYOUT: Array[StringName] = [&"white", &"white", &"white", &"white", &"black", &"black", &"black", &"black", &"black"]
## Two wins in a row win a three-player game.
const STREAK_TO_WIN: int = 2

const EV_ROUND_STARTED := &"round_started"
const EV_TILE_PLACED := &"tile_placed"
const EV_TURN_CHANGED := &"turn_changed"
const EV_ROUND_RESOLVED := &"round_resolved"
const EV_MATCH_ENDED := &"match_ended"
## Three players: a match between two of them is over (`winner_id` is the side, -1 a draw); the game goes on
## unless that made a champion (then EV_MATCH_ENDED follows, naming the champion's seat).
const EV_DUEL_ENDED := &"duel_ended"
## Three players: the next match begins: who sits at the table, who waits, and each side's tile layout.
const EV_DUEL_STARTED := &"duel_started"

## Player models own hands, scores, counts and placements, one per side of the table.
## The aggregate properties below are compatibility queries, not stored state.
var players: Array[BlackWhitePlayer] = [BlackWhitePlayer.new(), BlackWhitePlayer.new()]

var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## -1: knows everything. GameController.SPECTATOR_ID: a spectator, who also knows
## everything. A seat: only knows that seat's secrets (and nothing while it waits its turn).
var viewer_id: int = -1

var phase: Phase = Phase.PLACING
## 1-based number of the round being played (or just resolved), in the match being played.
var round_number: int = 0
## Who has to place a tile now (a side).
var current_player_id: int = 0
## Who places second this round (and so sees the first tile's colour).
var second_player_id: int = 1
## Why: &"default", &"coin_toss", &"round_loser" or &"unchanged".
var turn_order_reason: StringName = &"default"
var wins: Array:
	get:
		return [players[0].wins, players[1].wins]
var ties: int = 0
## Winner of the most recent round (a side), or -1 if it was a tie.
var last_winner_id: int = -1
## Winner of the whole game, as a SEAT, or -1 for a draw. Only meaningful in MATCH_OVER. (Two players: seat = side.)
var match_winner_id: int = -1

## How many play: 2, or 3 (winner stays on).
var seat_count: int = 2
## Which seat sits at each side of the table.
var table: Array[int] = [0, 1]
## Three players: the seat waiting for the next match (-1 with two players).
var waiting_seat: int = -1
## Three players: who won the last match(es) and how many in a row.
var streak_seat: int = -1
var streak: int = 0
## Three players: how the side that won the last match ended it (-1 a draw), for the screen.
var last_match_winner: int = -1
## Three players: every match so far, {"table": [seat, seat], "winner_seat": seat or -1}.
var matches: Array = []

# --- private information (only filled in for the players a copy may know about) ---
var hands: Array:
	get:
		return [players[0].hand, players[1].hand]
var placed_tile: Array:
	get:
		return [players[0].placed_tile, players[1].placed_tile]

# --- public information ---
var black_left: Array:
	get:
		return [players[0].black_left, players[1].black_left]
var white_left: Array:
	get:
		return [players[0].white_left, players[1].white_left]
var placed_color: Array:
	get:
		return [players[0].placed_color, players[1].placed_color]
## One entry per resolved round of the match being played:
## {"round", "first_player_id", "colors": [c0, c1], "tiles": [t0, t1], "winner_id"}
## where a tile is NO_TILE if this copy of the game isn't allowed to know it.
var history: Array = []


static func color_of(tile: int) -> StringName:
	return BLACK if tile % 2 == 0 else WHITE


@warning_ignore("integer_division")
static func wins_needed() -> int:
	return TILE_COUNT / 2 + 1


# --- Starting -------------------------------------------------------------------

func set_viewer(player_id: int) -> void:
	viewer_id = player_id


static func sees_everything(player_id: int) -> bool:
	return player_id == -1 or player_id == GameController.SPECTATOR_ID


## The side of the table `seat` plays on now, or -1 if it is waiting (or isn't a seat).
func side_of(seat: int) -> int:
	return table.find(seat) if seat >= 0 else -1


## May this copy know the secrets of the player on `side`?
func knows_side(side: int) -> bool:
	return sees_everything(viewer_id) or (viewer_id >= 0 and side >= 0 and side < 2 and table[side] == viewer_id)


func shuffles() -> bool:
	return settings.get_bool(&"shuffle_tiles")


func is_three_player() -> bool:
	return seat_count == 3


static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.add_turn_timer(30) \
		.add_turn_order() \
		.section("Tiles") \
		.add_bool(&"shuffle_tiles", "Shuffle tiles", false,
			"Your tiles lie in a random order of colours, and your opponent sees which spot you play from (which number is where stays yours to know).") \
		.section("Display") \
		.add_bool(&"show_round_history", "Show round history", true,
			"Show a strip of what happened in earlier rounds. Turn it off to rely on your memory.")


func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	rng.seed = match_seed
	sequence = 0
	seat_count = 3 if settings.player_count >= 3 else 2
	table = [0, 1]
	waiting_seat = 2 if seat_count == 3 else -1
	streak_seat = -1
	streak = 0
	last_match_winner = -1
	matches = []
	match_winner_id = -1

	# Round 1: a coin toss, or the classic "Player 2 places second".
	var second := 1
	var reason := &"default"
	if settings.get_bool(&"coin_toss_first_round"):
		second = rng.randi() % 2
		reason = &"coin_toss"
	_reset_match([_roll_layout(), _roll_layout()])
	return _start_round(second, reason)


## Everything about one match goes back to its start (the scores of the whole game stay).
func _reset_match(layouts: Array) -> void:
	phase = Phase.PLACING
	round_number = 0
	ties = 0
	last_winner_id = -1
	history = []
	for side in 2:
		players[side].reset(knows_side(side))
		players[side].set_layout(layouts[side])


## A side's tile layout for a new match: shuffled with the option, the usual order without.
func _roll_layout() -> Array:
	var colors: Array = Array(DEFAULT_LAYOUT).map(func(c: StringName) -> String: return String(c))
	if shuffles():
		for i in range(colors.size() - 1, 0, -1):   # Fisher-Yates from the match's rng (so replays agree)
			var j := rng.randi_range(0, i)
			var swap: String = colors[i]
			colors[i] = colors[j]
			colors[j] = swap
	return colors


func _begin_next_round() -> Array:
	# The loser places second, if that option is on. A tie changes nothing.
	var second := second_player_id
	var reason := &"unchanged"
	if settings.get_bool(&"loser_goes_second") and last_winner_id != -1:
		second = 1 - last_winner_id
		reason = &"round_loser"
	return _start_round(second, reason)


func _start_round(second: int, reason: StringName) -> Array:
	return [_emit({
		"type": EV_ROUND_STARTED,
		"round_number": round_number + 1,
		"first_player_id": 1 - second,
		"second_player_id": second,
		"reason": reason,
	})]


## Three players: the next match. After a draw the same two play again; otherwise the winner stays and plays the
## seat that waited, and the loser waits.
func _begin_next_match() -> Array:
	var next_table: Array = table.duplicate()
	var next_waiting := waiting_seat
	if last_match_winner >= 0:
		var winner: int = table[last_match_winner]
		var loser: int = table[1 - last_match_winner]
		next_table = [winner, waiting_seat]
		next_waiting = loser
	var second := 1
	var reason := &"default"
	if settings.get_bool(&"coin_toss_first_round"):
		second = rng.randi() % 2
		reason = &"coin_toss"
	var events: Array = [_emit({
		"type": EV_DUEL_STARTED, "table": next_table, "waiting": next_waiting,
		"layouts": [_roll_layout(), _roll_layout()],
	})]
	events.append_array(_start_round(second, reason))
	return events


# --- Queries ----------------------------------------------------------------------

## True if `player_id` (a side) placed second in the round that is being played.
func is_second_placer(player_id: int) -> bool:
	return player_id == second_player_id


## The colour the player who must respond can already see, or "" if nothing was placed.
func colour_to_respond_to() -> StringName:
	var first := 1 - second_player_id
	return players[first].placed_color


# --- Turn timer (GameLogic) -----------------------------------------------------------

func turn_seconds() -> int:
	return settings.turn_seconds()


## Every tile placement is timed; each command starts the next one's clock.
func turn_clock_serial() -> int:
	return sequence if phase == Phase.PLACING else -1


# --- Commands ----------------------------------------------------------------------

## Only meaningful on a copy that knows the placing player's hand (the host). `actor_id` is a seat (or -1).
func validate(command: Dictionary, actor_id: int) -> String:
	match String(command.get("type", "")):
		TIMEOUT:
			return check_timeout(command, actor_id)
		"place":
			if phase != Phase.PLACING:
				return "Not placing right now."
			if actor_id != -1 and side_of(actor_id) == -1:
				return "You're sitting this match out."
			if actor_id != -1 and side_of(actor_id) != current_player_id:
				return "Not your turn."
			var tile: Variant = command.get("tile")
			if not (tile is int):
				return "Malformed move."
			var player := players[current_player_id]
			if not player.hand.has(tile):
				return "That tile isn't in your hand."
			if shuffles():
				var position: Variant = command.get("position")
				if typeof(position) != TYPE_INT or int(position) < 0 or int(position) >= player.layout.size():
					return "Say which spot the tile comes from."
				if player.gone[int(position)] or player.layout[int(position)] != color_of(int(tile)):
					return "That spot doesn't hold a tile of that colour."
			return ""
		"next_round":
			if phase != Phase.ROUND_OVER:
				return "The round isn't over."
			return ""
		"next_match":
			if phase != Phase.MATCH_DONE:
				return "The match isn't over."
			return ""
	return "Unknown command."


func execute(command: Dictionary) -> Array:
	var events: Array = []
	match String(command.get("type", "")):
		"place":
			events = _do_place(int(command["tile"]), int(command.get("position", -1)))
		"next_round":
			events = _begin_next_round()
		"next_match":
			events = _begin_next_match()
		TIMEOUT:
			# Out of time: a random tile from their hand goes down for them (the match's rng, so replays agree).
			var hand: Array = players[current_player_id].hand
			events = [timed_out_event([table[current_player_id]], "A random tile was placed for them.")]
			var tile := int(hand[rng.randi_range(0, hand.size() - 1)])
			var position := -1
			if shuffles():
				var free := players[current_player_id].free_positions(color_of(tile))
				position = free[rng.randi_range(0, free.size() - 1)] if not free.is_empty() else -1
			events.append_array(_do_place(tile, position))
	sequence += 1
	return events


func _do_place(tile: int, position: int) -> Array:
	var player := current_player_id
	var other := 1 - player
	var events: Array = []
	var color := color_of(tile)
	if not shuffles() or position < 0:
		position = players[player].last_free(color)

	events.append(_emit({
		"type": EV_TILE_PLACED, "player_id": player, "color": color, "tile": tile, "position": position,
	}))

	if players[other].placed_color == &"":
		# The first tile is down; the other player answers, seeing its colour.
		events.append(_emit({"type": EV_TURN_CHANGED, "player_id": other}))
		return events

	var winner := -1
	if players[0].placed_tile > players[1].placed_tile:
		winner = 0
	elif players[1].placed_tile > players[0].placed_tile:
		winner = 1
	events.append(_emit({"type": EV_ROUND_RESOLVED, "round_number": round_number, "winner_id": winner}))

	var result := _match_result()
	if result != NOT_OVER:
		if seat_count == 3:
			events.append_array(_end_duel(result))
		else:
			events.append(_emit({"type": EV_MATCH_ENDED, "winner_id": result}))
	return events


## Three players: a match is over. A win extends the winner's streak (or starts one); two in a row win the game.
func _end_duel(result: int) -> Array:
	var winner_seat: int = table[result] if result >= 0 else -1
	var new_streak_seat := streak_seat
	var new_streak := streak
	if winner_seat >= 0:
		if winner_seat == streak_seat:
			new_streak += 1
		else:
			new_streak_seat = winner_seat
			new_streak = 1
	var events: Array = [_emit({
		"type": EV_DUEL_ENDED, "winner_id": result, "winner_seat": winner_seat,
		"streak_seat": new_streak_seat, "streak": new_streak,
	})]
	if winner_seat >= 0 and new_streak >= STREAK_TO_WIN:
		events.append(_emit({"type": EV_MATCH_ENDED, "winner_id": winner_seat}))
	return events


## A majority of the rounds wins at once. Otherwise, once every tile is used,
## whoever won more rounds wins, and equal wins is a draw (-1). By side.
func _match_result() -> int:
	for player in 2:
		if players[player].wins >= wins_needed():
			return player
	if round_number >= TILE_COUNT:
		if players[0].wins > players[1].wins:
			return 0
		if players[1].wins > players[0].wins:
			return 1
		return -1
	return NOT_OVER


## Every change to the game goes through here, whether the host just decided it
## or a copy of the game is being told about it. That's what keeps them identical.
func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			second_player_id = int(event["second_player_id"])
			turn_order_reason = StringName(event["reason"])
			current_player_id = int(event["first_player_id"])
			for player in players:
				player.clear_placement()
			phase = Phase.PLACING
		EV_TILE_PLACED:
			var player := int(event["player_id"])
			var tile := int(event.get("tile", NO_TILE))
			var color := StringName(event["color"])
			players[player].place(tile, color, int(event.get("position", -1)))
		EV_TURN_CHANGED:
			current_player_id = int(event["player_id"])
		EV_ROUND_RESOLVED:
			var winner := int(event["winner_id"])
			if winner == -1:
				ties += 1
			else:
				players[winner].wins += 1
			last_winner_id = winner
			history.append({
				"round": round_number,
				"first_player_id": 1 - second_player_id,
				"colors": placed_color.duplicate(),
				"tiles": placed_tile.duplicate(),
				"winner_id": winner,
			})
			phase = Phase.ROUND_OVER
		EV_DUEL_ENDED:
			last_match_winner = int(event["winner_id"])
			streak_seat = int(event["streak_seat"])
			streak = int(event["streak"])
			matches.append({"table": table.duplicate(), "winner_seat": int(event["winner_seat"])})
			phase = Phase.MATCH_DONE
		EV_DUEL_STARTED:
			table.clear()
			for seat in event["table"]:
				table.append(int(seat))
			waiting_seat = int(event["waiting"])
			_reset_match(event["layouts"])
		EV_MATCH_ENDED:
			match_winner_id = int(event["winner_id"])
			phase = Phase.MATCH_OVER


# --- Hidden information ----------------------------------------------------------------

func uses_event_sync() -> bool:
	return true


## Removes the tile number from placements by anyone but `player_id` (a seat). A spectator gets every number.
func events_for_player(events: Array, player_id: int) -> Array:
	if player_id == GameController.SPECTATOR_ID:
		return events.duplicate(true)
	var seats: Array = table.duplicate()   # who sits where as these events happen
	var result: Array = []
	for event in events:
		var copy: Dictionary = event.duplicate(true)
		var type := StringName(copy["type"])
		if type == EV_DUEL_STARTED:
			seats = copy["table"].duplicate()
		elif type == EV_TILE_PLACED and int(seats[int(copy["player_id"])]) != player_id:
			copy["tile"] = NO_TILE
		result.append(copy)
	return result


func apply_events(events: Array) -> void:
	for event in events:
		_apply(event)
	sequence += 1


# --- Snapshots ---------------------------------------------------------------------------

func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


func to_dict() -> Dictionary:
	var hand_copies: Array = []
	for hand in hands:
		hand_copies.append(hand.duplicate())
	var layouts: Array = []
	var gone: Array = []
	for player in players:
		layouts.append(_colors_to_strings(player.layout))
		gone.append(player.gone.duplicate())
	return {
		"settings": settings.to_dict(),
		"viewer_id": viewer_id,
		"phase": int(phase),
		"round_number": round_number,
		"current_player_id": current_player_id,
		"second_player_id": second_player_id,
		"turn_order_reason": String(turn_order_reason),
		"wins": wins.duplicate(),
		"ties": ties,
		"last_winner_id": last_winner_id,
		"match_winner_id": match_winner_id,
		"hands": hand_copies,
		"placed_tile": placed_tile.duplicate(),
		"black_left": black_left.duplicate(),
		"white_left": white_left.duplicate(),
		"placed_color": _colors_to_strings(placed_color),
		"layouts": layouts,
		"gone": gone,
		"history": _history_to_dicts(),
		"seat_count": seat_count,
		"table": table.duplicate(),
		"waiting_seat": waiting_seat,
		"streak_seat": streak_seat,
		"streak": streak,
		"last_match_winner": last_match_winner,
		"matches": matches.duplicate(true),
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"sequence": sequence,
	}


## The same snapshot, with everything `player_id` isn't allowed to know removed.
## A seated player sees their own numbers and not the other's; a seat waiting its turn sees nobody's. A spectator
## (GameController.SPECTATOR_ID) sees everything, like -1, the trusted full copy.
func snapshot_for_player(player_id: int) -> Dictionary:
	var data := to_dict()
	data["viewer_id"] = player_id
	if sees_everything(player_id):
		return data
	var mine := side_of(player_id)
	for other in 2:
		if other != mine:
			data["hands"][other] = []
			data["placed_tile"][other] = NO_TILE
			for entry in data["history"]:
				entry["tiles"][other] = NO_TILE
	return data


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	viewer_id = int(data["viewer_id"])
	phase = int(data["phase"]) as Phase
	round_number = int(data["round_number"])
	current_player_id = int(data["current_player_id"])
	second_player_id = int(data["second_player_id"])
	turn_order_reason = StringName(data["turn_order_reason"])
	for seat in 2:
		players[seat].wins = int(data["wins"][seat])
	ties = int(data["ties"])
	last_winner_id = int(data["last_winner_id"])
	match_winner_id = int(data["match_winner_id"])
	for seat in 2:
		var player := players[seat]
		player.hand.clear()
		for tile in data["hands"][seat]:
			player.hand.append(int(tile))
		player.placed_tile = int(data["placed_tile"][seat])
		player.black_left = int(data["black_left"][seat])
		player.white_left = int(data["white_left"][seat])
		player.placed_color = StringName(data["placed_color"][seat])
		var layouts: Array = data.get("layouts", [DEFAULT_LAYOUT, DEFAULT_LAYOUT])
		player.set_layout(layouts[seat])
		var gone: Array = data.get("gone", [[], []])[seat]
		for position in mini(gone.size(), player.gone.size()):
			player.gone[position] = bool(gone[position])

	history = []
	for entry in data["history"]:
		history.append({
			"round": int(entry["round"]),
			"first_player_id": int(entry["first_player_id"]),
			"colors": _strings_to_colors(entry["colors"]),
			"tiles": Array(entry["tiles"]).map(func(t): return int(t)),
			"winner_id": int(entry["winner_id"]),
		})
	seat_count = int(data.get("seat_count", 2))
	table.clear()
	for seat in data.get("table", [0, 1]):
		table.append(int(seat))
	waiting_seat = int(data.get("waiting_seat", -1))
	streak_seat = int(data.get("streak_seat", -1))
	streak = int(data.get("streak", 0))
	last_match_winner = int(data.get("last_match_winner", -1))
	matches = []
	for entry in data.get("matches", []):
		matches.append({"table": Array(entry["table"]).map(func(s): return int(s)), "winner_seat": int(entry["winner_seat"])})
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	sequence = int(data["sequence"])


func _colors_to_strings(colors: Array) -> Array:
	var result: Array = []
	for color in colors:
		result.append(String(color))
	return result


func _strings_to_colors(strings: Array) -> Array[StringName]:
	var result: Array[StringName] = []
	for text in strings:
		result.append(StringName(text))
	return result


func _history_to_dicts() -> Array:
	var result: Array = []
	for entry in history:
		result.append({
			"round": entry["round"],
			"first_player_id": entry["first_player_id"],
			"colors": _colors_to_strings(entry["colors"]),
			"tiles": entry["tiles"].duplicate(),
			"winner_id": entry["winner_id"],
		})
	return result
