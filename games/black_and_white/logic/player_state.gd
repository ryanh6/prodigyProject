class_name BlackWhitePlayer
extends RefCounted
## Owns one player's hand, score and public placement information. (A "player" here is one side of the table, 0 or
## 1; in a three-player game BlackWhiteGame.table says which seat sits there.)

var hand: Array = []
var wins: int = 0
var black_left: int = 5
var white_left: int = 4
var placed_tile: int = -1
var placed_color: StringName = &""
## What everyone sees of the hand: the colour at each position, in the order the tiles lie (public), and which
## positions have been played. Which number sits where is nobody's business but the owner's (their screen decides).
var layout: Array[StringName] = []
var gone: Array[bool] = []


func reset(know_hand: bool) -> void:
	hand.clear()
	if know_hand:
		for tile in 9:
			hand.append(tile)
	wins = 0
	black_left = 5
	white_left = 4
	set_layout(BlackWhiteGame.DEFAULT_LAYOUT)
	clear_placement()


func set_layout(colors: Array) -> void:
	layout.clear()
	gone.clear()
	for color in colors:
		layout.append(StringName(color))
		gone.append(false)


func clear_placement() -> void:
	placed_tile = -1
	placed_color = &""


func place(tile: int, color: StringName, position: int = -1) -> void:
	placed_color = color
	if color == &"black":
		black_left -= 1
	else:
		white_left -= 1
	if position >= 0 and position < gone.size():
		gone[position] = true
	if tile >= 0:
		hand.erase(tile)
		placed_tile = tile


## The last position of that colour not played yet (where a tile goes from when nobody chose the spot), or -1.
func last_free(color: StringName) -> int:
	for position in range(layout.size() - 1, -1, -1):
		if layout[position] == color and not gone[position]:
			return position
	return -1


## Every free position of that colour.
func free_positions(color: StringName) -> Array[int]:
	var free: Array[int] = []
	for position in layout.size():
		if layout[position] == color and not gone[position]:
			free.append(position)
	return free
