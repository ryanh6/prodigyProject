class_name EquationTowerGame
extends GameLogic
## The rules of Equation Tower. No UI, no networking.
##
## Sixteen blocks stand on four stands: for each of four numbers (2, 3, 5 and 7 unless the option deals new ones)
## there is a plain purple number, a red "+n", a green "-n" and a yellow "x n". Each round gives a TARGET number and a
## tower HEIGHT. A finished tower is a stand holding exactly HEIGHT blocks, a purple number on top and operators under
## it, that works out to the target, read from the top down with multiplication first (BEDMAS).
##
## A round:
##   OPEN        Anyone who thinks they can build it hits their buzzer (within `buzz_seconds`, 5 minutes by default).
##               Nobody in time: the round ends with no score.
##   DECLARING   The player who buzzed says how many moves they need (DECLARE_SECONDS to answer, or the buzz is
##               withdrawn and the clock carries on).
##   BIDDING     Everyone else has `undercut_seconds` (2 minutes) to buzz and declare FEWER moves. Each lower
##               declaration restarts the clock, and anyone but the current lowest may undercut again. Nobody does:
##   SOLVING     the lowest declarer rearranges the stands using at most that many moves. A move is either
##                 move: a block and everything on top of it go onto another stand (in the same order), or
##                 flip: the top N blocks of a stand (N >= 2) are turned over as one, reversing their order.
##               A finished tower on any stand ends the round at once: +1 (+2 if they undercut someone this round).
##               Running out of moves, giving up or (with the option) running out of time: -1 (-2 if they undercut).
## First to `target_score` points (7) wins.
##
## Rules I chose where the brief didn't say:
##   * The stands carry over from round to round (the option "New towers every round" deals fresh ones).
##   * A target is only ever chosen if it can't be made in 0 or 1 moves, and a simple builder can make it in 2 to 7.
##   * Declarations go from 0 to MAX_DECLARE moves; a declaration of 0 ends the bidding at once (nothing is lower).
##   * The tower is judged the moment it stands, so "check the tower" happens by itself; there is no Done button,
##     only Give up.
##   * Timeouts are commands, sent by the host (seat 0, or the shared device) when its clock runs out, so every copy
##     of the game and every replay agrees on when a phase ended. `clock_serial` makes a late timeout harmless.
##
## Commands:
##   {"type": "buzz", "player": p}
##   {"type": "declare", "player": p, "moves": n}
##   {"type": "move", "player": p, "stand": s, "index": i, "to": t}     (index 0 is the bottom block)
##   {"type": "flip", "player": p, "stand": s, "count": k}
##   {"type": "give_up", "player": p}
##   {"type": "timeout", "serial": clock_serial}                         (host only)
##   {"type": "next_round"}
##
## No secrets: every peer runs the same commands on its own copy (command sync), so the random rounds come from the
## match seed. The stands are owned by the EquationTowerStands model; the arithmetic is EquationTowerSolver's.

enum Phase { OPEN, DECLARING, BIDDING, SOLVING, ROUND_OVER, MATCH_OVER }

const DEFAULT_NUMBERS: Array[int] = [2, 3, 5, 7]
const MIN_HEIGHT := 3
const MAX_HEIGHT := 5
const MAX_DECLARE := 15
const DECLARE_SECONDS := 20
## Targets are drawn from this range, and only if the simple builder makes them in MIN_ROLL_MOVES..MAX_ROLL_MOVES.
const TARGET_MIN := 1
const TARGET_MAX := 99
const MIN_ROLL_MOVES := 2
const MAX_ROLL_MOVES := 7
const ROLL_ATTEMPTS := 30
const ROLL_SAMPLE := 40
## A fresh deal: every stand gets between these many blocks.
const MIN_DEAL := 2
const MAX_DEAL := 6

const OUTCOME_SOLVED := "solved"
const OUTCOME_FAILED := "failed"
const OUTCOME_NO_BUZZ := "no_buzz"

