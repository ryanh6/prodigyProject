class_name MiddleRaceBot
extends BotBrain
## Plays Middle Race, where FIRST AND LAST PLACE LOSE and everyone between is safe. Nobody can stand
## still (a move card has to be played every turn), so the whole game is timing:
##
##   * Until somebody has finished, crossing the goal LOSES (you would be first). The racer who runs
##     out of cards that don't cross is forced over, so a bot wants somebody else to be forced first,
##     while staying near enough the front to cross soon after.
##   * Once somebody has finished, crossing is safe (the last racer never crosses; they are simply
##     left behind). Now a bot wants to be quicker than at least one other racer.
##
## Everything in this game is open (hands included), so the bot works from the whole position: for
## each action it may take, it tries the action on a copy of the game and scores how the race stands
## afterwards.
##
##   EASY    random legal actions.
##   MEDIUM  scores by where the racers stand on the track, with the odd slip.
##   HARD    scores by how many turns each racer can play before being forced across the line (their
##           hands are public), and silences whoever has the most dangerous ability.

const GOAL: int = MiddleRaceGame.GOAL
## Roles worth having when you want to steer the race rather than win it (a judgement, not a proof):
## backward moves (Quick), a zero card (Jump), and pulling or pushing others.
const ROLE_RANKING: Array[int] = [
	MiddleRaceRoles.QUICK, MiddleRaceRoles.JUMP, MiddleRaceRoles.COPY, MiddleRaceRoles.GRAVITY,
	MiddleRaceRoles.PUSH, MiddleRaceRoles.MIRROR, MiddleRaceRoles.UNION, MiddleRaceRoles.SILENCE,
	MiddleRaceRoles.WITH, MiddleRaceRoles.OFFER, MiddleRaceRoles.ONE, MiddleRaceRoles.DELETE,
	MiddleRaceRoles.RESET,
]
## Which ability Silence should switch off first.
const SILENCE_TARGETS: Array[int] = [
	MiddleRaceRoles.QUICK, MiddleRaceRoles.GRAVITY, MiddleRaceRoles.PUSH, MiddleRaceRoles.MIRROR,
	MiddleRaceRoles.UNION, MiddleRaceRoles.JUMP, MiddleRaceRoles.COPY, MiddleRaceRoles.WITH,
	MiddleRaceRoles.OFFER, MiddleRaceRoles.ONE, MiddleRaceRoles.DELETE, MiddleRaceRoles.RESET,
	MiddleRaceRoles.SILENCE,
]
const WIN: float = 100.0
const LOSS: float = -100.0


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as MiddleRaceGame
	if game.complete or game.racers.is_empty():
		return -1
	var seat: int = game.action_player()
	return seat if bot_seats.has(seat) else -1


func think_seconds(_logic: GameLogic, _seat: int) -> float:
	# There can be a dozen bots in a race, so they are quicker than in the two-player games.
	return rng.randf_range(0.35, 0.9)


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as MiddleRaceGame
	var actions: Array[Dictionary] = game.available_actions()
	if actions.is_empty():
		return {}
	if level == Level.EASY:
		return actions[rng.randi() % actions.size()]
	if game.drafting:
		return _draft(actions)
	if String(actions[0]["type"]) == "silence":
		return _silence(game, actions)
	return _best_action(game, seat, actions)


# --- Drafting a role -------------------------------------------------------------------

func _draft(actions: Array[Dictionary]) -> Dictionary:
	var open: Array[int] = []
	for action in actions:
		open.append(int(action["role"]))
	var pool: Array[int] = []
	for role in ROLE_RANKING:
		if open.has(role):
			pool.append(role)
	if pool.is_empty():
		return actions[0]
	# Hard takes the best left; medium takes one of the best few.
	var index: int = 0
	if level == Level.MEDIUM:
		index = rng.randi() % mini(4, pool.size())
	return {"type": "draft", "role": pool[index]}


# --- Silence ------------------------------------------------------------------------------

## Silence picks whom to disable before playing: the racer with the most useful ability.
func _silence(game: MiddleRaceGame, actions: Array[Dictionary]) -> Dictionary:
	var ranked: Array = []
	for action in actions:
		if action.has("target"):
			var target: int = int(action["target"])
			var role: int = int(game.racers[target].effective_role())
			var threat: int = SILENCE_TARGETS.find(role)
			ranked.append([threat if threat >= 0 else SILENCE_TARGETS.size(), rng.randf(), action])
	if ranked.is_empty():
		return actions[0]   # nobody to silence: the skip
	ranked.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var pick: int = 0
	if level == Level.MEDIUM:
		pick = rng.randi() % mini(3, ranked.size())
	return ranked[pick][2]


# --- Everything else: try it and see -------------------------------------------------------

func _best_action(game: MiddleRaceGame, seat: int, actions: Array[Dictionary]) -> Dictionary:
	var scored: Array = []   # [score, action]
	for action in actions:
		var copy := clone_game(game) as MiddleRaceGame
		copy.execute(action)
		scored.append([_evaluate(copy, seat) + rng.randf() * 0.01, action])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	if level == Level.MEDIUM and scored.size() > 1 and rng.randf() < 0.12:
		return scored[rng.randi() % mini(3, scored.size())][1]
	return scored[0][1]


