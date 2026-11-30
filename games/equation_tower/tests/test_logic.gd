extends SceneTree
## Equation Tower's rules, solver and stands model, headless:
##   godot --headless --path . --script games/equation_tower/tests/test_logic.gd

var failures: int = 0
const N := EquationTowerSolver.Kind.NUMBER
const ADD := EquationTowerSolver.Kind.ADD
const SUB := EquationTowerSolver.Kind.SUB
const MUL := EquationTowerSolver.Kind.MUL
const NUMS := [2, 3, 5, 7]


func _init() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition


## A block by kind and number (2, 3, 5 or 7).
func b(kind: int, number: int) -> int:
	return EquationTowerSolver.block_id(kind, NUMS.find(number))


func new_game(overrides: Dictionary = {}, seed_value: int = 7, players: int = 3) -> EquationTowerGame:
	var settings := TestSettings.of(&"equation_tower", overrides)
	settings.set_value(SettingsSchema.PLAYERS_KEY, players)
	var game := EquationTowerGame.new()
	game.start_match(settings, seed_value)
	return game


## Runs a command as `actor` (default: the shared device) and returns its events; fails the test if it is refused.
func run_command(game: EquationTowerGame, command: Dictionary, actor: int = -1) -> Array:
	var problem := game.validate(command, actor)
	if problem != "":
		check(false, "command refused: %s (%s)" % [str(command), problem])
		return []
	return game.execute(command)


func types(events: Array) -> Array:
	return events.map(func(event: Dictionary) -> StringName: return StringName(event["type"]))


## Puts a known position on the table: these stands (bottom first), this target and height.
func set_table(game: EquationTowerGame, lists: Array, target: int, height: int) -> void:
	game.stands_model.set_lists(lists)
	game.target = target
	game.height = height
	game.numbers.assign(NUMS)


func run() -> void:
	_test_arithmetic()
	_test_stands_model()
	_test_solver()
	_test_round_setup()
	_test_buzzing_and_declaring()
	_test_building_and_scoring()
	_test_timeouts()
	_test_match_end_and_snapshots()
	_test_random_matches()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _test_arithmetic() -> void:
	print("# reading a tower: from the top, multiplication first")
	# The reference picture's first stand: 7 on top, then +3, x7, -3 (bottom first below).
	var reference := [b(SUB, 3), b(MUL, 7), b(ADD, 3), b(N, 7)]
	check(EquationTowerSolver.value_of(reference, NUMS) == 25, "7 + 3 x 7 - 3 = 25 (BEDMAS, not 67)")
	check(EquationTowerSolver.equation_text(reference, NUMS) == "7 + 3 × 7 − 3", "written top first: " + EquationTowerSolver.equation_text(reference, NUMS))
	check(EquationTowerSolver.value_of([b(ADD, 2), b(MUL, 3), b(N, 7)], NUMS) == 23, "7 x 3 + 2 = 23")
	check(EquationTowerSolver.value_of([b(MUL, 5), b(ADD, 3), b(N, 2)], NUMS) == 17, "2 + 3 x 5 = 17")
	check(EquationTowerSolver.value_of([b(MUL, 5), b(SUB, 3), b(N, 7)], NUMS) == -8, "7 - 3 x 5 = -8")
	check(EquationTowerSolver.value_of([b(MUL, 2), b(MUL, 3), b(N, 5)], NUMS) == 30, "5 x 3 x 2 = 30")
	check(EquationTowerSolver.value_of([b(N, 3)], NUMS) == 3, "a lone number is itself")
	check(EquationTowerSolver.value_of([b(N, 3), b(ADD, 2)], NUMS) == EquationTowerSolver.INVALID, "an operator on top is not an equation")
	check(EquationTowerSolver.value_of([b(N, 3), b(ADD, 2), b(N, 5)], NUMS) == EquationTowerSolver.INVALID, "a number under the top is not an equation")
	check(EquationTowerSolver.value_of([], NUMS) == EquationTowerSolver.INVALID, "an empty stand is not an equation")
	check(EquationTowerSolver.label(b(MUL, 7), NUMS) == "×7" and EquationTowerSolver.label(b(SUB, 2), NUMS) == "−2" \
		and EquationTowerSolver.label(b(ADD, 5), NUMS) == "+5" and EquationTowerSolver.label(b(N, 3), NUMS) == "3", "labels: 3, +5, −2, ×7")
	check(EquationTowerSolver.label(b(N, 3), [4, 6, 8, 9]) == "6", "the round's numbers decide what a block says")
	check(EquationTowerSolver.is_goal(reference, 4, 25, NUMS) and not EquationTowerSolver.is_goal(reference, 3, 25, NUMS), "a finished tower must be exactly the height")