const EV_ROUND_STARTED := &"round_started"
const EV_BUZZED := &"buzzed"
const EV_BUZZ_WITHDRAWN := &"buzz_withdrawn"
const EV_DECLARED := &"declared"
const EV_SOLVING_STARTED := &"solving_started"
const EV_MOVED := &"moved"
const EV_FLIPPED := &"flipped"
const EV_ROUND_ENDED := &"round_ended"
const EV_MATCH_ENDED := &"match_ended"

var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var player_count: int = 2
var phase: Phase = Phase.OPEN
var round_number: int = 0
var numbers: Array[int] = DEFAULT_NUMBERS.duplicate()
var stands_model: EquationTowerStands = EquationTowerStands.new()
var height: int = 4
var target: int = 0
var scores: Array[int] = []
## This round's declarations, in order: {"player", "moves"}. Each is lower than the one before.
var declarations: Array = []
## Who has buzzed and is saying their number (DECLARING), and the phase to go back to if they don't.
var declaring_player: int = -1
var resume_phase: Phase = Phase.OPEN
## The round's builder: who, how many moves they declared, how many they have used, whether they undercut someone.
var solver: int = -1
var allowed_moves: int = 0
var moves_used: int = 0
var stolen: bool = false
## Changes whenever the running clock changes (a new phase, a buzz, a withdrawal). A timeout must name it.
var clock_serial: int = 0
## Changes only when the buzz-in window starts afresh (a new round, a new declaration); a withdrawn buzz resumes it.
var window_serial: int = 0
## The finished round: {"outcome", "player", "change", "stand", "moves_used"}; {} while playing.
var result: Dictionary = {}
## One entry per finished round: {"round", "target", "height", "outcome", "player", "change"}.
var history: Array = []
var winner_ids: Array = []

## The stands, bottom first (a copy).
var stands: Array:
	get: return stands_model.lists()


static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.section("Match") \
		.add_choice(&"target_score", "Points to win", [3, 5, 7, 10], 7, "The first player to reach this many points wins.", "%d points") \
		.add_choice(&"tower_height", "Tower height", [
			{"value": 0, "label": "Random (3 to 5)"}, {"value": 3, "label": "Always 3"},
			{"value": 4, "label": "Always 4"}, {"value": 5, "label": "Always 5"}], 0,
			"How many blocks the finished tower must have.") \
		.section("Clocks") \
		.add_choice(&"buzz_seconds", "Time to buzz in", [
			{"value": 60, "label": "1 minute"}, {"value": 120, "label": "2 minutes"}, {"value": 180, "label": "3 minutes"},
			{"value": 300, "label": "5 minutes"}, {"value": 600, "label": "10 minutes"}], 300,
			"How long everyone has to buzz in once the target is shown. Nobody in time: the round is void.") \
		.add_choice(&"undercut_seconds", "Time to undercut", [
			{"value": 30, "label": "30 seconds"}, {"value": 60, "label": "1 minute"}, {"value": 120, "label": "2 minutes"},
			{"value": 180, "label": "3 minutes"}], 120,
			"After each declaration, how long the others have to buzz in with fewer moves.") \
		.add_choice(&"solve_seconds", "Time to build", [
			{"value": 0, "label": "No limit"}, {"value": 60, "label": "1 minute"}, {"value": 120, "label": "2 minutes"},
			{"value": 180, "label": "3 minutes"}], 0,
			"How long the builder has to make their moves. When it runs out the tower is judged as it stands.") \
		.section("Variants") \
		.add_bool(&"reshuffle_each_round", "New towers every round", false, "Deal the blocks out afresh at the start of every round, instead of carrying the stands over.") \
		.add_bool(&"new_numbers_each_round", "New numbers every round", false, "Every round the blocks carry four new numbers (2 to 9) instead of 2, 3, 5 and 7.") \
		.add_bool(&"show_totals", "Show stand totals", false, "Show what each stand works out to under it (when it is a proper equation).")


# --- Starting -----------------------------------------------------------------------------------------------------

