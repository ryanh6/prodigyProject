class_name RoundTracker
extends Control
## The round visual: a row of diamonds joined by a path, one per round of the match, labelled R1, R2, ...,
## with an arrow over the current round. Gold runs up to and includes the current round's diamond; the rounds
## still to come are bronze. Art in assets/shared/round_tracker/ (diamonds 64 x 64, path 128 x 6, arrow 40 x 35).
##
## Only for a match with a fixed number of rounds (GameScreenBase.round_track). A long match does not show every
## round: past MAX_SHOWN rounds it shows them a page of PAGE_SIZE at a time (the page holding the current round),
## with the first and last round kept at the ends and "•••" standing for the rounds in between
## (14 rounds, round 3: R1 to R7, •••, R14; round 9: R1, •••, R8 to R14).
##
## set_rounds(total, current) is all a screen calls. The control draws itself centred in its rect at the size set by
## `diamond_size` (shrinking the spacing, never the diamonds, to fit a narrow rect) and asks for the height it needs as
## its minimum size.
##
## On a game screen it is always the same: the shared scene scenes/core/round_tracker.tscn, a direct child of the
## screen, which GameScreenBase places with place_on_screen(): at the top of the page inside the gold frame, centred
## across the middle half of the screen (a quarter of the way in to three quarters), at the SCREEN_ size. No game
## positions or sizes it itself. The round summary uses the same class at its own, bigger size.

const DIAMOND_COMPLETE: Texture2D = preload("res://assets/shared/round_tracker/diamond_complete.png")
const DIAMOND_INCOMPLETE: Texture2D = preload("res://assets/shared/round_tracker/diamond_incomplete.png")
const PATH_COMPLETE: Texture2D = preload("res://assets/shared/round_tracker/path_complete.png")
const PATH_INCOMPLETE: Texture2D = preload("res://assets/shared/round_tracker/path_incomplete.png")
const ARROW: Texture2D = preload("res://assets/shared/round_tracker/arrow_current.png")

## The art's own sizes (pixels): everything is drawn at diamond_size / ART_DIAMOND.
const ART_DIAMOND := 64.0
const ART_PATH_HEIGHT := 6.0
const ART_ARROW := Vector2(40, 35)

## Up to this many rounds are all shown; more are shown a page at a time.
const MAX_SHOWN := 9
const PAGE_SIZE := 7
const ELLIPSIS := "•••"

## Diamond centres are this many diamonds apart when there is room (closer in a narrow rect).
const SPACING := 4.2
const MIN_SPACING := 1.6
## Gap between the arrow's tip and the diamond, and between the diamond and its label (in diamonds).
const ARROW_GAP := 0.12
const LABEL_GAP := 0.18
## How far the arrow bobs (in diamonds) and how long one bob takes (seconds).
const BOB_HEIGHT := 0.08
const BOB_TIME := 1.4

## On a game screen: how much of the screen's width the row spans (the middle half), how far below the frame's
## lines its top stands (the same padding the games keep their pages inside), and its size.
const SCREEN_SHARE := 0.5
const SCREEN_FRAME_PADDING := 15.0
const SCREEN_DIAMOND_SIZE := 24.0
const SCREEN_FONT_SIZE := 16

const LABEL_COLOR := Color(0.17, 0.1, 0.05, 1)
const UPCOMING_LABEL_COLOR := Color(0.17, 0.1, 0.05, 0.55)

## How big a diamond is drawn (pixels). Everything else follows it.
@export var diamond_size: float = 30.0:
	set(value):
		diamond_size = maxf(value, 4.0)
		update_minimum_size()
		queue_redraw()
@export var font_size: int = 20:
	set(value):
		font_size = value
		update_minimum_size()
		queue_redraw()
var total_rounds: int = 0
## The round the arrow is over (1-based); 0 for none (nothing gold yet).
var current_round: int = 0
var _bob_clock: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # the 64 px art is drawn about half size
	resized.connect(queue_redraw)


## Shows `total` rounds with round `current` as the current one (clamped to 0..total).
func set_rounds(total: int, current: int) -> void:
	total_rounds = maxi(total, 0)
	current_round = clampi(current, 0, total_rounds)
	visible = total_rounds > 0
	update_minimum_size()
	queue_redraw()


## Puts the tracker where every game screen has it, for a screen of `screen_size` (the tracker is a direct child
## of that screen): the game-screen size, the middle half of the screen's width, the top of the page inside the
## frame. GameScreenBase calls it; games don't.
func place_on_screen(screen_size: Vector2) -> void:
	diamond_size = SCREEN_DIAMOND_SIZE
	font_size = SCREEN_FONT_SIZE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	var top := FrameLayout.inner_rect(screen_size, SCREEN_FRAME_PADDING).position.y
	var width := screen_size.x * SCREEN_SHARE
	position = Vector2((screen_size.x - width) / 2.0, top)
	size = Vector2(width, get_combined_minimum_size().y)