func _test_stands_model() -> void:
	print("# the stands and the two moves")
	var model := EquationTowerStands.new([[1, 2, 3, 4], [5], [], [6, 7]])
	check(model.can_move(0, 1, 2) == "" and model.can_move(0, 1, 0) != "" and model.can_move(0, 9, 2) != "", "a move needs a block and a different stand")
	var moved := model.move(0, 1, 3)
	check(moved == [2, 3, 4] and model.blocks(0) == [1] and model.blocks(3) == [6, 7, 2, 3, 4], "a move takes the block and everything above it, in order, onto the top")
	model.flip(3, 3)
	check(model.blocks(3) == [6, 7, 4, 3, 2], "a flip reverses the top blocks")
	check(model.can_flip(3, 1) != "" and model.can_flip(3, 6) != "" and model.can_flip(3, 5) == "", "a flip is 2 or more blocks, from the top")
	model.flip(3, 5)
	check(model.blocks(3) == [2, 3, 4, 7, 6], "the whole stand can flip")
	check(model.move(1, 0, 2) == [5] and model.height(1) == 0, "moving the bottom block moves the whole stand")
	check(model.find(4) == [3, 2] and model.find(99) == [-1, -1], "find")
	var copy := EquationTowerStands.from_dict(model.to_dict())
	check(copy.lists() == model.lists(), "the stands round-trip")
	var lists := model.lists()
	lists[0].append(42)
	check(model.blocks(0) == [1], "lists() is a copy")


