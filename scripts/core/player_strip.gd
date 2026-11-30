class_name PlayerStrip
extends HBoxContainer
## The row of players along a game's screen, reusable by any game: one PlayerPanel per player, all the same width,
## shrinking together to fit the page, and ALWAYS drawn left to right in the order the players play.
##
## The strip owns the seats and nothing about the game. The screen tells it who is active and who may be
## clicked, and puts each seat's numbers and lines on the seat itself (`seats[seat].set_score(...)`).
##
##   strip.setup(icons, game)                one seat per icon, named by PlayerInfo.display_name, following
##                                           `game.play_order()` (GameLogic). A game with its own seat scene (a
##                                           PlayerPanel subclass) passes it third: setup(icons, game, MySeatScene)
##   strip.set_active_seat(3)                that seat lifts, the others fade (-1: nobody's turn)
##   strip.set_targetable_seats([0, 1, 5])   exactly these seats can be clicked
##   strip.seat_chosen                       a clickable seat was clicked (the seat's id)
##
## Turn order: the strip asks `game.play_order()` again every time the screen marks the seats (`set_active_seat`,
## `set_targetable_seats`, `clear_marks`) or calls `refresh_order()`, so it follows the game with no extra code. When
## the order changes the seats glide to their new places (PlayerPanel.glide_from, the same glide every panel uses).
## `seats` stays indexed by seat id whatever the order on screen.

signal seat_chosen(seat: int)

const SeatScene: PackedScene = preload("res://scenes/core/player_seat.tscn")
## A seat is never wider or narrower than this, whatever the number of players.
const MAX_SEAT_WIDTH := 132.0
const MIN_SEAT_WIDTH := 84.0
## The biggest portrait; a narrow seat uses a smaller one (the seat's width less the room for its margins).
const SEAT_SIDE_ROOM := 24.0

## The largest portrait, in pixels. A game with little room under its players sets this lower.
var max_icon_size: float = PlayerPanel.DEFAULT_ICON:
	set(value):
		max_icon_size = value
		_fit()

## One panel per player, indexed by seat id (a PlayerSeat, or the game's own PlayerPanel subclass).
var seats: Array[PlayerPanel] = []
## The game whose play order the strip follows (null: seat order, or whatever `set_display_order` says).
var _game: GameLogic
## The seat ids in the order they are drawn, left to right.
var _display_order: Array[int] = []
var _order_pending: bool = false
var _animate_next: bool = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_fit()


## Builds one seat per entry of `icons` (the portrait of seat 0, 1, ...). Names come from PlayerInfo. With `game`, the
## seats follow its play order from now on; `seat_scene` (a scene whose root is a PlayerPanel) replaces the plain seat.
func setup(icons: Array, game: GameLogic = null, seat_scene: PackedScene = SeatScene) -> void:
	for seat in seats:
		seat.queue_free()
		remove_child(seat)
	seats.clear()
	_display_order.clear()
	_game = game
	for index in icons.size():
		var seat := seat_scene.instantiate() as PlayerPanel
		add_child(seat)
		seat.show_player(index, PlayerInfo.display_name(index), icons[index] as Texture2D)
		seat.chosen.connect(func(chosen_seat: int) -> void: seat_chosen.emit(chosen_seat))
		seats.append(seat)
		_display_order.append(index)
	_fit()
	refresh_order(false)


## Follows `game.play_order()` from now on (setup can do this too).
func follow(game: GameLogic) -> void:
	_game = game
	refresh_order()


## Re-reads the game's play order and, if it changed, moves the seats there (gliding, unless `animate` is false).
func refresh_order(animate: bool = true) -> void:
	if _game != null:
		_set_order(_game.play_order(), animate)


## Draws the seats left to right in `order` (seat ids), for a strip that has no game to follow. A seat missing from
## `order` follows the listed ones in seat order, an unknown or repeated id is ignored, and an empty `order` is plain
## seat order. Moves the seats (at the end of the frame): `seats` is still indexed by seat id.
func set_display_order(order: Array, animate: bool = true) -> void:
	_set_order(order, animate)


func _set_order(order: Array, animate: bool) -> void:
	var wanted: Array[int] = []
	for entry in order:
		var id := int(entry)
		if id >= 0 and id < seats.size() and not wanted.has(id):
			wanted.append(id)
	for index in seats.size():
		if not wanted.has(index):
			wanted.append(index)
	if wanted == _display_order:
		return
	_display_order = wanted
	_animate_next = _animate_next or animate
	if not _order_pending:
		_order_pending = true
		_apply_order.call_deferred()   # deferred: a screen may bind while its parent is still adding children


func _apply_order() -> void:
	_order_pending = false
	var animate := _animate_next and is_visible_in_tree()
	_animate_next = false
	var before: Dictionary = {}
	for seat in seats:
		before[seat] = (seat as Control).position
	for position in _display_order.size():
		if position < seats.size() and seats[_display_order[position]].get_parent() == self:
			move_child(seats[_display_order[position]], position)
	if not animate:
		return
	# The container puts each seat in its new place when it next sorts; then each moved seat steps back to where it
	# was and glides over. When a glide ends the strip sorts again, in case the layout changed underneath it.
	sort_children.connect(func() -> void:
		for seat: PlayerPanel in seats:
			seat.glide_from(before[seat], queue_sort), CONNECT_ONE_SHOT)
	queue_sort()


## The seat ids in the order they are drawn, left to right.
func display_order() -> Array[int]:
	return _display_order.duplicate()


## Whose turn it is: that seat lifts and the others fade. -1: nobody's turn, everyone in full colour.
func set_active_seat(active: int, animate: bool = true) -> void:
	refresh_order(animate)
	for index in seats.size():
		if active < 0:
			seats[index].set_idle(animate)
		else:
			seats[index].set_active(index == active, animate)


## Exactly the seats in `allowed` can be clicked; every other seat cannot.
func set_targetable_seats(allowed: Array) -> void:
	refresh_order()
	for index in seats.size():
		seats[index].set_pickable(allowed.has(index))


## Nothing active, nothing clickable.
func clear_marks() -> void:
	set_active_seat(-1)
	set_targetable_seats([])


## The seat width the strip would give each of `count` seats in `available` pixels.
static func seat_width_for(available: float, count: int, gap: float) -> float:
	if count <= 0:
		return MAX_SEAT_WIDTH
	return clampf(floorf((available - gap * (count - 1)) / count), MIN_SEAT_WIDTH, MAX_SEAT_WIDTH)


## The portrait a seat of `seat_width` gets: every portrait is centred in its seat, and never so big that the
## score hanging off it ("88pts", ScoreStyle) reaches the next seat's portrait.
func icon_size_for(seat_width: float) -> float:
	var with_score := floorf(seat_width / (1.0 + ScoreStyle.hang_room(100.0) / 100.0))
	return minf(max_icon_size, minf(seat_width - SEAT_SIDE_ROOM, with_score))


func _fit() -> void:
	if seats.is_empty():
		return
	var width := seat_width_for(size.x, seats.size(), float(get_theme_constant("separation")))
	var icon := icon_size_for(width)
	for seat in seats:
		seat.custom_minimum_size.x = width
		seat.set_icon_size(icon)