## What each place along the path shows, left to right: a round number, or 0 for "•••" (rounds left out).
func slots() -> Array[int]:
	var result: Array[int] = []
	if total_rounds <= 0:
		return result
	if total_rounds <= MAX_SHOWN:
		for round_index in total_rounds:
			result.append(round_index + 1)
		return result
	@warning_ignore("integer_division")
	var page_start := (maxi(current_round, 1) - 1) / PAGE_SIZE * PAGE_SIZE + 1
	var page_end := mini(page_start + PAGE_SIZE - 1, total_rounds)
	if page_start > 1:
		result.append(1)
		if page_start > 2:
			result.append(0)
	for round_number in range(page_start, page_end + 1):
		result.append(round_number)
	if page_end < total_rounds:
		if page_end < total_rounds - 1:
			result.append(0)
		result.append(total_rounds)
	return result


## The labels under the places along the path ("R1", ..., "•••" for rounds left out): for tests and tooltips.
func shown_labels() -> PackedStringArray:
	var labels := PackedStringArray()
	for slot in slots():
		labels.append(_label_for(slot))
	return labels


func _get_minimum_size() -> Vector2:
	var font := get_theme_default_font()
	var label_height := font.get_height(font_size) if font != null else float(font_size)
	var k := diamond_size / ART_DIAMOND
	var height := _top_room() + diamond_size + diamond_size * LABEL_GAP + label_height
	return Vector2(diamond_size + ART_ARROW.x * k, ceilf(height))


func _process(delta: float) -> void:
	if not is_visible_in_tree() or current_round <= 0:
		return
	_bob_clock = fmod(_bob_clock + delta, BOB_TIME)
	queue_redraw()


func _draw() -> void:
	var places := slots()
	if places.is_empty():
		return
	var k := diamond_size / ART_DIAMOND
	var path_height := maxf(ART_PATH_HEIGHT * k, 1.0)
	var spacing := _spacing(places.size())
	var row_width := spacing * (places.size() - 1)
	var left := (size.x - row_width) / 2.0
	var centre_y := _top_room() + diamond_size / 2.0
	var centres: Array[float] = []
	for index in places.size():
		centres.append(left + index * spacing)

	# The path: from the outer tip of one diamond to the outer tip of the next ("•••" has no diamond, so the
	# path runs through it). A stretch is gold when the place it leads to is reached.
	for index in range(1, places.size()):
		var from_x := centres[index - 1] + (diamond_size / 2.0 if places[index - 1] > 0 else 0.0)
		var to_x := centres[index] - (diamond_size / 2.0 if places[index] > 0 else 0.0)
		if to_x <= from_x:
			continue
		var reached := _place_round(places, index) <= current_round
		draw_texture_rect(PATH_COMPLETE if reached else PATH_INCOMPLETE,
			Rect2(from_x, centre_y - path_height / 2.0, to_x - from_x, path_height), false)

	var font := get_theme_default_font()
	var label_top := centre_y + diamond_size / 2.0 + diamond_size * LABEL_GAP
	for index in places.size():
		var round_number := places[index]
		var reached := _place_round(places, index) <= current_round
		if round_number > 0:
			draw_texture_rect(DIAMOND_COMPLETE if reached else DIAMOND_INCOMPLETE,
				Rect2(centres[index] - diamond_size / 2.0, centre_y - diamond_size / 2.0, diamond_size, diamond_size), false)
		if font != null:
			var text := _label_for(round_number)
			var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			draw_string(font, Vector2(centres[index] - width / 2.0, label_top + font.get_ascent(font_size)), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_COLOR if reached or round_number == 0 else UPCOMING_LABEL_COLOR)
		if round_number > 0 and round_number == current_round:
			var arrow_size := ART_ARROW * k
			var bob := sin(_bob_clock / BOB_TIME * TAU) * diamond_size * BOB_HEIGHT
			var arrow_bottom := centre_y - diamond_size / 2.0 - diamond_size * ARROW_GAP + bob
			draw_texture_rect(ARROW, Rect2(centres[index] - arrow_size.x / 2.0, arrow_bottom - arrow_size.y,
				arrow_size.x, arrow_size.y), false)


## Room above the diamonds for the arrow (and its bob).
func _top_room() -> float:
	var k := diamond_size / ART_DIAMOND
	return ART_ARROW.y * k + diamond_size * (ARROW_GAP + BOB_HEIGHT)


func _spacing(count: int) -> float:
	if count <= 1:
		return 0.0
	var room := maxf(size.x - diamond_size, 0.0) / (count - 1)
	return clampf(room, diamond_size * MIN_SPACING, diamond_size * SPACING)


## The round a place stands for when colouring: its own number, or for "•••" the first round it leaves out.
static func _place_round(places: Array[int], index: int) -> int:
	if places[index] > 0:
		return places[index]
	return places[index - 1] + 1 if index > 0 else 1


static func _label_for(round_number: int) -> String:
	return "R%d" % round_number if round_number > 0 else ELLIPSIS