func _test_solver() -> void:
	print("# towers, plans and the exhaustive search")
	var towers := EquationTowerSolver.towers_for(25, 4, NUMS)
	check(towers.any(func(t: Array) -> bool: return t == [b(SUB, 3), b(MUL, 7), b(ADD, 3), b(N, 7)]), "every 4-high tower making 25 includes the picture's one")
	check(towers.all(func(t: Array) -> bool: return EquationTowerSolver.is_goal(t, 4, 25, NUMS)), "...and all %d of them make 25" % towers.size())
	var by_value := EquationTowerSolver.towers_by_value(3, NUMS, -1000, 1000)
	var total := 0
	for value in by_value:
		total += by_value[value].size()
	check(total == 4 * 12 * 11, "every 3-high tower: 4 numbers x 12 x 11 operators")
	# The picture: stand 1 already makes 25 in 4 blocks, so it is already built.
	var picture := [[b(SUB, 3), b(MUL, 7), b(ADD, 3), b(N, 7)], [b(ADD, 2), b(N, 2), b(SUB, 5), b(MUL, 3), b(ADD, 7)],
		[b(N, 3), b(ADD, 5), b(MUL, 2), b(SUB, 2)], [b(SUB, 7), b(MUL, 5), b(N, 5)]]
	check(EquationTowerSolver.solved_stand(picture, 4, 25, NUMS) == 0, "the picture's first stand is already a 25")
	check(EquationTowerSolver.best_plan(picture, 4, 25, NUMS) == [], "a standing tower needs no moves")
	# Read from the top, stand 0 is +3 x7 7 (not an equation); turned over it is 7 x7 +3 = 52.
	var one_flip := [[b(N, 7), b(MUL, 7), b(ADD, 3)], [b(SUB, 3)], [], []]
	var flip_plan: Variant = EquationTowerSolver.exact_plan(one_flip, 3, 52, NUMS, 2)
	check(flip_plan is Array and (flip_plan as Array).size() == 1 and String(flip_plan[0]["type"]) == "flip", "a single flip is found: %s" % str(flip_plan))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var all_valid := true
	var exact_never_longer := true
	var worst := 0
	for trial in 40:
		var game := new_game({}, 1000 + trial)
		var plan: Variant = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers, 2, 100000)
		var greedy: Variant = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers, 0, 100000)
		var state := EquationTowerSolver.copy_stands(game.stands)
		for step in plan:
			EquationTowerSolver.apply(state, step)
		all_valid = all_valid and EquationTowerSolver.solved_stand(state, game.height, game.target, game.numbers) >= 0
		exact_never_longer = exact_never_longer and (plan as Array).size() <= (greedy as Array).size()
		worst = maxi(worst, (plan as Array).size())
	check(all_valid, "40 random rounds: every plan really builds the tower")
	check(exact_never_longer, "the search never makes a plan longer than the greedy builder's")
	check(worst <= EquationTowerGame.MAX_ROLL_MOVES, "no plan longer than %d moves (worst %d)" % [EquationTowerGame.MAX_ROLL_MOVES, worst])
	# A plan's every move is legal on the way (checked through the real model).
	var game := new_game({}, 77)
	var plan2: Array = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers, 2)
	var legal := true
	for step in plan2:
		if String(step["type"]) == "move":
			legal = legal and game.stands_model.can_move(int(step["stand"]), int(step["index"]), int(step["to"])) == ""
			game.stands_model.move(int(step["stand"]), int(step["index"]), int(step["to"]))
		else:
			legal = legal and game.stands_model.can_flip(int(step["stand"]), int(step["count"])) == ""
			game.stands_model.flip(int(step["stand"]), int(step["count"]))
	check(legal and game.solved_stand() >= 0, "every step of a plan is a legal move on the real stands")


func _test_round_setup() -> void:
	print("# a round: a fair target on random stands")
	var fair := true
	var heights := {}
	for seed_value in 30:
		var game := new_game({}, seed_value)
		heights[game.height] = true
		var blocks: Array = []
		for stand in game.stands:
			fair = fair and stand.size() >= EquationTowerGame.MIN_DEAL and stand.size() <= EquationTowerGame.MAX_DEAL
			blocks.append_array(stand)
		blocks.sort()
		fair = fair and blocks == range(16)
		fair = fair and game.target >= EquationTowerGame.TARGET_MIN and game.target <= EquationTowerGame.TARGET_MAX
		fair = fair and EquationTowerSolver.exact_plan(game.stands, game.height, game.target, game.numbers, 1) == null
		fair = fair and game.phase == EquationTowerGame.Phase.OPEN and game.numbers == EquationTowerGame.DEFAULT_NUMBERS
	check(fair, "30 deals: all 16 blocks on stands of 2-6, the numbers 2 3 5 7, a target in 1-99 that takes 2 or more moves")
	check(heights.size() == 3, "random heights cover 3, 4 and 5")
	check(new_game({"tower_height": 4}, 3).height == 4 and new_game({"tower_height": 5}, 3).height == 5, "a fixed height option")
	var a := new_game({}, 42)
	var b2 := new_game({}, 42)
	check(a.stands == b2.stands and a.target == b2.target and a.height == b2.height, "the same seed rolls the same round (every peer agrees)")
	var numbers := new_game({"new_numbers_each_round": true}, 9)
	check(numbers.numbers.size() == 4 and numbers.numbers.all(func(n: int) -> bool: return n >= 2 and n <= 9), "new numbers: four from 2 to 9 (%s)" % str(numbers.numbers))