func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	rng.seed = match_seed
	sequence = 0
	player_count = settings.player_count
	scores = []
	for seat in player_count:
		scores.append(0)
	round_number = 0
	history = []
	winner_ids = []
	clock_serial = 0
	window_serial = 0
	numbers = DEFAULT_NUMBERS.duplicate()
	stands_model = EquationTowerStands.new()
	return [_emit(_roll_round(true))]


## The next round's event: numbers, stands (dealt or carried over), height and a fair target. Uses the match's rng, so
## every copy of the game rolls the same round.
func _roll_round(first: bool) -> Dictionary:
	var next_numbers: Array[int] = numbers.duplicate()
	if settings.get_bool(&"new_numbers_each_round"):
		next_numbers = _roll_numbers()
	elif first:
		next_numbers = DEFAULT_NUMBERS.duplicate()
	var lists := stands_model.lists()
	if first or settings.get_bool(&"reshuffle_each_round") or stands_model.total_blocks() != EquationTowerSolver.BLOCK_COUNT:
		lists = _deal()
	var next_height := settings.get_int(&"tower_height")
	if next_height < MIN_HEIGHT:
		next_height = rng.randi_range(MIN_HEIGHT, MAX_HEIGHT)
	return {
		"type": EV_ROUND_STARTED, "round_number": round_number + 1, "numbers": next_numbers,
		"stands": lists, "height": next_height, "target": _roll_target(lists, next_height, next_numbers),
	}


func _roll_numbers() -> Array[int]:
	var pool: Array[int] = [2, 3, 4, 5, 6, 7, 8, 9]
	_shuffle(pool)
	var picked: Array[int] = pool.slice(0, EquationTowerSolver.SLOTS)
	picked.sort()
	return picked


## All 16 blocks, shuffled, on four stands of MIN_DEAL..MAX_DEAL blocks.
func _deal() -> Array:
	var ids: Array = range(EquationTowerSolver.BLOCK_COUNT)
	_shuffle(ids)
	var sizes: Array[int] = []
	for stand in EquationTowerStands.COUNT:
		sizes.append(MIN_DEAL)
	var left := EquationTowerSolver.BLOCK_COUNT - MIN_DEAL * EquationTowerStands.COUNT
	while left > 0:
		var stand := rng.randi() % EquationTowerStands.COUNT
		if sizes[stand] < MAX_DEAL:
			sizes[stand] += 1
			left -= 1
	var lists: Array = []
	var at := 0
	for stand in EquationTowerStands.COUNT:
		lists.append(ids.slice(at, at + sizes[stand]))
		at += sizes[stand]
	return lists


## A target for these stands: not makeable in 0 or 1 moves, and makeable by the greedy builder in
## MIN_ROLL_MOVES..MAX_ROLL_MOVES (or as close to that as the first ROLL_ATTEMPTS candidates come).
func _roll_target(lists: Array, tower_height: int, tower_numbers: Array) -> int:
	var by_value := EquationTowerSolver.towers_by_value(tower_height, tower_numbers, TARGET_MIN, TARGET_MAX)
	var values: Array = by_value.keys()
	values.sort()
	_shuffle(values)
	var fallback := -1
	var fallback_gap := 1 << 30
	for attempt in mini(values.size(), ROLL_ATTEMPTS):
		var value: int = values[attempt]
		if EquationTowerSolver.exact_plan(lists, tower_height, value, tower_numbers, 1) != null:
			continue   # already standing, or one move away
		var codes: PackedInt64Array = by_value[value]
		var cost := 1 << 30
		for sample in mini(codes.size(), ROLL_SAMPLE):
			var tower := EquationTowerSolver.unpack(codes[rng.randi() % codes.size()], tower_height)
			for dest in EquationTowerStands.COUNT:
				cost = mini(cost, EquationTowerSolver.greedy_plan(lists, tower, dest).size())
		if cost >= MIN_ROLL_MOVES and cost <= MAX_ROLL_MOVES:
			return value
		var gap := MIN_ROLL_MOVES - cost if cost < MIN_ROLL_MOVES else cost - MAX_ROLL_MOVES
		if gap < fallback_gap:
			fallback = value
			fallback_gap = gap
	return fallback if fallback >= 0 else int(values[0])


