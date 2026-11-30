class_name EquationTowerSolver
extends RefCounted
## The arithmetic of Equation Tower, and the search for short ways to build a tower. All static: no state, no nodes.
## The rules use it to judge a tower and to roll a fair round; the bots use it to plan.
##
## BLOCKS. There are 16: four kinds times four numbers. A block id is `kind * 4 + slot`, and the round's `numbers`
## (four of them, 2 3 5 7 by default) say which number each slot carries:
##     NUMBER (purple) "7"     ADD (red) "+7"     SUB (green) "-7"     MUL (yellow) "x7"
##
## A TOWER is read from the top down: the top block must be a NUMBER and every block under it an operator. It is worked
## out with multiplication first (BEDMAS): top 7, then +3, x7, -3 is 7 + 3 x 7 - 3 = 25. Stands are Arrays of ids,
## BOTTOM FIRST (index 0 rests on the stand), so the top is the last element.
##
## A PLAN is a list of moves, each shaped like the game's command without the player:
##     {"type": "move", "stand": s, "index": i, "to": t}      {"type": "flip", "stand": s, "count": k}

enum Kind { NUMBER, ADD, SUB, MUL }

const SLOTS := 4
const BLOCK_COUNT := 16
const STAND_COUNT := 4
## What value_of returns for a stand that isn't an equation.
const INVALID := -1099511627776   # -(2^40): far outside any real value
## Bits per block when a tower is packed into one integer (towers_by_value).
const CODE_BITS := 4


# --- Blocks -----------------------------------------------------------------------------------------------------

static func block_id(kind: int, slot: int) -> int:
	return kind * SLOTS + slot


@warning_ignore("integer_division")
static func kind_of(id: int) -> int:
	return id / SLOTS


static func slot_of(id: int) -> int:
	return id % SLOTS


static func number_of(id: int, numbers: Array) -> int:
	return int(numbers[slot_of(id)])


static func is_number(id: int) -> bool:
	return kind_of(id) == Kind.NUMBER


## What is printed on a block: "7", "+7", "−7" or "×7".
static func label(id: int, numbers: Array) -> String:
	var n := str(number_of(id, numbers))
	match kind_of(id):
		Kind.ADD:
			return "+" + n
		Kind.SUB:
			return "−" + n
		Kind.MUL:
			return "×" + n
	return n


## The same, in plain ASCII (for logs and tests).
static func ascii_label(id: int, numbers: Array) -> String:
	return label(id, numbers).replace("−", "-").replace("×", "x")


# --- Judging a tower --------------------------------------------------------------------------------------------

## What a stand (bottom first) adds up to, read from the top with multiplication first; INVALID when it isn't an
## equation (empty, the top isn't a number, or a number sits under the top).
static func value_of(stand: Array, numbers: Array) -> int:
	var size := stand.size()
	if size == 0 or not is_number(int(stand[size - 1])):
		return INVALID
	var total := 0
	var term := number_of(int(stand[size - 1]), numbers)
	for index in range(size - 2, -1, -1):
		var id := int(stand[index])
		var n := number_of(id, numbers)
		match kind_of(id):
			Kind.MUL:
				term *= n
			Kind.ADD:
				total += term
				term = n
			Kind.SUB:
				total += term
				term = -n
			_:
				return INVALID   # a number under the top: nothing joins it to the block above
	return total + term


## The tower as people read it, top first: "7 + 3 × 7 − 3".
static func equation_text(stand: Array, numbers: Array) -> String:
	var parts: Array[String] = []
	for index in range(stand.size() - 1, -1, -1):
		var id := int(stand[index])
		var text := label(id, numbers)
		parts.append(text if is_number(id) else text.substr(0, 1) + " " + text.substr(1))
	return " ".join(parts)


## True when `stand` is exactly `height` blocks and adds up to `target`.
static func is_goal(stand: Array, height: int, target: int, numbers: Array) -> bool:
	return stand.size() == height and value_of(stand, numbers) == target


## The first stand that is a finished tower (exactly `height` blocks adding up to `target`), or -1.
static func solved_stand(stands: Array, height: int, target: int, numbers: Array) -> int:
	for index in stands.size():
		if is_goal(stands[index], height, target, numbers):
			return index
	return -1


# --- Every tower of a height ------------------------------------------------------------------------------------

## Every tower of `height` blocks whose value is in [low, high], grouped by value: {value: PackedInt64Array of packed
## towers} (see unpack). Worked out top down, one number then distinct operators.
static func towers_by_value(height: int, numbers: Array, low: int, high: int) -> Dictionary:
	var found := {}
	for slot in SLOTS:
		var top := block_id(Kind.NUMBER, slot)
		_walk(height, numbers, low, high, found, [top], 1 << top, 0, int(numbers[slot]))
	return found


## Every tower (bottom first) of `height` blocks adding up to `target`.
static func towers_for(target: int, height: int, numbers: Array) -> Array:
	var codes: PackedInt64Array = towers_by_value(height, numbers, target, target).get(target, PackedInt64Array())
	var towers: Array = []
	for code in codes:
		towers.append(unpack(code, height))
	return towers