func _test_buzzing_and_declaring() -> void:
	print("# buzzing in and declaring")
	var game := new_game()
	check(game.can_buzz(0) and game.can_buzz(2), "anyone may buzz while the window is open")
	check(game.validate({"type": "buzz", "player": 1}, 2) != "", "you can't buzz for someone else")
	check(game.validate({"type": "declare", "player": 1, "moves": 3}, -1) != "", "you can't declare without buzzing")
	var events := run_command(game, {"type": "buzz", "player": 1})
	check(types(events) == [EquationTowerGame.EV_BUZZED] and game.phase == EquationTowerGame.Phase.DECLARING and game.declaring_player == 1, "a buzz gives that player the floor")
	check(game.validate({"type": "buzz", "player": 0}, -1) != "", "nobody else can buzz while they declare")
	check(game.validate({"type": "declare", "player": 0, "moves": 3}, -1) != "", "only the one who buzzed declares")
	check(game.validate({"type": "declare", "player": 1, "moves": 16}, -1) != "" and game.validate({"type": "declare", "player": 1, "moves": -1}, -1) != "", "a declaration is 0 to 15 moves")
	var window := game.window_serial
	run_command(game, {"type": "declare", "player": 1, "moves": 5})
	check(game.phase == EquationTowerGame.Phase.BIDDING and game.best_player() == 1 and int(game.best()["moves"]) == 5, "declared: 5 moves, now the others may undercut")
	check(game.window_serial == window + 1, "a declaration restarts the window clock")
	check(not game.can_buzz(1) and game.can_buzz(0), "the lowest declarer can't undercut themselves")
	run_command(game, {"type": "buzz", "player": 0})
	check(game.validate({"type": "declare", "player": 0, "moves": 5}, -1) != "" and game.validate({"type": "declare", "player": 0, "moves": 4}, -1) == "", "an undercut must be lower")
	run_command(game, {"type": "declare", "player": 0, "moves": 3})
	check(game.best_player() == 0 and game.can_buzz(1), "undercut: the first declarer may now go lower again")
	run_command(game, {"type": "buzz", "player": 1})
	events = run_command(game, {"type": "declare", "player": 1, "moves": 0})
	check(types(events) == [EquationTowerGame.EV_DECLARED, EquationTowerGame.EV_SOLVING_STARTED, EquationTowerGame.EV_ROUND_ENDED], "a 0 ends the bidding and is judged at once")
	check(game.result["outcome"] == EquationTowerGame.OUTCOME_FAILED and game.scores[1] == -2, "...a 0 when nothing stands is a failed undercut: -2")