func _shuffle(list: Array) -> void:
	for index in range(list.size() - 1, 0, -1):
		var other := rng.randi() % (index + 1)
		var held: Variant = list[index]
		list[index] = list[other]
		list[other] = held


# --- Queries ------------------------------------------------------------------------------------------------------

func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


func target_score() -> int:
	return settings.get_int(&"target_score")


## The lowest declaration so far this round ({"player", "moves"}), or {}.
func best() -> Dictionary:
	return declarations.back() if not declarations.is_empty() else {}


func best_player() -> int:
	return int(best().get("player", -1))


## The most moves `player`'s declaration may be right now (the least is always 0).
func max_declaration() -> int:
	return int(best()["moves"]) - 1 if not declarations.is_empty() else MAX_DECLARE


## May `player` hit their buzzer now? In OPEN anyone; while bidding anyone but the current lowest, while something
## lower is still possible.
func can_buzz(player: int) -> bool:
	if player < 0 or player >= player_count:
		return false
	match phase:
		Phase.OPEN:
			return true
		Phase.BIDDING:
			return player != best_player() and max_declaration() >= 0
	return false


func moves_left() -> int:
	return maxi(allowed_moves - moves_used, 0)


## How many seconds the running clock has for the current phase (0: no clock).
func clock_seconds() -> int:
	match phase:
		Phase.OPEN:
			return settings.get_int(&"buzz_seconds")
		Phase.BIDDING:
			return settings.get_int(&"undercut_seconds")
		Phase.DECLARING:
			return DECLARE_SECONDS
		Phase.SOLVING:
			return settings.get_int(&"solve_seconds")
	return 0


## What stand `stand` works out to, or EquationTowerSolver.INVALID.
func stand_value(stand: int) -> int:
	return EquationTowerSolver.value_of(stands_model.stands[stand], numbers)


## The stand that is a finished tower right now, or -1.
func solved_stand() -> int:
	return EquationTowerSolver.solved_stand(stands_model.stands, height, target, numbers)


func label_of(id: int) -> String:
	return EquationTowerSolver.label(id, numbers)


# --- Commands -----------------------------------------------------------------------------------------------------

func validate(command: Dictionary, actor_id: int) -> String:
	var kind := String(command.get("type", ""))
	match kind:
		"next_round":
			return "" if phase == Phase.ROUND_OVER else "The round isn't over."
		"timeout":
			if actor_id != -1 and actor_id != 0:
				return "Only the host keeps the clock."
			if not (command.get("serial") is int) or int(command["serial"]) != clock_serial:
				return "That clock has already stopped."
			if clock_seconds() <= 0:
				return "There is no clock running."
			return ""
		"buzz", "declare", "move", "flip", "give_up":
			pass
		_:
			return "Unknown command."
	var player: Variant = command.get("player")
	if not (player is int) or player < 0 or player >= player_count:
		return "Malformed command."
	if actor_id != -1 and actor_id != player:
		return "That isn't you."
	match kind:
		"buzz":
			if phase != Phase.OPEN and phase != Phase.BIDDING:
				return "You can't buzz in now."
			if not can_buzz(player):
				return "You already hold the lowest number." if player == best_player() else "Nobody can go lower than 0."
		"declare":
			if phase != Phase.DECLARING or declaring_player != player:
				return "You haven't buzzed in."
			var moves: Variant = command.get("moves")
			if not (moves is int):
				return "Malformed declaration."
			if moves < 0 or moves > max_declaration():
				return "Say between 0 and %d moves." % max_declaration()
		"move", "flip", "give_up":
			if phase != Phase.SOLVING or solver != player:
				return "It isn't your turn to build."
			if kind == "give_up":
				return ""
			if moves_left() <= 0:
				return "You have no moves left."
			for key in (["stand", "index", "to"] if kind == "move" else ["stand", "count"]):
				if not (command.get(key) is int):
					return "Malformed move."
			if kind == "move":
				return stands_model.can_move(command["stand"], command["index"], command["to"])
			return stands_model.can_flip(command["stand"], command["count"])
	return ""


