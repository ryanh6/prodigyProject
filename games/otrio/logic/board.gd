class_name OtrioBoard
extends RefCounted
## The Otrio board: a 3 x 3 grid of cells, and every cell has three slots, one per ring size (small, medium, large),
## so a cell can hold one small, one medium and one large ring at once, of any colours. It owns occupancy and the
## line rule; who may play and what a point is worth are the coordinator's (OtrioGame).
##
## Cells are numbered 0..8 row by row (0 1 2 / 3 4 5 / 6 7 8). A slot holds a colour (0..COLOURS-1) or EMPTY.
## A LINE is three cells in a row, a column or a diagonal. A colour "has" a line when each of its three cells holds at
## least one ring of that colour, whatever their sizes.

const SIDE := 3
const CELLS := 9
const SIZES := 3
const SMALL := 0
const MEDIUM := 1
const LARGE := 2
const EMPTY := -1
## Every line on the board: three rows, three columns, two diagonals.
const LINES: Array = [
	[0, 1, 2], [3, 4, 5], [6, 7, 8],
	[0, 3, 6], [1, 4, 7], [2, 5, 8],
	[0, 4, 8], [2, 4, 6],
]

## cells[cell][size] = the colour in that slot, or EMPTY.
var cells: Array = []


func _init() -> void:
	clear()


func clear() -> void:
	cells = []
	for cell in CELLS:
		cells.append([EMPTY, EMPTY, EMPTY])


static func is_cell(cell: Variant) -> bool:
	return cell is int and cell >= 0 and cell < CELLS


static func is_size(size: Variant) -> bool:
	return size is int and size >= 0 and size < SIZES


## The lines through `cell`.
static func lines_through(cell: int) -> Array:
	return LINES.filter(func(line: Array) -> bool: return line.has(cell))


func slot(cell: int, size: int) -> int:
	return int(cells[cell][size])


func is_free(cell: int, size: int) -> bool:
	return slot(cell, size) == EMPTY


## Does `cell` hold a ring of `colour` (any size)?
func has_colour(cell: int, colour: int) -> bool:
	return (cells[cell] as Array).has(colour)


## "" when a ring of `size` can go in `cell`.
func can_place(cell: Variant, size: Variant) -> String:
	if not is_cell(cell):
		return "There is no such space."
	if not is_size(size):
		return "There is no such ring."
	if not is_free(cell, size):
		return "That space already has a ring that size."
	return ""


func place(cell: int, size: int, colour: int) -> void:
	cells[cell][size] = colour


## The lines `colour` would complete by putting a ring in `cell`: lines through the cell whose other two cells already
## hold that colour, counted only if the cell doesn't yet (a second ring of the same colour in a cell completes
## nothing new). Each is [a, b, c].
func lines_completed_by(cell: int, colour: int) -> Array:
	if has_colour(cell, colour):
		return []
	var done: Array = []
	for line: Array in lines_through(cell):
		var complete := true
		for other: int in line:
			if other != cell and not has_colour(other, colour):
				complete = false
				break
		if complete:
			done.append(line.duplicate())
	return done


## Every line `colour` has right now.
func lines_of(colour: int) -> Array:
	return LINES.filter(func(line: Array) -> bool:
		return line.all(func(cell: int) -> bool: return has_colour(cell, colour)))


## How many slots of `size` are free (all sizes with -1).
func free_count(size: int = -1) -> int:
	var count := 0
	for cell in CELLS:
		for each in SIZES:
			if (size < 0 or each == size) and is_free(cell, each):
				count += 1
	return count


func is_full() -> bool:
	return free_count() == 0


func to_dict() -> Dictionary:
	return {"cells": cells.duplicate(true)}


static func from_dict(data: Dictionary) -> OtrioBoard:
	var board := OtrioBoard.new()
	var saved: Array = data.get("cells", [])
	for cell in mini(saved.size(), CELLS):
		for size in SIZES:
			board.cells[cell][size] = int(saved[cell][size])
	return board


func copy() -> OtrioBoard:
	return OtrioBoard.from_dict(to_dict())