func _test_building_and_scoring() -> void:
	print("# building, and the score")
	# The tower 7 x 7 + 3 (52) is one flip away on stand 0; a decoy elsewhere.
	var game := new_game()
	set_table(game, [[b(N, 7), b(MUL, 7), b(ADD, 3)], [b(SUB, 3), b(N, 2)], [b(N, 5)], [b(ADD, 2)]], 52, 3)
	run_command(game, {"type": "buzz", "player": 2})
	run_command(game, {"type": "declare", "player": 2, "moves": 2})
	check(game.validate({"type": "move", "player": 2, "stand": 0, "index": 0, "to": 1}, 2) != "", "nobody builds while the bidding is open")
	var events := run_command(game, {"type": "timeout", "serial": game.clock_serial}, 0)
	check(types(events) == [EquationTowerGame.EV_SOLVING_STARTED] and game.solver == 2 and game.allowed_moves == 2 and not game.stolen, "the clock runs out: the lowest declarer builds")
	check(game.validate({"type": "flip", "player": 1, "stand": 0, "count": 3}, 1) != "", "only the builder moves blocks")
	check(game.validate({"type": "flip", "player": 2, "stand": 0, "count": 1}, 2) != "", "a flip of one block is refused")
	events = run_command(game, {"type": "move", "player": 2, "stand": 3, "index": 0, "to": 2}, 2)
	check(types(events) == [EquationTowerGame.EV_MOVED] and events[0]["blocks"] == [b(ADD, 2)] and game.moves_used == 1, "a move that finishes nothing uses a move")
	events = run_command(game, {"type": "flip", "player": 2, "stand": 0, "count": 3}, 2)
	check(types(events) == [EquationTowerGame.EV_FLIPPED, EquationTowerGame.EV_ROUND_ENDED], "the flip finishes the tower: the round ends at once")
	check(game.result["outcome"] == EquationTowerGame.OUTCOME_SOLVED and game.result["stand"] == 0 and game.scores[2] == 1, "built: +1")
	check(game.phase == EquationTowerGame.Phase.ROUND_OVER and game.history.size() == 1, "the round is over and recorded")

	# A stolen round: +2 when built, -2 when not.
	game = new_game()
	set_table(game, [[b(N, 7), b(MUL, 7), b(ADD, 3)], [b(SUB, 3)], [], [b(ADD, 2)]], 52, 3)
	run_command(game, {"type": "buzz", "player": 0})
	run_command(game, {"type": "declare", "player": 0, "moves": 4})
	run_command(game, {"type": "buzz", "player": 1})
	run_command(game, {"type": "declare", "player": 1, "moves": 1})
	run_command(game, {"type": "timeout", "serial": game.clock_serial})
	check(game.stolen and game.solver == 1, "an undercut builder is stealing")
	run_command(game, {"type": "flip", "player": 1, "stand": 0, "count": 3}, 1)
	check(game.scores[1] == 2 and game.scores[0] == 0, "a steal built: +2 (the one undercut loses nothing)")

	game = new_game()
	set_table(game, [[b(N, 7), b(MUL, 7), b(ADD, 3)], [b(SUB, 3)], [], [b(ADD, 2)]], 52, 3)
	run_command(game, {"type": "buzz", "player": 0})
	run_command(game, {"type": "declare", "player": 0, "moves": 4})
	run_command(game, {"type": "buzz", "player": 2})
	run_command(game, {"type": "declare", "player": 2, "moves": 1})
	run_command(game, {"type": "timeout", "serial": game.clock_serial})
	var ended := run_command(game, {"type": "move", "player": 2, "stand": 3, "index": 0, "to": 2}, 2)
	check(types(ended).has(EquationTowerGame.EV_ROUND_ENDED) and game.result["outcome"] == EquationTowerGame.OUTCOME_FAILED, "out of moves without a tower: failed")
	check(game.scores[2] == -2, "a failed steal: -2")

	game = new_game()
	run_command(game, {"type": "buzz", "player": 1})
	run_command(game, {"type": "declare", "player": 1, "moves": 5})
	run_command(game, {"type": "timeout", "serial": game.clock_serial})
	run_command(game, {"type": "give_up", "player": 1}, 1)
	check(game.result["outcome"] == EquationTowerGame.OUTCOME_FAILED and game.scores[1] == -1, "giving up: -1")
	check(game.validate({"type": "next_round"}, -1) == "", "then the next round may start")
	var round_before := game.round_number
	var stands_before := game.stands
	run_command(game, {"type": "next_round"})
	check(game.round_number == round_before + 1 and game.phase == EquationTowerGame.Phase.OPEN and game.declarations.is_empty(), "the next round starts open")
	check(game.stands == stands_before, "the stands carry over from round to round")
	var reshuffled := new_game({"reshuffle_each_round": true}, 8)
	var first := reshuffled.stands
	run_command(reshuffled, {"type": "buzz", "player": 0})
	run_command(reshuffled, {"type": "declare", "player": 0, "moves": 3})
	run_command(reshuffled, {"type": "timeout", "serial": reshuffled.clock_serial})
	run_command(reshuffled, {"type": "give_up", "player": 0}, 0)
	run_command(reshuffled, {"type": "next_round"})
	check(reshuffled.stands != first, "the option deals new stands every round")


