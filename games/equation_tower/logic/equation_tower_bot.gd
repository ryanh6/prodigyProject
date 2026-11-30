class_name EquationTowerBot
extends BotBrain
## Equation Tower's bots. Nothing is secret in this game, so a bot simply plans on what everyone can see.
##
## Once per round each bot works out a plan (EquationTowerSolver.best_plan) and a reaction time: how long after the
## target appears it hits its buzzer. The fastest bot with a plan buzzes and declares the plan's length; while the
## others may undercut, any bot whose plan is shorter than the lowest declaration buzzes again. A bot that builds plays
## its plan one move at a time. The host's screen sends the timeouts, so a bot never has to.
##
##   EASY    a rough plan from a few towers, slow to buzz, sometimes no idea at all, and now and then it claims one
##           move fewer than it can really do
##   MEDIUM  the greedy builder on up to 60 of the towers that make the target, plus any 1-move finish; buzzes in
##           about half a minute
##   HARD    the greedy builder on every such tower plus every line of up to 3 moves; buzzes in 10 to 25 seconds

## Seconds before buzzing in: [least, most] at the start of a round, plus this much per move in the plan.
const REACTION := {
	Level.EASY: [45.0, 100.0, 4.0],
	Level.MEDIUM: [25.0, 55.0, 3.0],
	Level.HARD: [10.0, 25.0, 1.5],
}
const EXACT_DEPTH := {Level.EASY: 0, Level.MEDIUM: 1, Level.HARD: 3}
const TOWER_CAP := {Level.EASY: 25, Level.MEDIUM: 60, Level.HARD: 100000}
## Easy only: the chance of having no idea this round, and of declaring one move fewer than its plan.
const EASY_CLUELESS := 0.3
const EASY_OVERCONFIDENT := 0.15

## Per seat, for the round in `_round`: {"plan": Array or null, "declare": int, "reaction": float}.
var _intents: Dictionary = {}
## The round's plan, worked out once and shared by every seat this brain plays (it doesn't depend on the seat).
var _plan: Variant = null
var _planned: bool = false
var _round: int = -1
var _round_started_ms: int = 0


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as EquationTowerGame
	_follow_round(game)
	match game.phase:
		EquationTowerGame.Phase.OPEN, EquationTowerGame.Phase.BIDDING:
			var fastest := -1
			for seat in bot_seats:
				if not game.can_buzz(seat):
					continue
				var intent := _intent(game, seat)
				if intent["plan"] == null or int(intent["declare"]) > game.max_declaration():
					continue
				if fastest == -1 or float(intent["reaction"]) < float(_intent(game, fastest)["reaction"]):
					fastest = seat
			return fastest
		EquationTowerGame.Phase.DECLARING:
			return game.declaring_player if bot_seats.has(game.declaring_player) else -1
		EquationTowerGame.Phase.SOLVING:
			return game.solver if bot_seats.has(game.solver) else -1
	return -1


func think_seconds(logic: GameLogic, seat: int) -> float:
	var game := logic as EquationTowerGame
	match game.phase:
		EquationTowerGame.Phase.OPEN:
			var waited := (Time.get_ticks_msec() - _round_started_ms) / 1000.0
			return maxf(float(_intent(game, seat)["reaction"]) - waited, 0.5)
		EquationTowerGame.Phase.BIDDING:
			return rng.randf_range(2.0, 6.0) if level != Level.HARD else rng.randf_range(1.0, 3.0)
		EquationTowerGame.Phase.DECLARING:
			return rng.randf_range(0.8, 1.6)
	return rng.randf_range(0.9, 1.4)   # one building move


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as EquationTowerGame
	_follow_round(game)
	match game.phase:
		EquationTowerGame.Phase.OPEN, EquationTowerGame.Phase.BIDDING:
			return {"type": "buzz", "player": seat}
		EquationTowerGame.Phase.DECLARING:
			var moves := clampi(int(_intent(game, seat)["declare"]), 0, game.max_declaration())
			return {"type": "declare", "player": seat, "moves": moves}
		EquationTowerGame.Phase.SOLVING:
			return _next_build_step(game, seat)
	return {}


## Starts the per-round memory afresh when a new round has begun.
func _follow_round(game: EquationTowerGame) -> void:
	if game.round_number != _round:
		_round = game.round_number
		_intents.clear()
		_planned = false
		_plan = null
		_round_started_ms = Time.get_ticks_msec()


func _intent(game: EquationTowerGame, seat: int) -> Dictionary:
	if not _intents.has(seat):
		_intents[seat] = _make_intent(game)
	return _intents[seat]


func _make_intent(game: EquationTowerGame) -> Dictionary:
	var plan: Variant = null
	if level != Level.EASY or rng.randf() >= EASY_CLUELESS:
		plan = _round_plan(game)
	if plan == null:
		return {"plan": null, "declare": 0, "reaction": INF}
	var declare: int = (plan as Array).size()
	if level == Level.EASY and declare > 1 and rng.randf() < EASY_OVERCONFIDENT:
		declare -= 1
	var timing: Array = REACTION[level]
	var reaction := rng.randf_range(timing[0], timing[1]) + float(timing[2]) * declare
	return {"plan": plan, "declare": declare, "reaction": reaction}


func _round_plan(game: EquationTowerGame) -> Variant:
	if not _planned:
		_planned = true
		_plan = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers,
			EXACT_DEPTH[level], TOWER_CAP[level], rng)
	return (_plan as Array).duplicate() if _plan != null else null


## The next move of this bot's plan. If the plan no longer fits (it shouldn't happen: nobody else moves while it
## builds), it plans again from where things stand, and gives up when nothing fits in the moves left.
func _next_build_step(game: EquationTowerGame, seat: int) -> Dictionary:
	var intent := _intent(game, seat)
	var plan: Array = intent["plan"] if intent["plan"] != null else []
	if game.moves_used < plan.size():
		var step: Dictionary = plan[game.moves_used].duplicate()
		step["player"] = seat
		if game.validate(step, seat) == "":
			return step
	var fresh: Variant = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers,
		EXACT_DEPTH[level], TOWER_CAP[level], rng)
	if fresh != null and not (fresh as Array).is_empty() and (fresh as Array).size() <= game.moves_left():
		intent["plan"] = []
		for index in game.moves_used:
			intent["plan"].append({})   # keeps the plan's numbering in step with moves_used
		intent["plan"].append_array(fresh)
		var step: Dictionary = (fresh as Array)[0].duplicate()
		step["player"] = seat
		return step
	return {"type": "give_up", "player": seat}
