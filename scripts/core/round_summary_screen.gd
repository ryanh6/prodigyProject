class_name RoundSummaryScreen
extends Control
## The screen shown between rounds: the match background, the round visual (RoundTracker) at the top (or a
## "Round N" title for a game with no fixed number of rounds), and every player as
## just their icon with their score on its corner (ScoreStyle), ranked (1st top left ... last bottom right,
## ties going to the lower seat number), and "Click anywhere to continue". With only two players
## (the 1v1 games) nobody is re-ordered: the icons stay in the order the game gave them. Games ask for it
## through GameScreenBase.request_round_summary; Main slides it in from the right and, on the
## click, slides the game screen back in from the right. It knows nothing about any game's rules.
##
## Two display variants. In the 1v1 case the icons and scores are drawn much bigger, and the
## right-hand player's score hangs off the LEFT of their icon (so the two numbers face the middle).
## An entry may say "fewer_on_top": true (Heavy 13): a roster that needs two rows then puts the
## smaller row on top (7 players: 3 above, 4 below) instead of the other way round.
## Tied scores are ranked by the optional "recency" (see ranks_for).
## If an entry says "show_score": false (the middle race), no scores are drawn and the players
## are simply ranked 1st to last, even with two players.
##
## An entry may say "rank_badges": true: once the players have glided to their final places the top
## three get a faint gold, silver and bronze laurel wreath over their icon and the player(s) in last place
## a skull (RankBadge.kinds_for: tied players share an emblem). They fade in and stay still. Not with two
## players (nobody is ranked), nor when every score is the same. `final_badges` hands them on: Main gives
## them to the game screen when the summary closes, so they follow the players into the next round.
##
## Online, only the host (Player 1) may continue: set_can_continue(false, text) makes clicks do nothing
## and shows `text` ("Waiting for Player 1...") instead of the click hint.
##
## It plays a short animation: the standings from BEFORE the round show first, then the score
## boxes update to the new scores, then the players glide to their new ranked positions (not with
## two players, where the icons just stay put). Clicks are ignored until that has finished.

signal continue_requested
signal animation_finished

const CONTINUE_HINT := "Click anywhere to continue"
const LEAVE_HINT := "Click anywhere to leave"

const SeatScene: PackedScene = preload("res://scenes/core/round_summary_seat.tscn")
const SEAT_SIZE := Vector2(RoundSummarySeat.ICON_SIZE * 1.4, RoundSummarySeat.ICON_SIZE)   # roughly; see _apply_seat_metrics
const SEAT_WIDTH := SEAT_SIZE.x
const SEAT_GAP := 36.0
const ROW_GAP := 28.0

## The 1v1 layout: bigger everything.
const DUEL_ICON_SIZE := 320.0
const DUEL_GAP := 90.0

## Animation timing (seconds).
const INTRO_PAUSE := 0.7      ## the old standings sit still (covers the 0.4 s slide-in)
const SCORE_POP_TIME := 0.35  ## each changed score pops as its number changes
const AFTER_SCORES_PAUSE := 0.8
const MOVE_TIME := 0.8        ## players gliding to their new places
const END_PAUSE := 0.3

## Players up to this number keep the order the game gave them; more are ranked by score.
const MAX_UNRANKED_PLAYERS := 2
## Room kept free above (the title) and below (the hint) the seats. Big rosters shrink to fit.
const TOP_RESERVE := 96.0
## Extra room kept above the seats when the round visual (RoundTracker) stands under a title (the end-of-match
## results name the winner there).
const TRACKER_RESERVE := 94.0
## Between rounds the round visual takes the title's place at the top: this far down the page, and the room kept
## above the seats for it.
const TRACKER_ONLY_TOP := 10.0
const TRACKER_ONLY_RESERVE := 108.0
## Under a title it stands this far down the page.
const TRACKER_UNDER_TITLE_TOP := 90.0
const MIN_SEAT_SCALE := 0.3

@onready var background: TextureRect = %Background
@onready var page: Control = %Page
@onready var title_label: Label = %TitleLabel
@onready var round_tracker: RoundTracker = %RoundTracker
@onready var seat_layer: Control = %SeatLayer
@onready var hint_label: Label = %HintLabel

## One seat per player, indexed by player seat (NOT by screen position).
var seats: Array[RoundSummarySeat] = []
var _entries: Array = []
var _show_boxes: bool = true     # false: icons only, ranked 1st to last
var _duel: bool = false          # two players with scores: the big 1v1 layout
var _seat_size: Vector2 = SEAT_SIZE
var _icon_size: float = RoundSummarySeat.ICON_SIZE
var _seat_gap: float = SEAT_GAP
var _old_scores: Array[int] = []
var _new_scores: Array[int] = []
var _old_recency: Array[int] = []
var _new_recency: Array[int] = []
var _fewer_on_top: bool = false   # two rows: the smaller one on top
var _rank_badges: bool = false   # lay wreaths and a skull over the final standings
var _old_ranks: Array[int] = []   # per seat: screen slot before the round
var _new_ranks: Array[int] = []   # per seat: screen slot after the round
var _shown_ranks: Array[int] = []   # per seat: the slot it is in right now
var _animating: bool = false
var _can_continue: bool = true
var _continue_hint: String = CONTINUE_HINT
var _blink: Tween
var _anim: Tween