static func _walk(height: int, numbers: Array, low: int, high: int, found: Dictionary, path: Array,
		used: int, total: int, term: int) -> void:
	if path.size() == height:
		var value := total + term
		if value >= low and value <= high:
			var code := 0
			for depth in height:   # path is top first; the packed tower is bottom first
				code |= int(path[height - 1 - depth]) << (CODE_BITS * depth)
			if not found.has(value):
				found[value] = PackedInt64Array()
			found[value].append(code)
		return
	for id in range(SLOTS, BLOCK_COUNT):   # operators only
		if used & (1 << id):
			continue
		var n := int(numbers[slot_of(id)])
		path.append(id)
		match kind_of(id):
			Kind.MUL:
				_walk(height, numbers, low, high, found, path, used | (1 << id), total, term * n)
			Kind.ADD:
				_walk(height, numbers, low, high, found, path, used | (1 << id), total + term, n)
			Kind.SUB:
				_walk(height, numbers, low, high, found, path, used | (1 << id), total + term, -n)
		path.pop_back()


static func unpack(code: int, height: int) -> Array:
	var tower: Array = []
	for depth in height:
		tower.append((code >> (CODE_BITS * depth)) & 0xF)
	return tower


# --- Applying moves to plain stands -----------------------------------------------------------------------------

static func copy_stands(stands: Array) -> Array:
	return stands.map(func(stand: Array) -> Array: return stand.duplicate())


## Applies one plan step to `stands` (changed in place).
static func apply(stands: Array, step: Dictionary) -> void:
	var stand := int(step["stand"])
	if String(step["type"]) == "move":
		var index := int(step["index"])
		var moving: Array = stands[stand].slice(index)
		stands[stand] = stands[stand].slice(0, index)
		stands[int(step["to"])].append_array(moving)
	else:
		var count := int(step["count"])
		var size: int = stands[stand].size()
		var top: Array = stands[stand].slice(size - count)
		top.reverse()
		stands[stand] = stands[stand].slice(0, size - count) + top


static func move_step(stand: int, index: int, to: int) -> Dictionary:
	return {"type": "move", "stand": stand, "index": index, "to": to}


static func flip_step(stand: int, count: int) -> Dictionary:
	return {"type": "flip", "stand": stand, "count": count}


# --- Planning ---------------------------------------------------------------------------------------------------

## A short plan that ends with a finished tower somewhere, or null if `target` can't be made at this height. Every
## tower that adds up to `target` is tried on every stand with the greedy builder (at most `tower_cap` of them, a
## random choice by `rng` when there are more), then an exhaustive search of up to `exact_depth` moves looks for
## anything shorter. [] means it is already standing.
static func best_plan(stands: Array, height: int, target: int, numbers: Array, exact_depth: int = 2,
		tower_cap: int = 400, rng: RandomNumberGenerator = null) -> Variant:
	if solved_stand(stands, height, target, numbers) >= 0:
		return []
	var towers := towers_for(target, height, numbers)
	if towers.is_empty():
		return null
	if towers.size() > tower_cap:
		towers = _sample(towers, tower_cap, rng)
	var best: Variant = null
	for tower in towers:
		for dest in STAND_COUNT:
			var plan := greedy_plan(stands, tower, dest)
			if best == null or plan.size() < (best as Array).size():
				best = plan
	var limit := mini(exact_depth, (best as Array).size() - 1)
	if limit > 0:
		var exact: Variant = exact_plan(stands, height, target, numbers, limit)
		if exact != null:
			best = exact
	return best


static func _sample(items: Array, count: int, rng: RandomNumberGenerator) -> Array:
	var pool := items.duplicate()
	var picked: Array = []
	for index in count:
		var at := (rng.randi() if rng != null else randi()) % pool.size()
		picked.append(pool[at])
		pool[at] = pool[pool.size() - 1]
		pool.pop_back()
	return picked


## Builds `tower` (bottom first) on stand `dest` greedily, and returns the moves. Always succeeds, rarely in the
## fewest moves: it keeps the part of `dest` that is already right, clears the rest away, then brings the next blocks
## over in runs, choosing each time between lifting a run as it stands (clearing anything above it first) and flipping
## a run that stands upside down before lifting it.
static func greedy_plan(stands: Array, tower: Array, dest: int) -> Array:
	var state := copy_stands(stands)
	var plan: Array = []
	var height := tower.size()
	var done := 0
	var bottom: Array = state[dest]
	while done < bottom.size() and done < height and int(bottom[done]) == int(tower[done]):
		done += 1
	if bottom.size() > done:
		_push(state, plan, move_step(dest, done, _parking(state, dest, -1, tower, done)))
	var guard := 0
	while done < height and guard < 64:
		guard += 1
		var where := _locate(state, int(tower[done]))
		var source: int = where[0]
		var index: int = where[1]
		var stack: Array = state[source]
		var size := stack.size()
		var up := 0   # the run that already stands the right way up, from the block upwards
		while index + up < size and done + up < height and int(stack[index + up]) == int(tower[done + up]):
			up += 1
		var down := 0   # the run that stands upside down, from the block downwards
		while index - down >= 0 and done + down < height and int(stack[index - down]) == int(tower[done + down]):
			down += 1
		var extras := size - (index + up)
		var cost_up := 1 if extras == 0 else 2
		var flip_count := size - (index - down + 1)
		var use_flip := flip_count >= 2 and (down * cost_up > up * 2 or (down * cost_up == up * 2 and down > up))
		if use_flip:
			_push(state, plan, flip_step(source, flip_count))
			_push(state, plan, move_step(source, size - down, dest))
			done += down
		else:
			if extras > 0:
				_push(state, plan, move_step(source, index + up, _parking(state, dest, source, tower, done + up)))
			_push(state, plan, move_step(source, index, dest))
			done += up
	return plan


