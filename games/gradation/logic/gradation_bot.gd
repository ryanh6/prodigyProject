class_name GradationBot
extends BotBrain
## Plays Gradation fairly: it reads its own numbers and what is public (the colours placed, how many tiles of each
## colour the opponent has left, and every number revealed so far), never the opponent's hidden numbers.
##
## Numbering:
##   EASY    any legal numbers.
##   MEDIUM  numbers adding up to 27 or more (more total strength).
##   HARD    numbers adding up to exactly 30.
## Placing:
##   EASY    a random tile.
##   MEDIUM  guesses the opponent's number from typical numberings and the colour shown, and plays the cheapest
##           tile that probably wins, with the odd slip.
##   HARD    also keeps only the numberings that fit every number the opponent has revealed, then does the same.

const SAMPLES: int = 500
## How strong a typical opponent's numbering is (they add up to at least this), for guessing.
const PRIOR_MIN_SUM: int = 24
## Too few numberings fit what was revealed: fall back to guessing without the reveals.
const MIN_FITTING: int = 20
const SAVE_WEIGHT_MEDIUM: float = 0.15
const SAVE_WEIGHT_HARD: float = 0.28
const DECIDER_SAVE_FACTOR: float = 0.25


## Seats in, seats out; underneath, everything works by side of the table (the same with two players).
func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as GradationGame
	if game.phase == GradationGame.Phase.NUMBERING:
		for side in game.waiting_to_number():
			if bot_seats.has(game.table[side]):
				return game.table[side]
		return -1
	if game.phase != GradationGame.Phase.PLACING:
		return -1
	var seat: int = game.table[game.current_player_id]
	return seat if bot_seats.has(seat) else -1


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as GradationGame
	var side := game.side_of(seat)
	if side < 0:
		return {}
	if game.phase == GradationGame.Phase.NUMBERING:
		return {"type": "assign", "player": side, "numbers": _numbering()}
	var free := game.players[side].free_slots()
	if free.is_empty():
		return {}
	var slot := _pick_slot(game, side, free)
	var command := {"type": "place", "tile": slot}
	if game.shuffles():
		var spots := game.players[side].free_positions(GradationGame.color_of_slot(slot))
		command["position"] = spots[rng.randi_range(0, spots.size() - 1)] if not spots.is_empty() else -1
	return command


# --- Numbering --------------------------------------------------------------------------

func _numbering() -> Array:
	var wanted := 0
	match level:
		Level.MEDIUM:
			wanted = 27
		Level.HARD:
			wanted = GradationGame.MAX_SUM
	var best: Array = GradationGame.random_numbers(rng)
	for _attempt in 400:
		if _sum(best) >= wanted:
			break
		var tried := GradationGame.random_numbers(rng)
		if _sum(tried) > _sum(best):
			best = tried
	return best


static func _sum(numbers: Array) -> int:
	var total := 0
	for value in numbers:
		total += int(value)
	return total


# --- Placing ------------------------------------------------------------------------------

func _pick_slot(game: GradationGame, seat: int, free: Array[int]) -> int:
	if level == Level.EASY:
		return free[rng.randi_range(0, free.size() - 1)]
	var tiles: Array = game.players[seat].tiles
	var opponent := 1 - seat
	var dist := _guess(game, opponent)
	var save_weight := SAVE_WEIGHT_HARD if level == Level.HARD else SAVE_WEIGHT_MEDIUM
	var needed := GradationGame.wins_needed() - 1
	if game.players[seat].wins >= needed or game.players[opponent].wins >= needed:
		save_weight *= DECIDER_SAVE_FACTOR
	var scored: Array = []   # [utility, slot]
	for slot in free:
		var number := int(tiles[slot])
		var win := 0.0
		for below in number:
			win += dist[below]
		var utility := win + 0.5 * dist[number] - save_weight * (float(number) / GradationGame.MAX_NUMBER)
		scored.append([utility + rng.randf() * 0.0001, slot])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	if level == Level.MEDIUM and scored.size() > 1 and rng.randf() < 0.15:
		return int(scored[1][1])
	return int(scored[0][1])


## For each number 0 to 9, how likely the opponent's tile this round is that number. It imagines many typical
## numberings for them; HARD keeps only those that fit what they have revealed.
func _guess(game: GradationGame, opponent: int) -> Array[float]:
	var revealed := {}   # colour -> numbers the opponent has shown on tiles of that colour
	for entry in game.history:
		var color: StringName = entry["colors"][opponent]
		if not revealed.has(color):
			revealed[color] = []
		revealed[color].append(int(entry["numbers"][opponent]))
	var placed: StringName = game.players[opponent].placed_color
	var colors_left: Dictionary = game.players[opponent].colors_left

	var fitting: Array = []
	var typical: Array = []
	for _attempt in SAMPLES:
		var numbers := GradationGame.random_numbers(rng)
		if _sum(numbers) < PRIOR_MIN_SUM:
			continue
		typical.append(numbers)
		if level == Level.HARD and _fits(numbers, revealed):
			fitting.append(numbers)
	var use_reveals := level == Level.HARD and fitting.size() >= MIN_FITTING
	var pool: Array = fitting if use_reveals else typical

	var tally: Array[float] = []
	tally.resize(GradationGame.MAX_NUMBER + 1)
	tally.fill(0.0)
	for numbers in pool:
		var left := _left_by_color(numbers, revealed if use_reveals else {})
		var colors: Array = [placed] if placed != &"" else GradationGame.COLORS
		for color in colors:
			var candidates: Array = left.get(color, [])
			var weight := 1.0 if placed != &"" else float(colors_left.get(color, 0))
			if candidates.is_empty() or weight <= 0.0:
				continue
			for number in candidates:
				tally[int(number)] += weight / candidates.size()
	return _normalised(tally)


## Do the opponent's revealed numbers fit this numbering (each one on a tile of the colour it showed)?
func _fits(numbers: Array, revealed: Dictionary) -> bool:
	var by_color := _left_by_color(numbers, {})
	for color in revealed:
		var pool: Array = (by_color.get(color, []) as Array).duplicate()
		for number in revealed[color]:
			var at := pool.find(number)
			if at < 0:
				return false
			pool.remove_at(at)
	return true


## colour -> the numbers on tiles of that colour, less those already revealed.
func _left_by_color(numbers: Array, revealed: Dictionary) -> Dictionary:
	var by_color := {}
	for slot in GradationGame.TILE_COUNT:
		var color := GradationGame.color_of_slot(slot)
		if not by_color.has(color):
			by_color[color] = []
		by_color[color].append(int(numbers[slot]))
	for color in revealed:
		for number in revealed[color]:
			var at: int = (by_color.get(color, []) as Array).find(number)
			if at >= 0:
				by_color[color].remove_at(at)
	return by_color


func _normalised(weights: Array[float]) -> Array[float]:
	var total := 0.0
	for value in weights:
		total += value
	var result: Array[float] = []
	result.resize(weights.size())
	for index in weights.size():
		result[index] = weights[index] / total if total > 0.0 else 1.0 / weights.size()
	return result
