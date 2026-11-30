class_name GradationGame
extends GameLogic
## The rules of Gradation, a cousin of Black and White. No UI, no networking.
##
## NUMBERING. Each player has seven tiles in a gradient: black, dark grey, light grey, white, light grey,
## dark grey, black. Before the first round both players secretly choose seven numbers from 0 to 9: each
## number at most twice, all seven adding up to at most 30. The numbers are sorted, lowest first, and laid
## on the tiles in that order, so one black tile holds the lowest number and the other black tile the highest,
## the white tile holds the middle one, and so on.
##
## PLAYING. As in Black and White: each round both players place one tile, taking turns; the second player
## sees the colour of the first tile (not its number). The higher number wins the round, equal numbers tie.
## Unlike Black and White, both numbers are revealed once the round is decided. First to win a majority of
## the rounds (4 of 7) wins; after all seven rounds, more wins wins, and equal wins is a draw.
##
## THREE PLAYERS (option "Players": 3). Winner stays on, as in Black and White: two play a match (numbering and
## all) while the third waits; the winner then plays whoever waited, until somebody wins two matches in a row. A
## drawn match is played again by the same two. `table` says which seat plays each SIDE (0 and 1); everything about
## the match being played is by side. With two players the table is [0, 1].
##
## SHUFFLE TILES (option). The tiles lie in a random order of colours (`layout`, public, rolled per match) instead of
## the gradient, and the opponent sees which position a tile was played from. Which tile is at which position is
## decided on the owner's own screen and never leaves it. Without the option the position is the last free tile of
## that colour.
##
## Commands (Dictionaries):
##   {"type": "assign", "player": side, "numbers": [7 ints]}   numbering (any order: they are sorted)
##   {"type": "place", "tile": slot 0..6, "position": p}        the player whose turn it is ("position" with shuffle)
##   {"type": "next_round"}                                     after a round has been decided
##   {"type": "next_match"}                                     three players: the next match
##   {"type": "timeout", "serial": n}                           the host's turn timer ran out (option "Turn timer"):
##        while numbering, whoever hasn't finished gets random numbers; while placing, a random tile goes down
##
## SECRETS. Until a round is decided, a player's numbers, and which of two same-coloured tiles they placed, are
## private. A copy made with set_viewer(player) only learns that player's numbers (events_for_player removes the
## rest). A copy with viewer -1 (host, local play, tests) or GameController.SPECTATOR_ID knows everything.

enum Phase { NUMBERING, PLACING, ROUND_OVER, MATCH_OVER, MATCH_DONE }
## (MATCH_DONE: three players, a match is over but the game isn't: waiting for "next_match".)

const TILE_COUNT: int = 7
const MAX_NUMBER: int = 9
const MAX_COPIES: int = 2
const MAX_SUM: int = 30
const BLACK := &"black"
const DARK := &"dark"
const LIGHT := &"light"
const WHITE := &"white"
## The colour of each slot, in the order the tiles lie (and the order the sorted numbers go on them).
const SLOT_COLORS: Array[StringName] = [&"black", &"dark", &"light", &"white", &"light", &"dark", &"black"]
## Every colour, darkest first.
const COLORS: Array[StringName] = [&"black", &"dark", &"light", &"white"]
const NO_TILE: int = -1
const NOT_OVER: int = -2
const STREAK_TO_WIN: int = 2

const EV_NUMBERING_STARTED := &"numbering_started"
const EV_NUMBERS_ASSIGNED := &"numbers_assigned"
const EV_ROUND_STARTED := &"round_started"
const EV_TILE_PLACED := &"tile_placed"
const EV_TURN_CHANGED := &"turn_changed"
const EV_ROUND_RESOLVED := &"round_resolved"
const EV_MATCH_ENDED := &"match_ended"
## Three players: a match is over (`winner_id` a side, -1 a draw). EV_MATCH_ENDED follows if it made a champion.
const EV_DUEL_ENDED := &"duel_ended"
## Three players: the next match: who sits where, who waits, the layouts. Numbering starts again after it.
const EV_DUEL_STARTED := &"duel_started"

var players: Array[GradationPlayer] = [GradationPlayer.new(), GradationPlayer.new()]
var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## -1 or GameController.SPECTATOR_ID: knows everything. 0 or 1: only that player's secrets.
var viewer_id: int = -1