func _ready() -> void:
	resized.connect(_resize_page)
	_resize_page()


## `entries`: one Dictionary per player, in seat order (for a 1v1 game: in the order the icons
## should stand, left to right): {"icon": Texture2D, "score": int,
## "previous_score": int (optional: the score before this round; defaults to "score")}.
## `round_number`: the round that just finished: the "Round N" title of a game with no round visual (0 hides it).
## `title`, when not empty, is shown at the top whatever the round (the end-of-match results use it to name the
## winner); `hint` replaces "Click anywhere to continue" (the results say "...to leave").
## `round_track` shows the round visual (GameScreenBase.round_track): x the current round, y the number of rounds
## in the match. It takes the place of the "Round N" title at the top, or stands under `title`. Vector2i.ZERO (a
## match with no fixed number of rounds) shows none, and the "Round N" title is used instead.
func show_scores(background_texture: Texture2D, entries: Array, round_number: int = 0,
		title: String = "", hint: String = CONTINUE_HINT, round_track: Vector2i = Vector2i.ZERO) -> void:
	background.texture = background_texture
	round_tracker.set_rounds(round_track.y, round_track.x)
	_continue_hint = hint
	set_can_continue(true)
	# A new summary replaces whatever was showing, even one still animating.
	_stop_animation()
	_animating = false
	seats.clear()
	_entries = entries
	_old_scores.clear()
	_new_scores.clear()
	_old_recency.clear()
	_new_recency.clear()
	_fewer_on_top = false
	_rank_badges = false
	for entry in entries:
		var now := int(entry.get("score", 0))
		_new_scores.append(now)
		_old_scores.append(int(entry.get("previous_score", now)))
		var recent := int(entry.get("recency", -1))
		_new_recency.append(recent)
		_old_recency.append(int(entry.get("previous_recency", recent)))
		_fewer_on_top = _fewer_on_top or bool(entry.get("fewer_on_top", false))
		_rank_badges = _rank_badges or bool(entry.get("rank_badges", false))
	_show_boxes = true
	for entry in entries:
		_show_boxes = _show_boxes and bool(entry.get("show_score", true))
	_duel = _show_boxes and entries.size() <= MAX_UNRANKED_PLAYERS
	_apply_seat_metrics()
	if _duel:
		_old_ranks.clear()
		for seat in entries.size():
			_old_ranks.append(seat)
		_new_ranks = _old_ranks.duplicate()
	else:
		_old_ranks = ranks_for(_old_scores, _old_recency)
		_new_ranks = ranks_for(_new_scores, _new_recency)
	if title != "":
		title_label.text = title
	elif round_tracker.visible:
		title_label.text = ""   # the round visual says which round it is
	else:
		title_label.text = "Round %d" % round_number if round_number > 0 else ""
	title_label.visible = title_label.text != ""
	_place_tracker()
	_stop_animation()
	_resize_page()
	_build_seats()
	_start_animation()


func _apply_seat_metrics() -> void:
	if _duel:
		_icon_size = DUEL_ICON_SIZE
		_seat_gap = DUEL_GAP
	else:
		_icon_size = RoundSummarySeat.ICON_SIZE
		_seat_gap = SEAT_GAP
	var width := _icon_size + (RoundSummarySeat.room_for(_icon_size, _duel) if _show_boxes else 0.0)   # a duel has a score hanging off the left
	_seat_size = Vector2(width, _icon_size)


## The screen slot (0 = first place, top left) of every seat: highest score first. Equal scores:
## the player who received penalty points most recently ranks lower (`recency` is per seat, a number
## that grows with time, -1 = never; leave it out and nobody has one). Still tied: the lower seat
## number first. Static so games and tests can use the same rule.
static func ranks_for(scores: Array, recency: Array = []) -> Array[int]:
	var order: Array = range(scores.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		if int(scores[a]) != int(scores[b]):
			return int(scores[a]) > int(scores[b])
		var recent_a := int(recency[a]) if a < recency.size() else -1
		var recent_b := int(recency[b]) if b < recency.size() else -1
		if recent_a != recent_b:
			return recent_a < recent_b
		return a < b)
	var ranks: Array[int] = []
	ranks.resize(scores.size())
	for slot in order.size():
		ranks[order[slot]] = slot
	return ranks


