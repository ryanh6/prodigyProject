class_name GradationPlayer
extends RefCounted
## One Gradation player: their seven tiles (once they have numbered them), which are used, their score and what
## they placed this round.
##
## A tile is a SLOT, 0 to 6, in gradient order: black, dark, light, white, light, dark, black
## (GradationGame.SLOT_COLORS). Slot i holds the i-th lowest of the player's numbers.
## `tiles` and `used` are private: a copy of the game only fills them in for players it may know about.
## Everything else is public.

## The number on each slot, lowest first, or [] while unknown (not numbered yet, or another player's secret).
var tiles: Array = []
## Which slots have been played (only meaningful when `tiles` is known).
var used: Array = []
## Has this player numbered their tiles? (Public: everyone sees that they are done, not what they chose.)
var assigned: bool = false
var wins: int = 0
## How many tiles of each colour are still in hand (public).
var colors_left: Dictionary = {}
## This round: the colour placed (public, &"" = nothing yet), the slot (private) and the number (private until
## the round is decided, then everyone sees it).
var placed_color: StringName = &""
var placed_slot: int = -1
var placed_number: int = -1
## What everyone sees of the hand: the colour at each position, in the order the tiles lie (public), and which
## positions have been played. Which tile sits at which position is the owner's screen's business.
var layout: Array[StringName] = []
var gone: Array[bool] = []


func reset() -> void:
	tiles = []
	used = []
	assigned = false
	wins = 0
	colors_left = {}
	for color in GradationGame.SLOT_COLORS:
		colors_left[color] = int(colors_left.get(color, 0)) + 1
	set_layout(GradationGame.SLOT_COLORS)
	clear_placement()


func set_layout(colors: Array) -> void:
	layout.clear()
	gone.clear()
	for color in colors:
		layout.append(StringName(color))
		gone.append(false)


## The last free position of that colour (where a tile goes from when nobody chose the spot), or -1.
func last_free(color: StringName) -> int:
	for position in range(layout.size() - 1, -1, -1):
		if layout[position] == color and not gone[position]:
			return position
	return -1


func free_positions(color: StringName) -> Array[int]:
	var free: Array[int] = []
	for position in layout.size():
		if layout[position] == color and not gone[position]:
			free.append(position)
	return free


func clear_placement() -> void:
	placed_color = &""
	placed_slot = -1
	placed_number = -1


## The player numbered their tiles. `sorted_numbers` is [] for a copy that may not know them.
func assign(sorted_numbers: Array) -> void:
	assigned = true
	tiles = sorted_numbers.duplicate()
	used = []
	for slot in tiles.size():
		used.append(false)


func knows_tiles() -> bool:
	return tiles.size() == GradationGame.TILE_COUNT


## Slots still in hand (only when the tiles are known).
func free_slots() -> Array[int]:
	var free: Array[int] = []
	if knows_tiles():
		for slot in GradationGame.TILE_COUNT:
			if not bool(used[slot]):
				free.append(slot)
	return free


func place(color: StringName, slot: int, number: int, position: int = -1) -> void:
	placed_color = color
	placed_slot = slot
	placed_number = number
	colors_left[color] = maxi(int(colors_left.get(color, 0)) - 1, 0)
	if slot >= 0 and knows_tiles():
		used[slot] = true
	if position >= 0 and position < gone.size():
		gone[position] = true


func tiles_left() -> int:
	var count := 0
	for color in colors_left:
		count += int(colors_left[color])
	return count