var phase: Phase = Phase.NUMBERING
## 1-based number of the round being played (or just decided); 0 while numbering.
var round_number: int = 0
var current_player_id: int = 0
## Who places second this round (and so sees the first tile's colour).
var second_player_id: int = 1
## Why: &"default", &"coin_toss", &"round_loser" or &"unchanged".
var turn_order_reason: StringName = &"default"
var ties: int = 0
## Winner of the most recent round, or -1 for a tie.
var last_winner_id: int = -1
## Winner of the whole game as a SEAT, or -1 for a draw. Only meaningful in MATCH_OVER. (Two players: seat = side.)
var match_winner_id: int = -1
## How many play: 2, or 3 (winner stays on).
var seat_count: int = 2
## Which seat sits at each side of the table.
var table: Array[int] = [0, 1]
var waiting_seat: int = -1
var streak_seat: int = -1
var streak: int = 0
## How the last match ended: the winning side, or -1 for a draw.
var last_match_winner: int = -1
## Every match so far: {"table": [seat, seat], "winner_seat": seat or -1}.
var matches: Array = []
## One entry per decided round (all public: numbers are revealed when a round is decided):
## {"round", "first_player_id", "colors": [c0, c1], "numbers": [n0, n1], "winner_id"}
var history: Array = []
## Round 1's order, decided when the match starts (the coin toss), used once both have numbered their tiles.
var _first_second: int = 1
var _first_reason: StringName = &"default"

var wins: Array:
	get:
		return [players[0].wins, players[1].wins]


static func color_of_slot(slot: int) -> StringName:
	return SLOT_COLORS[slot] if slot >= 0 and slot < SLOT_COLORS.size() else &""


@warning_ignore("integer_division")
static func wins_needed() -> int:
	return TILE_COUNT / 2 + 1


## Why `numbers` can't be a player's seven numbers, or "" when they can.
static func numbers_problem(numbers: Variant) -> String:
	if not (numbers is Array) or (numbers as Array).size() != TILE_COUNT:
		return "Choose exactly %d numbers." % TILE_COUNT
	var counts := {}
	var total := 0
	for value in numbers:
		if typeof(value) != TYPE_INT or int(value) < 0 or int(value) > MAX_NUMBER:
			return "Numbers go from 0 to %d." % MAX_NUMBER
		counts[value] = int(counts.get(value, 0)) + 1
		if int(counts[value]) > MAX_COPIES:
			return "Each number can be used at most twice."
		total += int(value)
	if total > MAX_SUM:
		return "The numbers add up to %d; the most is %d." % [total, MAX_SUM]
	return ""


## The seven numbers in tile order (lowest first).
static func sorted_numbers(numbers: Array) -> Array:
	var sorted: Array = []
	for value in numbers:
		sorted.append(int(value))
	sorted.sort()
	return sorted


## A random legal set of numbers, already sorted (timeouts and easy bots). Uses `generator`, so the host's
## saved rng keeps replays identical.
static func random_numbers(generator: RandomNumberGenerator) -> Array:
	for _attempt in 200:
		var picked: Array = []
		var counts := {}
		var total := 0
		for i in TILE_COUNT:
			var options: Array[int] = []
			for value in MAX_NUMBER + 1:
				if int(counts.get(value, 0)) < MAX_COPIES and total + value <= MAX_SUM:
					options.append(value)
			if options.is_empty():
				break
			var pick := options[generator.randi_range(0, options.size() - 1)]
			picked.append(pick)
			counts[pick] = int(counts.get(pick, 0)) + 1
			total += pick
		if picked.size() == TILE_COUNT:
			return sorted_numbers(picked)
	return [0, 1, 2, 3, 4, 5, 6]


# --- Starting ---------------------------------------------------------------------

func set_viewer(player_id: int) -> void:
	viewer_id = player_id


static func sees_everything(player_id: int) -> bool:
	return player_id == -1 or player_id == GameController.SPECTATOR_ID


## The side `seat` plays now, or -1 while it waits.
func side_of(seat: int) -> int:
	return table.find(seat) if seat >= 0 else -1


## May this copy know the secrets of the player on `side`?
func knows_secrets_of(side: int) -> bool:
	return sees_everything(viewer_id) or (viewer_id >= 0 and side >= 0 and side < 2 and table[side] == viewer_id)


func shuffles() -> bool:
	return settings.get_bool(&"shuffle_tiles")


func is_three_player() -> bool:
	return seat_count == 3