## Whether a click on this screen continues. When it doesn't, `waiting_text` replaces the hint.
func set_can_continue(can_continue: bool, waiting_text: String = "") -> void:
	_can_continue = can_continue
	hint_label.text = _continue_hint if can_continue else waiting_text


## True once the animation is over: only then does a click continue.
func is_ready_to_continue() -> bool:
	return not _animating


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if not _animating and _can_continue:
			continue_requested.emit()


func _resize_page() -> void:
	if background == null or background.texture == null:
		return
	var bounds := FrameLayout.inner_rect(size, 15)
	page.position = bounds.position
	page.size = bounds.size
	if not _entries.is_empty() and not seats.is_empty():
		# A resize mid-animation just jumps to the end of it (rare, and always safe).
		if _animating:
			_finish_animation_now()
		else:
			for seat in seats:
				seat.scale = Vector2.ONE * seat_scale(seats.size())
			_place_seats(_shown_ranks, false)


# --- Layout ---------------------------------------------------------------------------------

## Room kept free above the seats: the title, the round visual, or the title with the round visual under it.
func top_reserve() -> float:
	var tracker_shown := round_tracker != null and round_tracker.visible
	if tracker_shown and not title_label.visible:
		return TRACKER_ONLY_RESERVE
	return TOP_RESERVE + (TRACKER_RESERVE if tracker_shown else 0.0)


## The round visual stands at the very top when there is no title, under the title when there is one.
func _place_tracker() -> void:
	var top := TRACKER_UNDER_TITLE_TOP if title_label.visible else TRACKER_ONLY_TOP
	var height := round_tracker.offset_bottom - round_tracker.offset_top
	round_tracker.offset_top = top
	round_tracker.offset_bottom = top + height


## How much the seats are scaled down so every row fits between the title and the hint (1.0 for
## the usual handful of players; a 13-player race needs less).
func seat_scale(count: int) -> float:
	if count <= 0 or page.size.x <= 0.0:
		return 1.0
	var available := page.size.y - top_reserve() - TOP_RESERVE
	var scale_now := 1.0
	while scale_now > MIN_SEAT_SCALE:
		var per_row_max := maxi(1, int((page.size.x + _seat_gap * scale_now) / ((_seat_size.x + _seat_gap) * scale_now)))
		var row_count := maxi(1, ceili(float(count) / per_row_max))
		var block := row_count * _seat_size.y * scale_now + (row_count - 1) * ROW_GAP * scale_now
		if block <= available:
			return scale_now
		scale_now -= 0.05
	return MIN_SEAT_SCALE


## How many players stand in each row: as few rows as fit the width, filled as evenly as possible.
## When the rows can't be exactly even, the extra players go in the first rows (7 players: 4 above,
## 3 below), or with "fewer_on_top" in the last rows (3 above, 4 below).
func row_sizes(count: int, per_row_max: int) -> Array[int]:
	var sizes: Array[int] = []
	var row_count := maxi(1, ceili(float(count) / per_row_max))
	var base := count / row_count
	var extra := count % row_count
	for row in row_count:
		if _fewer_on_top:
			sizes.append(base + (1 if row >= row_count - extra else 0))
		else:
			sizes.append(base + (1 if row < extra else 0))
	return sizes