static func _push(state: Array, plan: Array, step: Dictionary) -> void:
	apply(state, step)
	plan.append(step)


static func _locate(state: Array, id: int) -> Array:
	for stand in state.size():
		var index: int = state[stand].find(id)
		if index >= 0:
			return [stand, index]
	return [-1, -1]


## Where to put blocks that are in the way: not the stand being built, not the one they come from, and preferably
## one that buries the fewest blocks still needed (then the shortest).
static func _parking(state: Array, dest: int, source: int, tower: Array, still_needed_from: int) -> int:
	var needed := tower.slice(still_needed_from)
	var best := -1
	var best_score := 0
	for stand in state.size():
		if stand == dest or stand == source:
			continue
		var buried := 0
		for id in state[stand]:
			if needed.has(int(id)):
				buried += 1
		var score: int = buried * 100 + state[stand].size()
		if best == -1 or score < best_score:
			best = stand
			best_score = score
	return best


## The shortest plan of at most `max_depth` moves that finishes a tower, found by trying everything (iterative
## deepening; a move that just undoes the one before is skipped, and the last move is judged without building the
## stands it would make). null when there is none that short. Depth 3 is quick; depth 4 is too slow to use.
static func exact_plan(stands: Array, height: int, target: int, numbers: Array, max_depth: int) -> Variant:
	if solved_stand(stands, height, target, numbers) >= 0:
		return []
	for depth in range(1, max_depth + 1):
		var path: Array = []
		if _search(stands, depth, path, height, target, numbers, {}):
			return path
	return null


static func _search(state: Array, depth: int, path: Array, height: int, target: int, numbers: Array,
		last: Dictionary) -> bool:
	if depth == 1:
		var finish := _finishing_step(state, height, target, numbers)
		if finish.is_empty():
			return false
		path.append(finish)
		return true
	for step in _steps(state, last):
		var next := copy_stands(state)
		apply(next, step)
		path.append(step)
		var undo: Dictionary = step.duplicate()
		if String(step["type"]) == "move":
			undo["moved"] = (state[int(step["stand"])] as Array).size() - int(step["index"])
		if _search(next, depth - 1, path, height, target, numbers, undo):
			return true
		path.pop_back()
	return false


## Every move from `state`, less the one that would just undo `last`.
static func _steps(state: Array, last: Dictionary) -> Array:
	var steps: Array = []
	for stand in state.size():
		var size: int = state[stand].size()
		for index in size:
			for to in state.size():
				if to == stand:
					continue
				if not last.is_empty() and String(last["type"]) == "move" and stand == int(last["to"]) \
						and to == int(last["stand"]) and index == size - int(last["moved"]):
					continue
				steps.append(move_step(stand, index, to))
		for count in range(2, size + 1):
			if not last.is_empty() and String(last["type"]) == "flip" and stand == int(last["stand"]) and count == int(last["count"]):
				continue
			steps.append(flip_step(stand, count))
	return steps


## One move that finishes a tower from `state`, or {}. Only a stand that ends up exactly `height` tall with a number on
## top can be a finished tower, so most moves are ruled out by counting alone.
static func _finishing_step(state: Array, height: int, target: int, numbers: Array) -> Dictionary:
	for stand in state.size():
		var stack: Array = state[stand]
		var size := stack.size()
		if size == 0:
			continue
		for index in size:
			var top_moves := is_number(int(stack[size - 1]))
			# The stand left behind.
			if index == height and is_number(int(stack[index - 1])) and value_of(stack.slice(0, index), numbers) == target:
				return move_step(stand, index, (stand + 1) % state.size())
			for to in state.size():
				if to == stand:
					continue
				var other: Array = state[to]
				if top_moves and other.size() + size - index == height and value_of(other + stack.slice(index), numbers) == target:
					return move_step(stand, index, to)
		if size == height:
			for count in range(2, size + 1):
				if is_number(int(stack[size - count])):
					var flipped := stack.duplicate()
					var top: Array = flipped.slice(size - count)
					top.reverse()
					if value_of(flipped.slice(0, size - count) + top, numbers) == target:
						return flip_step(stand, count)
	return {}