## How good the race looks for `seat`: higher is better, +100 is safe, -100 is lost.
func _evaluate(game: MiddleRaceGame, seat: int) -> float:
	var place: int = game.finish_order.find(seat)
	if place >= 0:
		# Home. First place loses, and so does being the one left behind; anything between is safe.
		if place == 0 or place == game.player_count - 1:
			return LOSS
		return WIN
	var rivals: Array[int] = game.board.others(seat)   # the racers still running
	if rivals.is_empty():
		return LOSS   # the last one left
	var somebody_home: bool = not game.finish_order.is_empty()
	if level == Level.HARD:
		return _by_turns(game, seat, rivals, somebody_home)
	return _by_position(game, seat, rivals, somebody_home)


## Medium: from where everyone stands on the track.
func _by_position(game: MiddleRaceGame, seat: int, rivals: Array[int], somebody_home: bool) -> float:
	var mine: int = game.racers[seat].position
	var ahead: int = 0
	var behind: int = 0
	var slowest: int = GOAL
	for rival in rivals:
		var theirs: int = game.racers[rival].position
		if theirs > mine:
			ahead += 1
		elif theirs < mine:
			behind += 1
		slowest = mini(slowest, theirs)
	if somebody_home:
		# Crossing is safe now: only being last matters. Be ahead of somebody, and keep moving.
		if behind == 0:
			return -30.0 + float(mine - slowest)
		return 8.0 * float(mini(behind, 3)) + 0.5 * clampf(float(mine - slowest), -10.0, 10.0)
	# Nobody home yet: don't lead (you'd cross first), don't trail (you'd be left behind).
	if ahead == 0:
		return -20.0 - 15.0 * float(mine) / float(GOAL)
	if behind == 0:
		return -15.0 - 0.5 * float(game.racers[rivals[0]].position - mine)
	return 8.0 - 2.0 * float(maxi(ahead - 2, 0))


## Hard: from how many turns each racer can play before being forced over the line.
func _by_turns(game: MiddleRaceGame, seat: int, rivals: Array[int], somebody_home: bool) -> float:
	if somebody_home:
		# A race now. Count the racers I would beat to the line.
		var mine: int = _quick_turns(game, seat)
		var beaten: float = 0.0
		var slowest_position: int = GOAL
		for rival in rivals:
			var theirs: int = _quick_turns(game, rival)
			if theirs > mine:
				beaten += 1.0
			elif theirs == mine:
				beaten += 0.5
			slowest_position = mini(slowest_position, game.racers[rival].position)
		if beaten <= 0.0:
			return -40.0 + float(game.racers[seat].position - slowest_position)
		return 12.0 * minf(beaten, 2.0) + 0.5 * clampf(float(game.racers[seat].position - slowest_position), -8.0, 8.0)

	# Nobody home: somebody has to be forced over first, and it should not be me; but I should not be
	# the one furthest from the line either.
	var my_slack: int = _safe_turns(game, seat)
	var least: int = 1 << 20
	var most: int = -1
	for rival in rivals:
		var slack: int = _safe_turns(game, rival)
		least = mini(least, slack)
		most = maxi(most, slack)
	var gap: int = my_slack - least   # above 0: somebody is forced across before me
	var score: float = 0.0
	if gap <= 0:
		score -= 20.0 + 5.0 * float(-gap)
	else:
		score += 6.0 - 1.5 * float(maxi(gap - 3, 0))
	if my_slack >= most:
		score -= 12.0 + 2.0 * float(my_slack - most)
	return score


## How many more turns this racer can play without crossing the line (smallest cards first, which is
## the longest they can put it off). Everyone's hand is public, so this is exact for the hand they hold.
func _safe_turns(game: MiddleRaceGame, seat: int) -> int:
	var racer = game.racers[seat]
	var distance: int = GOAL - int(racer.position)
	if distance <= 0:
		return 0
	var multiplier: int = 2 if int(racer.effective_role()) == MiddleRaceRoles.QUICK else 1
	var cards: Array = Array(racer.cards)
	cards.sort()
	var total: int = 0
	var turns: int = 0
	for fresh_hands in 12:
		for card in cards:
			var step: int = int(card) * multiplier
			if total + step >= distance:
				return turns
			total += step
			turns += 1
		cards = [1, 2, 3, 4]   # the next hand
	return turns


## How many turns this racer needs to reach the line when they hurry (biggest cards first).
func _quick_turns(game: MiddleRaceGame, seat: int) -> int:
	var racer = game.racers[seat]
	var distance: int = GOAL - int(racer.position)
	if distance <= 0:
		return 0
	var multiplier: int = 2 if int(racer.effective_role()) == MiddleRaceRoles.QUICK else 1
	var cards: Array = Array(racer.cards)
	cards.sort()
	cards.reverse()
	var total: int = 0
	var turns: int = 0
	for fresh_hands in 12:
		for card in cards:
			total += int(card) * multiplier
			turns += 1
			if total >= distance:
				return turns
		cards = [4, 3, 2, 1]
	return turns
