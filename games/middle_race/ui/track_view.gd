class_name MiddleRaceTrackView
extends Control

const Rules = preload("res://games/middle_race/logic/middle_race_game.gd")
const PieceScene = preload("res://games/middle_race/scenes/piece_view.tscn")

var _pieces: Dictionary[int, MiddleRacePieceView] = {}

## The track is the pre-drawn gameBoard.png (START, spaces 1..29, GOAL). The art already
## contains the grid and numbers, so this view only draws the texture and positions pieces
## over its cells. Measurements below are in source-image pixels.
const BOARD: Texture2D = preload("res://games/middle_race/assets/gameBoard.png")
## The whole table is drawn (felt, grid and the rounded lower arc). Only the band down to a
## margin below the numbers counts toward the track's layout height, so the turn area that
## follows in the page is laid out over the arc and sits on the table.
const BOARD_SRC := Rect2(37, 132, 1948, 625)
const LAYOUT_BOTTOM := 512.0  # source-image y where the layout height ends
const GRID_TOP := 253.0
const GRID_BOTTOM := 455.0
## Pieces stand this far (source-image pixels) above the bottom of their space. Small, so they
## sit low and may cover the tile number. Fixed, so taller spaces do not lift them.
const PIECE_BASE := 10.0
## START and GOAL are narrow end cells (their letters are stacked sideways), so the 29 spaces
## between them are wide. Must match tools/rebuild_board.py.
const START_LEFT := 79.0  # left edge of the START cell
const FIRST_LEFT := 127.0  # left edge of space 1 (right edge of START)
const GOAL_LEFT := 1895.5  # left edge of the GOAL cell (right edge of the last space)
const GOAL_RIGHT := 1943.5

var race: Rules
var tokens: Array[Texture2D] = []
var _from: Dictionary = {}
var _to: Dictionary = {}
var _move_tween: Tween
var _moving: Array = []
var motion: float = 1.0:
	set(value):
		motion = value
		refresh()


func piece_boxes() -> Dictionary:
	var result: Dictionary = {}
	if race == null:
		return result
	for space in range(Rules.GOAL + 1):
		result.merge(_space_boxes(space, _cell_rect(space)))
	return result


## Layout height per pixel of width, so a page can pick the widest track that still fits.
static func height_ratio() -> float:
	return (LAYOUT_BOTTOM - BOARD_SRC.position.y) / BOARD_SRC.size.x


## Scale from source-image pixels to this control.
func _scale() -> float:
	return size.x / BOARD_SRC.size.x


## Control-space rectangle of one board cell (0 = START, Rules.GOAL = GOAL).
func _cell_rect(space: int) -> Rect2:
	var left := START_LEFT
	var right := FIRST_LEFT
	if space == Rules.GOAL:
		left = GOAL_LEFT
		right = GOAL_RIGHT
	elif space > 0:
		var width := (GOAL_LEFT - FIRST_LEFT) / float(Rules.GOAL - 1)
		left = FIRST_LEFT + (space - 1) * width
		right = left + width
	var k := _scale()
	return Rect2(
		Vector2((left - BOARD_SRC.position.x) * k, (GRID_TOP - BOARD_SRC.position.y) * k),
		Vector2((right - left) * k, (GRID_BOTTOM - GRID_TOP) * k))


## The board keeps its aspect ratio, so the track's height follows its width. The arc below
## LAYOUT_BOTTOM is drawn past the control's bottom edge, behind whatever the page puts there.
func _get_minimum_size() -> Vector2:
	return Vector2(0, ceilf((LAYOUT_BOTTOM - BOARD_SRC.position.y) * _scale()))


func animate_from(previous: Dictionary, duration: float, moved: Array) -> void:
	_moving = moved
	_from = previous
	_to = piece_boxes()
	motion = 0.0
	_move_tween = Motion.tween(self).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_move_tween.tween_property(self, "motion", 1.0, duration)
	await Motion.pause(self, duration)


func hold(previous: Dictionary) -> void:
	_moving = []
	_from = previous
	_to = previous
	motion = 0.0


func snap() -> void:
	if _move_tween != null:
		_move_tween.kill()
	_from.clear()
	_to.clear()
	_moving = []
	motion = 1.0


func _draw() -> void:
	if race == null:
		return
	draw_texture_rect_region(BOARD, Rect2(Vector2.ZERO, Vector2(size.x, size.x * BOARD_SRC.size.y / BOARD_SRC.size.x)), BOARD_SRC)


func _ready() -> void:
	resized.connect(refresh)
	resized.connect(update_minimum_size)


## Synchronize persistent piece scenes separately from drawing the track.
func refresh() -> void:
	queue_redraw()
	if race == null or not is_inside_tree():
		return
	var boxes := piece_boxes()
	for seat in _pieces:
		_pieces[seat].visible = boxes.has(seat)
	var index := 0
	for seat in boxes:
		var box: Rect2 = boxes[seat]
		if motion < 1.0 and _from.has(seat) and _to.has(seat):
			var old: Rect2 = _from[seat]
			var destination: Rect2 = _to[seat]
			box = Rect2(old.position.lerp(destination.position, motion), old.size.lerp(destination.size, motion))
		if not _pieces.has(seat):
			var piece := PieceScene.instantiate() as MiddleRacePieceView
			add_child(piece)
			_pieces[seat] = piece
		var piece := _pieces[seat]
		piece.show()
		move_child(piece, index)
		index += 1
		piece.present(tokens[race.racers[seat].role], box,
			_moving.has(seat) or (not race.complete and seat == race.action_player()))


func _space_boxes(space: int, cell: Rect2) -> Dictionary:
	var boxes: Dictionary = {}
	var seats: Array[int] = []
	for seat in race.racers.size():
		var racer := race.racers[seat]
		if racer.position == space and racer.role >= 0:
			seats.append(seat)
	if seats.is_empty():
		return boxes
	# A fixed piece size keeps crowded spaces legible. Pieces are portrait: they stand as tall as
	# the old square ones were wide, with the token art's own proportions so it is never
	# squashed. Stack up to six in each cascade, with another slightly offset column for
	# larger groups.
	var height := clampf(size.x * 0.06, 56.0, 68.0)
	var width := height * MiddleRacePieceView.ASPECT
	var columns := ceili(float(seats.size()) / 6.0)
	for index in seats.size():
		var seat := seats[index]
		@warning_ignore("integer_division")
		var column := index / 6
		var row := index % 6
		var rows := mini(6, seats.size() - column * 6)
		var x := cell.get_center().x - width / 2.0 + (column - (columns - 1) / 2.0) * 14
		var y := cell.end.y - PIECE_BASE * _scale() - height - (rows - 1 - row) * 18
		boxes[seat] = Rect2(Vector2(x, y), Vector2(width, height))
	return boxes