func _test_timeouts() -> void:
	print("# clocks: timeouts are the host's commands")
	var game := new_game()
	check(game.clock_seconds() == 300, "five minutes to buzz in by default")
	check(game.validate({"type": "timeout", "serial": game.clock_serial}, 2) != "", "a guest can't stop the clock")
	check(game.validate({"type": "timeout", "serial": game.clock_serial - 1}, 0) != "", "a stale timeout is refused")
	run_command(game, {"type": "buzz", "player": 2})
	check(game.clock_seconds() == EquationTowerGame.DECLARE_SECONDS, "20 seconds to declare")
	var window := game.window_serial
	var events := run_command(game, {"type": "timeout", "serial": game.clock_serial}, 0)
	check(types(events) == [EquationTowerGame.EV_BUZZ_WITHDRAWN] and game.phase == EquationTowerGame.Phase.OPEN, "no number in time: the buzz is withdrawn")
	check(game.window_serial == window, "...and the buzz-in clock carries on (it doesn't start again)")
	events = run_command(game, {"type": "timeout", "serial": game.clock_serial}, 0)
	check(game.result["outcome"] == EquationTowerGame.OUTCOME_NO_BUZZ and game.scores == [0, 0, 0], "nobody buzzes in time: a void round, no points")
	run_command(game, {"type": "next_round"})
	run_command(game, {"type": "buzz", "player": 0})
	run_command(game, {"type": "declare", "player": 0, "moves": 4})
	check(game.clock_seconds() == 120, "two minutes to undercut by default")
	run_command(game, {"type": "timeout", "serial": game.clock_serial})
	check(game.clock_seconds() == 0 and game.validate({"type": "timeout", "serial": game.clock_serial}, 0) != "", "no building clock unless the option is on")
	var timed := new_game({"solve_seconds": 60})
	run_command(timed, {"type": "buzz", "player": 0})
	run_command(timed, {"type": "declare", "player": 0, "moves": 4})
	run_command(timed, {"type": "timeout", "serial": timed.clock_serial})
	check(timed.clock_seconds() == 60, "with the option the builder has a clock")
	run_command(timed, {"type": "timeout", "serial": timed.clock_serial}, 0)
	check(timed.result["outcome"] == EquationTowerGame.OUTCOME_FAILED and timed.scores[0] == -1, "the building clock runs out: judged as it stands")


func _test_match_end_and_snapshots() -> void:
	print("# the match ends at the target score; snapshots")
	var game := new_game({"target_score": 3})
	set_table(game, [[b(N, 7), b(MUL, 7), b(ADD, 3)], [b(SUB, 3)], [], [b(ADD, 2)]], 52, 3)
	game.scores[1] = 2
	run_command(game, {"type": "buzz", "player": 1})
	run_command(game, {"type": "declare", "player": 1, "moves": 1})
	run_command(game, {"type": "timeout", "serial": game.clock_serial})
	var events := run_command(game, {"type": "flip", "player": 1, "stand": 0, "count": 3}, 1)
	check(types(events).has(EquationTowerGame.EV_MATCH_ENDED) and game.is_match_over() and game.winner_ids == [1], "reaching the target score wins the match")
	check(game.validate({"type": "next_round"}, -1) != "", "nothing after the match")

	var mid := new_game({}, 21)
	run_command(mid, {"type": "buzz", "player": 0})
	run_command(mid, {"type": "declare", "player": 0, "moves": 6})
	var copy := EquationTowerGame.new()
	copy.from_dict(mid.to_dict())
	check(copy.to_dict() == mid.to_dict(), "a snapshot mid-bidding round-trips")
	run_command(mid, {"type": "timeout", "serial": mid.clock_serial})
	run_command(copy, {"type": "timeout", "serial": copy.clock_serial})
	run_command(mid, {"type": "give_up", "player": 0}, 0)
	run_command(copy, {"type": "give_up", "player": 0}, 0)
	run_command(mid, {"type": "next_round"})
	run_command(copy, {"type": "next_round"})
	check(copy.to_dict() == mid.to_dict(), "...and a restored copy rolls the same next round")


