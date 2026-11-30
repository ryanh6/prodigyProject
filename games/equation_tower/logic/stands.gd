class_name EquationTowerStands
extends RefCounted
## The four stands and the blocks on them: the only thing the two moves change.
##
## A stand is an Array of block ids, BOTTOM FIRST (index 0 stands on the stand, the last one is the top). A block id
## says which block it is (EquationTowerSolver.kind_of / slot_of); there are 16 blocks, each on exactly one stand.
##
## The two moves:
##   move(stand, index, to)   the block at `index` and everything above it go, in the same order, onto the top of `to`
##   flip(stand, count)       the top `count` blocks (2 or more) are turned over as one: their order is reversed

const COUNT := 4

var stands: Array = [[], [], [], []]


func _init(lists: Array = []) -> void:
	if not lists.is_empty():
		set_lists(lists)


func set_lists(lists: Array) -> void:
	stands = []
	for index in COUNT:
		var stand: Array = []
		if index < lists.size():
			for id in lists[index]:
				stand.append(int(id))
		stands.append(stand)


## Every stand as a fresh copy (bottom first).
func lists() -> Array:
	return stands.map(func(stand: Array) -> Array: return stand.duplicate())


func blocks(stand: int) -> Array:
	return stands[stand].duplicate()


func height(stand: int) -> int:
	return stands[stand].size()


func total_blocks() -> int:
	var total := 0
	for stand in stands:
		total += stand.size()
	return total


## Where block `id` is: [stand, index], or [-1, -1].
func find(id: int) -> Array:
	for stand in COUNT:
		var index: int = stands[stand].find(id)
		if index >= 0:
			return [stand, index]
	return [-1, -1]


## "" when the move is allowed, otherwise why not.
func can_move(stand: int, index: int, to: int) -> String:
	if stand < 0 or stand >= COUNT or to < 0 or to >= COUNT:
		return "There is no such stand."
	if stand == to:
		return "Pick a different stand to move it to."
	if index < 0 or index >= stands[stand].size():
		return "There is no block there."
	return ""


## Moves the block at `index` and everything above it onto `to`. Returns the ids moved (bottom first).
func move(stand: int, index: int, to: int) -> Array:
	var moving: Array = stands[stand].slice(index)
	stands[stand] = stands[stand].slice(0, index)
	stands[to].append_array(moving)
	return moving


func can_flip(stand: int, count: int) -> String:
	if stand < 0 or stand >= COUNT:
		return "There is no such stand."
	if count < 2:
		return "Flip at least two blocks."
	if count > stands[stand].size():
		return "That stand isn't that tall."
	return ""


## Turns the top `count` blocks of `stand` over: their order is reversed.
func flip(stand: int, count: int) -> void:
	var size: int = stands[stand].size()
	var top: Array = stands[stand].slice(size - count)
	top.reverse()
	stands[stand] = stands[stand].slice(0, size - count) + top


func to_dict() -> Dictionary:
	return {"stands": lists()}


static func from_dict(data: Dictionary) -> EquationTowerStands:
	return EquationTowerStands.new(data["stands"])