static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.add_turn_timer(60) \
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
	match_winner_id = -1
	seat_count = 3 if settings.player_count >= 3 else 2
	table = [0, 1]
	waiting_seat = 2 if seat_count == 3 else -1
	streak_seat = -1
	streak = 0
	last_match_winner = -1
	matches = []
	_toss_for_round_one()
	_reset_match([_roll_layout(), _roll_layout()])
	return [_emit({"type": EV_NUMBERING_STARTED})]


## Round 1's order: a coin toss, or the classic "Player 2 places second". Decided now, used once the tiles are
## numbered (only the host's copy uses it: everyone else is told by EV_ROUND_STARTED).
func _toss_for_round_one() -> void:
	_first_second = 1
	_first_reason = &"default"
	if settings.get_bool(&"coin_toss_first_round"):
		_first_second = rng.randi() % 2
		_first_reason = &"coin_toss"


## Everything about one match back to its start (the whole game's streaks stay).
func _reset_match(layouts: Array) -> void:
	phase = Phase.NUMBERING
	round_number = 0
	ties = 0
	last_winner_id = -1
	history = []
	for side in 2:
		players[side].reset()
		players[side].set_layout(layouts[side])


## A side's layout for a new match: the gradient, or (shuffle option) the same colours in a random order.
func _roll_layout() -> Array:
	var colors: Array = Array(SLOT_COLORS).map(func(c: StringName) -> String: return String(c))
	if shuffles():
		for i in range(colors.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var swap: String = colors[i]
			colors[i] = colors[j]
			colors[j] = swap
	return colors


## Three players: the next match. After a draw the same two again; otherwise the winner against whoever waited.
func _begin_next_match() -> Array:
	var next_table: Array = table.duplicate()
	var next_waiting := waiting_seat
	if last_match_winner >= 0:
		next_table = [table[last_match_winner], waiting_seat]
		next_waiting = table[1 - last_match_winner]
	_toss_for_round_one()
	var events: Array = [_emit({
		"type": EV_DUEL_STARTED, "table": next_table, "waiting": next_waiting,
		"layouts": [_roll_layout(), _roll_layout()],
	})]
	events.append(_emit({"type": EV_NUMBERING_STARTED}))
	return events


# --- Queries -----------------------------------------------------------------------

func is_second_placer(player_id: int) -> bool:
	return player_id == second_player_id


## Seats that still have to number their tiles.
func waiting_to_number() -> Array[int]:
	var seats: Array[int] = []
	for seat in 2:
		if not players[seat].assigned:
			seats.append(seat)
	return seats


# --- Turn timer ---------------------------------------------------------------------

func turn_seconds() -> int:
	return settings.turn_seconds()


func turn_clock_serial() -> int:
	return sequence if phase == Phase.NUMBERING or phase == Phase.PLACING else -1


# --- Commands -------------------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	match String(command.get("type", "")):
		TIMEOUT:
			return check_timeout(command, actor_id)
		"assign":
			if phase != Phase.NUMBERING:
				return "Not numbering tiles right now."
			var seat: Variant = command.get("player")   # a side
			if typeof(seat) != TYPE_INT or int(seat) < 0 or int(seat) > 1:
				return "Malformed command."
			if actor_id != -1 and side_of(actor_id) != int(seat):
				return "Those aren't your tiles."
			if players[int(seat)].assigned:
				return "Those tiles are already numbered."
			return numbers_problem(command.get("numbers"))
		"place":
			if phase != Phase.PLACING:
				return "Not placing right now."
			if actor_id != -1 and side_of(actor_id) == -1:
				return "You're sitting this match out."
			if actor_id != -1 and side_of(actor_id) != current_player_id:
				return "Not your turn."
			var tile: Variant = command.get("tile")
			if typeof(tile) != TYPE_INT or int(tile) < 0 or int(tile) >= TILE_COUNT:
				return "Malformed move."
			var player := players[current_player_id]
			if not player.knows_tiles() or bool(player.used[int(tile)]):
				return "That tile isn't in your hand."
			if shuffles():
				var position: Variant = command.get("position")
				if typeof(position) != TYPE_INT or int(position) < 0 or int(position) >= player.layout.size():
					return "Say which spot the tile comes from."
				if player.gone[int(position)] or player.layout[int(position)] != color_of_slot(int(tile)):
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
		"assign":
			events = _do_assign(int(command["player"]), command["numbers"])
		"place":
			events = _do_place(int(command["tile"]), int(command.get("position", -1)))
		"next_round":
			events = _begin_next_round()
		"next_match":
			events = _begin_next_match()
		TIMEOUT:
			if phase == Phase.NUMBERING:
				var late := waiting_to_number()
				events = [timed_out_event(late.map(func(side: int) -> int: return table[side]), "Their tiles were numbered at random.")]
				for side in late:
					events.append_array(_do_assign(side, random_numbers(rng)))
			else:
				var player := players[current_player_id]
				var free := player.free_slots()
				events = [timed_out_event([table[current_player_id]], "A random tile was placed for them.")]
				var slot := free[rng.randi_range(0, free.size() - 1)]
				var position := -1
				if shuffles():
					var spots := player.free_positions(color_of_slot(slot))
					position = spots[rng.randi_range(0, spots.size() - 1)] if not spots.is_empty() else -1
				events.append_array(_do_place(slot, position))
	sequence += 1
	return events


func _do_assign(seat: int, numbers: Array) -> Array:
	var events: Array = [_emit({"type": EV_NUMBERS_ASSIGNED, "player_id": seat, "tiles": sorted_numbers(numbers)})]
	if waiting_to_number().is_empty():
		events.append(_start_round(_first_second, _first_reason))
	return events


func _begin_next_round() -> Array:
	var second := second_player_id
	var reason := &"unchanged"
	if settings.get_bool(&"loser_goes_second") and last_winner_id != -1:
		second = 1 - last_winner_id
		reason = &"round_loser"
	return [_start_round(second, reason)]


func _start_round(second: int, reason: StringName) -> Dictionary:
	return _emit({
		"type": EV_ROUND_STARTED,
		"round_number": round_number + 1,
		"first_player_id": 1 - second,
		"second_player_id": second,
		"reason": reason,
	})


func _do_place(slot: int, position: int = -1) -> Array:
	var seat := current_player_id
	var other := 1 - seat
	var color := color_of_slot(slot)
	if not shuffles() or position < 0:
		position = players[seat].last_free(color)
	var events: Array = [_emit({
		"type": EV_TILE_PLACED, "player_id": seat, "color": color, "tile": slot, "position": position,
		"number": int(players[seat].tiles[slot]),
	})]
	if players[other].placed_color == &"":
		events.append(_emit({"type": EV_TURN_CHANGED, "player_id": other}))
		return events

	var numbers := [players[0].placed_number, players[1].placed_number]
	var winner := -1
	if numbers[0] > numbers[1]:
		winner = 0
	elif numbers[1] > numbers[0]:
		winner = 1
	events.append(_emit({"type": EV_ROUND_RESOLVED, "round_number": round_number, "winner_id": winner, "numbers": numbers}))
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


func _match_result() -> int:
	for seat in 2:
		if players[seat].wins >= wins_needed():
			return seat
	if round_number >= TILE_COUNT:
		if players[0].wins != players[1].wins:
			return 0 if players[0].wins > players[1].wins else 1
		return -1
	return NOT_OVER


## Every change goes through here, on the host and on every copy alike.
func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_NUMBERING_STARTED:
			phase = Phase.NUMBERING
		EV_NUMBERS_ASSIGNED:
			players[int(event["player_id"])].assign(event.get("tiles", []))
		EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			second_player_id = int(event["second_player_id"])
			turn_order_reason = StringName(event["reason"])
			current_player_id = int(event["first_player_id"])
			for player in players:
				player.clear_placement()
			phase = Phase.PLACING
		EV_TILE_PLACED:
			players[int(event["player_id"])].place(StringName(event["color"]),
				int(event.get("tile", NO_TILE)), int(event.get("number", NO_TILE)), int(event.get("position", -1)))
		EV_TURN_CHANGED:
			current_player_id = int(event["player_id"])
		EV_ROUND_RESOLVED:
			var winner := int(event["winner_id"])
			var numbers: Array = event["numbers"]
			for seat in 2:
				players[seat].placed_number = int(numbers[seat])   # revealed to everyone
			if winner == -1:
				ties += 1
			else:
				players[winner].wins += 1
			last_winner_id = winner
			history.append({
				"round": round_number,
				"first_player_id": 1 - second_player_id,
				"colors": [players[0].placed_color, players[1].placed_color],
				"numbers": [int(numbers[0]), int(numbers[1])],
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


## Removes another player's numbers, and which tile they placed, until the round reveals the number.
func events_for_player(events: Array, player_id: int) -> Array:
	if sees_everything(player_id):
		return events.duplicate(true)
	var seats: Array = table.duplicate()   # who sits where as these events happen
	var result: Array = []
	for event in events:
		var copy: Dictionary = event.duplicate(true)
		var type := StringName(copy["type"])
		if type == EV_DUEL_STARTED:
			seats = copy["table"].duplicate()
		var side := int(copy.get("player_id", -1))
		var owner: int = int(seats[side]) if side >= 0 and side < 2 else -1
		if owner != player_id:
			if type == EV_NUMBERS_ASSIGNED:
				copy["tiles"] = []
			elif type == EV_TILE_PLACED:
				copy["tile"] = NO_TILE
				copy["number"] = NO_TILE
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
	var seats: Array = []
	for player in players:
		var colors := {}
		for color in player.colors_left:
			colors[String(color)] = int(player.colors_left[color])
		seats.append({
			"tiles": player.tiles.duplicate(),
			"used": player.used.duplicate(),
			"assigned": player.assigned,
			"wins": player.wins,
			"colors_left": colors,
			"placed_color": String(player.placed_color),
			"placed_slot": player.placed_slot,
			"placed_number": player.placed_number,
			"layout": Array(player.layout).map(func(c: StringName) -> String: return String(c)),
			"gone": player.gone.duplicate(),
		})
	var past: Array = []
	for entry in history:
		past.append({
			"round": entry["round"],
			"first_player_id": entry["first_player_id"],
			"colors": [String(entry["colors"][0]), String(entry["colors"][1])],
			"numbers": entry["numbers"].duplicate(),
			"winner_id": entry["winner_id"],
		})
	return {
		"settings": settings.to_dict(),
		"viewer_id": viewer_id,
		"phase": int(phase),
		"round_number": round_number,
		"current_player_id": current_player_id,
		"second_player_id": second_player_id,
		"turn_order_reason": String(turn_order_reason),
		"ties": ties,
		"last_winner_id": last_winner_id,
		"match_winner_id": match_winner_id,
		"players": seats,
		"history": past,
		"first_second": _first_second,
		"first_reason": String(_first_reason),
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


## The same snapshot without what `player_id` (a seat) may not know: the other player's numbers and, until the round
## is decided, which tile they placed and its number. A seat waiting its turn knows nobody's.
func snapshot_for_player(player_id: int) -> Dictionary:
	var data := to_dict()
	data["viewer_id"] = player_id
	if sees_everything(player_id):
		return data
	var revealed := phase == Phase.ROUND_OVER or phase == Phase.MATCH_OVER or phase == Phase.MATCH_DONE
	var mine := side_of(player_id)
	for seat in 2:
		if seat == mine:
			continue
		var hidden: Dictionary = data["players"][seat]
		hidden["tiles"] = []
		hidden["used"] = []
		hidden["placed_slot"] = NO_TILE
		if not revealed:
			hidden["placed_number"] = NO_TILE
	return data


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	viewer_id = int(data["viewer_id"])
	phase = int(data["phase"]) as Phase
	round_number = int(data["round_number"])
	current_player_id = int(data["current_player_id"])
	second_player_id = int(data["second_player_id"])
	turn_order_reason = StringName(data["turn_order_reason"])
	ties = int(data["ties"])
	last_winner_id = int(data["last_winner_id"])
	match_winner_id = int(data["match_winner_id"])
	for seat in 2:
		var saved: Dictionary = data["players"][seat]
		var player := players[seat]
		player.tiles = Array(saved["tiles"]).map(func(n): return int(n))
		player.used = Array(saved["used"]).map(func(u): return bool(u))
		player.assigned = bool(saved["assigned"])
		player.wins = int(saved["wins"])
		player.colors_left = {}
		for color in saved["colors_left"]:
			player.colors_left[StringName(color)] = int(saved["colors_left"][color])
		player.placed_color = StringName(saved["placed_color"])
		player.placed_slot = int(saved["placed_slot"])
		player.placed_number = int(saved["placed_number"])
		player.set_layout(saved.get("layout", SLOT_COLORS))
		var gone: Array = saved.get("gone", [])
		for position in mini(gone.size(), player.gone.size()):
			player.gone[position] = bool(gone[position])
	history = []
	for entry in data["history"]:
		history.append({
			"round": int(entry["round"]),
			"first_player_id": int(entry["first_player_id"]),
			"colors": [StringName(entry["colors"][0]), StringName(entry["colors"][1])],
			"numbers": [int(entry["numbers"][0]), int(entry["numbers"][1])],
			"winner_id": int(entry["winner_id"]),
		})
	_first_second = int(data["first_second"])
	_first_reason = StringName(data["first_reason"])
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