## Whole matches with random (but legal) play, through validate/execute: invariants hold all the way.
func _test_random_matches() -> void:
	print("# random matches")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var all_finished := true
	var invariants := true
	var replay_same := true
	var rounds := 0
	for match_index in 5:
		var players := 2 + match_index
		var game := new_game({"target_score": 3, "tower_height": 3 + match_index % 2}, 500 + match_index, players)
		var mirror := new_game({"target_score": 3, "tower_height": 3 + match_index % 2}, 500 + match_index, players)
		var steps := 0
		_plan_round = -1
		while not game.is_match_over() and steps < 2000:
			steps += 1
			var command := _random_command(game, rng)
			var actor := int(command.get("player", -1))
			if command["type"] == "timeout" or command["type"] == "next_round":
				actor = 0
			if game.validate(command, actor) != "":
				continue
			game.execute(command)
			mirror.execute(command)
			var count := 0
			for stand in game.stands:
				count += stand.size()
			invariants = invariants and count == 16 and game.moves_used <= game.allowed_moves
		rounds += game.round_number
		all_finished = all_finished and game.is_match_over()
		replay_same = replay_same and mirror.to_dict() == game.to_dict()
	check(all_finished, "5 matches of 2 to 6 players all finish (%d rounds)" % rounds)
	check(invariants, "16 blocks always on the stands; never more moves than declared")
	check(replay_same, "replaying the same commands gives the same game (command sync)")


var _plan: Array = []      # the random players' plan for the current round, computed once
var _plan_round: int = -1


func _round_plan(game: EquationTowerGame, rng: RandomNumberGenerator) -> Array:
	if _plan_round != game.round_number:
		_plan_round = game.round_number
		var plan: Variant = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers, 0, 30, rng)
		_plan = plan if plan != null else []
	return _plan


## Mostly sensible (declare about what the greedy builder needs, then follow it), sometimes not.
func _random_command(game: EquationTowerGame, rng: RandomNumberGenerator) -> Dictionary:
	match game.phase:
		EquationTowerGame.Phase.OPEN, EquationTowerGame.Phase.BIDDING:
			var who: Array = range(game.player_count).filter(func(seat: int) -> bool: return game.can_buzz(seat))
			if who.is_empty() or rng.randf() < (0.1 if game.phase == EquationTowerGame.Phase.OPEN else 0.6):
				return {"type": "timeout", "serial": game.clock_serial}
			return {"type": "buzz", "player": who[rng.randi() % who.size()]}
		EquationTowerGame.Phase.DECLARING:
			if rng.randf() < 0.05:
				return {"type": "timeout", "serial": game.clock_serial}
			var moves := _round_plan(game, rng).size() + rng.randi_range(0, 1)
			if rng.randf() < 0.2:
				moves = rng.randi_range(0, EquationTowerGame.MAX_DECLARE)
			return {"type": "declare", "player": game.declaring_player, "moves": clampi(moves, 0, game.max_declaration())}
		EquationTowerGame.Phase.SOLVING:
			var plan := _round_plan(game, rng)
			if game.moves_used < plan.size() and rng.randf() < 0.95:
				var step: Dictionary = plan[game.moves_used].duplicate()
				step["player"] = game.solver
				return step
			if rng.randf() < 0.2:
				return {"type": "give_up", "player": game.solver}
			var stand := rng.randi() % 4
			var size := game.stands_model.height(stand)
			if size >= 2 and rng.randf() < 0.4:
				return {"type": "flip", "player": game.solver, "stand": stand, "count": rng.randi_range(2, size)}
			return {"type": "move", "player": game.solver, "stand": stand, "index": rng.randi_range(0, maxi(size - 1, 0)), "to": (stand + 1 + rng.randi() % 3) % 4}
	return {"type": "next_round"}