func execute(command: Dictionary) -> Array:
	var events: Array = []
	match String(command.get("type", "")):
		"buzz":
			events.append(_emit({"type": EV_BUZZED, "player_id": int(command["player"])}))
		"declare":
			events.append(_emit({"type": EV_DECLARED, "player_id": int(command["player"]), "moves": int(command["moves"])}))
			if max_declaration() < 0:   # a 0: nobody can go lower, so the bidding is over
				events.append_array(_start_solving())
		"move":
			var stand := int(command["stand"])
			var index := int(command["index"])
			events.append(_emit({
				"type": EV_MOVED, "player_id": solver, "stand": stand, "index": index, "to": int(command["to"]),
				"blocks": stands_model.stands[stand].slice(index),
			}))
			events.append_array(_after_move())
		"flip":
			var stand := int(command["stand"])
			var count := int(command["count"])
			events.append(_emit({"type": EV_FLIPPED, "player_id": solver, "stand": stand, "count": count}))
			events.append_array(_after_move())
		"give_up":
			events.append_array(_end_round(OUTCOME_FAILED))
		"timeout":
			match phase:
				Phase.OPEN:
					events.append_array(_end_round(OUTCOME_NO_BUZZ))
				Phase.DECLARING:
					events.append(_emit({"type": EV_BUZZ_WITHDRAWN, "player_id": declaring_player}))
				Phase.BIDDING:
					events.append_array(_start_solving())
				Phase.SOLVING:
					events.append_array(_end_round(OUTCOME_SOLVED if solved_stand() >= 0 else OUTCOME_FAILED))
		"next_round":
			events.append(_emit(_roll_round(false)))
	sequence += 1
	return events


func _start_solving() -> Array:
	var lowest := best()
	var events: Array = [_emit({
		"type": EV_SOLVING_STARTED, "player_id": int(lowest["player"]), "moves": int(lowest["moves"]),
		"stolen": declarations.size() > 1,
	})]
	if allowed_moves == 0:   # nothing to do: judge the stands as they are
		events.append_array(_end_round(OUTCOME_SOLVED if solved_stand() >= 0 else OUTCOME_FAILED))
	return events


## After a move: a finished tower wins at once; otherwise running out of moves loses.
func _after_move() -> Array:
	if solved_stand() >= 0:
		return _end_round(OUTCOME_SOLVED)
	if moves_left() <= 0:
		return _end_round(OUTCOME_FAILED)
	return []


func _end_round(outcome: String) -> Array:
	var change := 0
	if outcome != OUTCOME_NO_BUZZ:
		change = (2 if stolen else 1) * (1 if outcome == OUTCOME_SOLVED else -1)
	var events: Array = [_emit({
		"type": EV_ROUND_ENDED, "round_number": round_number, "outcome": outcome,
		"player_id": solver if outcome != OUTCOME_NO_BUZZ else -1, "change": change,
		"stand": solved_stand() if outcome == OUTCOME_SOLVED else -1, "moves_used": moves_used,
	})]
	var leaders: Array = []
	for seat in player_count:
		if scores[seat] >= target_score():
			leaders.append(seat)
	if not leaders.is_empty():
		events.append(_emit({"type": EV_MATCH_ENDED, "winner_ids": leaders}))
	return events


## Every change of state goes through here.
func _emit(event: Dictionary) -> Dictionary:
	_apply(event)
	return event