## Top-left corner (inside the page) of every screen slot: players in as few, evenly filled rows
## as fit the width (7 players: 4 + 3, or 3 + 4 with "fewer_on_top"), each row centred, the whole
## block centred.
func slot_positions(count: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if count <= 0 or page.size.x <= 0.0:
		return result
	var k := seat_scale(count)
	var seat_w := _seat_size.x * k
	var seat_h := _seat_size.y * k
	var gap := _seat_gap * k
	var row_gap := ROW_GAP * k
	var per_row_max := maxi(1, int((page.size.x + gap) / (seat_w + gap)))
	var sizes := row_sizes(count, per_row_max)
	var block_height := sizes.size() * seat_h + (sizes.size() - 1) * row_gap
	var top := top_reserve() + (page.size.y - top_reserve() - TOP_RESERVE - block_height) / 2.0
	for row in sizes.size():
		var row_width := sizes[row] * seat_w + (sizes[row] - 1) * gap
		var left := (page.size.x - row_width) / 2.0
		for in_row in sizes[row]:
			result.append(Vector2(left + in_row * (seat_w + gap), top + row * (seat_h + row_gap)))
	return result


func _build_seats() -> void:
	for child in seat_layer.get_children():
		seat_layer.remove_child(child)
		child.queue_free()
	seats.clear()
	for seat_index in _entries.size():
		var seat := SeatScene.instantiate() as RoundSummarySeat
		seat_layer.add_child(seat)
		seat.configure(_icon_size, _duel and seat_index == 1, _show_boxes)
		seat.size = _seat_size
		seat.scale = Vector2.ONE * seat_scale(_entries.size())
		seat.show_seat(_entries[seat_index].get("icon") as Texture2D, _old_scores[seat_index])
		seats.append(seat)
	_shown_ranks = _old_ranks.duplicate()
	_place_seats(_shown_ranks, false)


## Put every seat in the slot given for it (snapping; the animation tweens instead).
func _place_seats(ranks: Array[int], _animate: bool) -> void:
	var slots := slot_positions(seats.size())
	if slots.size() != seats.size():
		return
	for seat_index in seats.size():
		seats[seat_index].position = slots[ranks[seat_index]]


# --- Animation ------------------------------------------------------------------------------

func _start_animation() -> void:
	_animating = true
	hint_label.visible = false
	if _blink != null:
		_blink.kill()
	if seats.is_empty():
		_finish_animation_now()
		return
	_anim = Motion.tween(self)
	_anim.tween_interval(INTRO_PAUSE)
	# 1) The scores change (every box that changed pops at the same moment).
	_anim.tween_callback(_update_scores)
	_anim.tween_interval(SCORE_POP_TIME + AFTER_SCORES_PAUSE)
	# 2) The players glide to their new places (only if anybody actually moves).
	_anim.tween_callback(_move_seats)
	_anim.tween_interval(_move_duration() + END_PAUSE)
	_anim.tween_callback(_finish_animation_now.bind(true))


func _update_scores() -> void:
	for seat_index in seats.size():
		if _new_scores[seat_index] != _old_scores[seat_index]:
			seats[seat_index].change_score(_new_scores[seat_index], SCORE_POP_TIME)


func _move_duration() -> float:
	return MOVE_TIME if _new_ranks != _old_ranks else 0.0


func _move_seats() -> void:
	if _new_ranks == _old_ranks:
		return
	var slots := slot_positions(seats.size())
	if slots.size() != seats.size():
		return
	var move := Motion.tween(self).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	for seat_index in seats.size():
		if _new_ranks[seat_index] != _old_ranks[seat_index]:
			seats[seat_index].z_index = 1   # the ones that move draw above the ones that stay
			move.tween_property(seats[seat_index], "position", slots[_new_ranks[seat_index]], MOVE_TIME)
	_shown_ranks = _new_ranks.duplicate()


## Snap to the final state (scores and places), allow clicks, and show the hint. `fade_badges` is
## true when the animation ran its course, so the rank emblems fade in (otherwise they just appear).
func _finish_animation_now(fade_badges: bool = false) -> void:
	_stop_animation()
	for seat_index in seats.size():
		seats[seat_index].show_seat(_entries[seat_index].get("icon") as Texture2D, _new_scores[seat_index])
		seats[seat_index].z_index = 0
	_shown_ranks = _new_ranks.duplicate()
	_place_seats(_shown_ranks, false)
	_apply_badges(fade_badges)
	_animating = false
	hint_label.visible = true
	hint_label.modulate.a = 1.0
	_blink = Motion.blink(hint_label, Motion.HINT_BLINK_LOW, Motion.HINT_BLINK_TIME)
	animation_finished.emit()


## The emblems for the final standings, per seat (RankBadge.Kind): none if badges weren't asked for, with two
## players, or if everybody is level.
func final_badges() -> Array[int]:
	var kinds := RankBadge.kinds_for(_new_scores, _new_recency)
	if not _rank_badges or _duel:
		kinds.fill(RankBadge.Kind.NONE)
	return kinds


## The emblems a summary of `entries` would hand on (final_badges) without showing it, for a replay, which skips
## the summary. Empty when it would hand none on.
static func badges_for(entries: Array) -> Array:
	var scores: Array[int] = []
	var recency: Array[int] = []
	var wanted := false
	var boxes := true
	for entry in entries:
		scores.append(int(entry.get("score", 0)))
		recency.append(int(entry.get("recency", -1)))
		wanted = wanted or bool(entry.get("rank_badges", false))
		boxes = boxes and bool(entry.get("show_score", true))
	if not wanted or (boxes and entries.size() <= MAX_UNRANKED_PLAYERS):
		return []
	return RankBadge.kinds_for(scores, recency)


## True when the summary on show asked for rank emblems.
func wants_badges() -> bool:
	return _rank_badges and not _duel


func _apply_badges(fade: bool) -> void:
	var kinds := final_badges()
	for seat_index in seats.size():
		seats[seat_index].set_badge(kinds[seat_index] if seat_index < kinds.size() else RankBadge.Kind.NONE, fade)


func _stop_animation() -> void:
	if _anim != null:
		_anim.kill()
		_anim = null
	for seat in seats:
		if is_instance_valid(seat):
			seat.stop_tweens()