func _apply(event: Dictionary) -> void:
	match StringName(event["type"]):
		EV_ROUND_STARTED:
			round_number = int(event["round_number"])
			numbers.assign(Array(event["numbers"]).map(func(n): return int(n)))
			stands_model.set_lists(event["stands"])
			height = int(event["height"])
			target = int(event["target"])
			declarations = []
			declaring_player = -1
			resume_phase = Phase.OPEN
			solver = -1
			allowed_moves = 0
			moves_used = 0
			stolen = false
			result = {}
			phase = Phase.OPEN
			clock_serial += 1
			window_serial += 1
		EV_BUZZED:
			resume_phase = phase
			declaring_player = int(event["player_id"])
			phase = Phase.DECLARING
			clock_serial += 1
		EV_BUZZ_WITHDRAWN:
			declaring_player = -1
			phase = resume_phase
			clock_serial += 1
		EV_DECLARED:
			declarations.append({"player": int(event["player_id"]), "moves": int(event["moves"])})
			declaring_player = -1
			phase = Phase.BIDDING
			clock_serial += 1
			window_serial += 1
		EV_SOLVING_STARTED:
			solver = int(event["player_id"])
			allowed_moves = int(event["moves"])
			moves_used = 0
			stolen = bool(event["stolen"])
			phase = Phase.SOLVING
			clock_serial += 1
		EV_MOVED:
			stands_model.move(int(event["stand"]), int(event["index"]), int(event["to"]))
			moves_used += 1
		EV_FLIPPED:
			stands_model.flip(int(event["stand"]), int(event["count"]))
			moves_used += 1
		EV_ROUND_ENDED:
			var player := int(event["player_id"])
			if player >= 0:
				scores[player] += int(event["change"])
			result = {
				"outcome": String(event["outcome"]), "player": player, "change": int(event["change"]),
				"stand": int(event["stand"]), "moves_used": int(event["moves_used"]),
			}
			history.append({
				"round": round_number, "target": target, "height": height, "outcome": result["outcome"],
				"player": player, "change": result["change"],
			})
			phase = Phase.ROUND_OVER
			clock_serial += 1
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
		"numbers": numbers.duplicate(),
		"stands": stands_model.to_dict(),
		"height": height,
		"target": target,
		"scores": scores.duplicate(),
		"declarations": declarations.duplicate(true),
		"declaring_player": declaring_player,
		"resume_phase": int(resume_phase),
		"solver": solver,
		"allowed_moves": allowed_moves,
		"moves_used": moves_used,
		"stolen": stolen,
		"clock_serial": clock_serial,
		"window_serial": window_serial,
		"result": result.duplicate(),
		"history": history.duplicate(true),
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
	numbers.assign(Array(data["numbers"]).map(func(n): return int(n)))
	stands_model = EquationTowerStands.from_dict(data["stands"])
	height = int(data["height"])
	target = int(data["target"])
	scores.assign(Array(data["scores"]).map(func(n): return int(n)))
	declarations = []
	for entry in data["declarations"]:
		declarations.append({"player": int(entry["player"]), "moves": int(entry["moves"])})
	declaring_player = int(data["declaring_player"])
	resume_phase = int(data["resume_phase"]) as Phase
	solver = int(data["solver"])
	allowed_moves = int(data["allowed_moves"])
	moves_used = int(data["moves_used"])
	stolen = bool(data["stolen"])
	clock_serial = int(data["clock_serial"])
	window_serial = int(data["window_serial"])
	var saved: Dictionary = data["result"]
	result = {}
	if not saved.is_empty():
		result = {
			"outcome": String(saved["outcome"]), "player": int(saved["player"]), "change": int(saved["change"]),
			"stand": int(saved["stand"]), "moves_used": int(saved["moves_used"]),
		}
	history = []
	for entry in data["history"]:
		history.append({
			"round": int(entry["round"]), "target": int(entry["target"]), "height": int(entry["height"]),
			"outcome": String(entry["outcome"]), "player": int(entry["player"]), "change": int(entry["change"]),
		})
	winner_ids = Array(data["winner_ids"]).map(func(id): return int(id))
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	sequence = int(data["sequence"])
