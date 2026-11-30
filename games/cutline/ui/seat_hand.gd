class_name CutlineSeatHand
extends GridContainer
## A player's hand, drawn small under their portrait on the roster (the way Middle Race hangs each player's
## cards under their portrait). Two sets of 1-6 make twelve cards, so the hand is a fixed grid of twelve slots,
## six across and two down: a card sits in the column of its value, and a card that has been placed leaves its
## slot empty instead of the rest sliding along, so what is left is easy to read at a glance.
##
## It shows one of two things and only what it is told (the screen decides what may be seen, see the PRIVACY
## note on CutlineScreen):
##   show_open(values, playable)       the numbers. Clicking one selects it (clicking it again puts it back);
##                                     `card_chosen` says which value is selected now, or 0. Only the player's own
##                                     hand is ever open, and only that player's own turn makes it playable.
##   show_hidden(count, colour)        `count` face-down cards in the player's colour: how many cards they hold,
##                                     never which.
## Two cards of the same value are interchangeable, so what is played is a value; but the card that rises is the
## one that was clicked (a card in the second row rises itself, not its twin in the first row).
## Every slot is a PlayingCard (the project's one card), so a playable card pops up under the mouse, rises with the
## gold outline when selected, and looks like every other card. With an owner seat (set_owner_seat) the cards use the
## card artwork in that seat's colour; without one they are plain numbered cards.

signal card_chosen(value: int)

const COLUMNS_COUNT := 6
const SLOT_COUNT := 12
## Card height (PlayingCard: the width follows, 19 px).
const CARD_HEIGHT := 27.0
const GAP := 2
const DIMMED := Color(1, 1, 1, 0.7)

## Slot contents: a card value (1-6), or one of these.
const EMPTY := 0
const BACK := -1

var selected_value: int = 0:
	set(value):
		selected_value = value
		if value == 0:
			_selected_slot = -1
## The slot that was clicked to select `selected_value` (-1: none, or the value was set directly).
var _selected_slot: int = -1
## The slot that was raised when the selection was last cleared (a card is cleared just before it is played), so
## the card that leaves the hand is the one the player picked, and its twin stays where it is.
var _released_slot: int = -1
## Value -> the slot the last `show_open` emptied for it (where a played card flies from).
var _vacated: Dictionary = {}

var _slots: Array[PlayingCard] = []
var _contents: Array[int] = []
var _playable: bool = false
## True while the hand is drawn face up (show_open), false while it is backs (show_hidden).
var _open: bool = false
var _back_colour: Color = Color.GRAY
var _owner_seat: int = -1


## Built in `_init` so a hand can be filled before it is in the tree.
func _init() -> void:
	columns = COLUMNS_COUNT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("h_separation", GAP)
	# Each card keeps head-room above it to pop up into; the second row tucks its head-room behind the first row
	# (a card only takes the mouse over itself, never over its head-room), so the rows sit GAP apart.
	add_theme_constant_override("v_separation", GAP - roundi(headroom()))
	for index in SLOT_COUNT:
		var slot := PlayingCard.new()
		slot.set_card_height(CARD_HEIGHT)
		slot.pressed.connect(_on_slot_pressed.bind(index))
		add_child(slot)
		_slots.append(slot)
		_contents.append(EMPTY)
	_paint_all()


## The head-room above the first row of cards, which the seat tucks away (PlayerPanel.set_hand_headroom).
static func headroom() -> float:
	return PlayingCard.headroom_for_height(CARD_HEIGHT)


## Who this hand belongs to. (Kept for callers; nothing is shown on hover.)
func set_owner_name(_display_name: String) -> void:
	pass


## Which seat this hand belongs to, so its cards are drawn in that seat's colour.
func set_owner_seat(seat: int) -> void:
	_owner_seat = seat
	_paint_all()


## The numbers of the cards still held, in the slots by value. `playable`: they can be clicked now.
## A card stays in its slot while it is held: when one copy of a value leaves, the one the player picked goes and
## its twin stays put (so playing the top-row 4 leaves the bottom-row 4 where it was).
func show_open(values: Array, playable: bool) -> void:
	var before := _contents.duplicate() if _open else []
	_vacated.clear()
	for index in SLOT_COUNT:
		_contents[index] = EMPTY
	for value in CutlinePlayer.VALUES:
		var copies := mini(values.count(value), CutlinePlayer.SETS)
		var column := value - 1
		var keep: Array[int] = []
		for row in CutlinePlayer.SETS:
			var slot := row * COLUMNS_COUNT + column
			if not before.is_empty() and int(before[slot]) == value:
				keep.append(slot)
		while keep.size() > copies:
			var gone: int = _released_slot if keep.has(_released_slot) else keep.back()
			keep.erase(gone)
			_vacated[value] = gone
		for row in CutlinePlayer.SETS:
			var slot := row * COLUMNS_COUNT + column
			if keep.size() < copies and not keep.has(slot):
				keep.append(slot)
		for slot in keep:
			_contents[slot] = value
	if not _vacated.is_empty():
		_released_slot = -1   # used (kept until a card actually leaves: the redraw before the move arrives keeps it)
	_open = true
	_playable = playable
	if selected_value != 0 and (not playable or not values.has(selected_value)):
		clear_selection()
	elif _selected_slot >= 0 and _contents[_selected_slot] != selected_value:
		_selected_slot = -1   # that copy is gone: the other copy of the value is the raised one
	_paint_all()


## `count` face-down cards in `colour`.
func show_hidden(count: int, colour: Color) -> void:
	for index in SLOT_COUNT:
		_contents[index] = BACK if index < count else EMPTY
	_open = false
	_back_colour = colour
	_playable = false
	if selected_value != 0:
		clear_selection()
	_paint_all()


func clear_selection() -> void:
	if selected_value == 0:
		return
	_released_slot = _raised_slot()
	selected_value = 0
	_paint_all()
	card_chosen.emit(0)


## True when the numbers are showing (and not just backs).
func is_open() -> bool:
	return _contents.any(func(content: int) -> bool: return content > 0)


## How many cards are drawn, face up or face down.
func card_count() -> int:
	return _contents.filter(func(content: int) -> bool: return content != EMPTY).size()


## The numbers showing, by slot order (column 1-6 of the first row, then the second).
func open_values() -> Array[int]:
	var values: Array[int] = []
	for content in _contents:
		if content > 0:
			values.append(content)
	return values


## The card showing the first card of this value (tests click it).
func button_for(value: int) -> PlayingCard:
	for index in SLOT_COUNT:
		if _contents[index] == value and value > 0:
			return _slots[index]
	return null


## The slot a card of `value` was just played from (it is empty now): where a card flies from when it is placed.
## For a face-down hand it is the slot just after the last back; for an open hand, the emptied slot in that
## value's column.
func slot_played_from(value: int) -> PlayingCard:
	if _open and _vacated.has(value):
		return _slots[int(_vacated[value])]
	if _open and value >= 1 and value <= COLUMNS_COUNT:
		var column := value - 1
		var second := _slots[COLUMNS_COUNT + column]
		return second if _contents[column] > 0 else _slots[column]
	return _slots[clampi(card_count(), 0, SLOT_COUNT - 1)]


func is_playable() -> bool:
	return _playable


func _on_slot_pressed(index: int) -> void:
	var value := _contents[index]
	if not _playable or value <= 0:
		return
	if selected_value == value and _raised_slot() == index:
		selected_value = 0   # the raised card was clicked again: put it back
	elif selected_value == value:
		_selected_slot = index   # the other copy of the same value: it rises instead, still the same value
		_paint_all()
		return
	else:
		selected_value = value
		_selected_slot = index
	_released_slot = -1
	_paint_all()
	card_chosen.emit(selected_value)


## The slot drawn raised: the clicked card; without one (a selection set from outside), the first of that value.
func _raised_slot() -> int:
	if selected_value == 0:
		return -1
	if _selected_slot >= 0 and _contents[_selected_slot] == selected_value:
		return _selected_slot
	return _contents.find(selected_value)


func _paint_all() -> void:
	var raised := _raised_slot()
	for index in SLOT_COUNT:
		_paint(_slots[index], _contents[index], index == raised)


func _paint(slot: PlayingCard, content: int, chosen: bool) -> void:
	if content == EMPTY:
		slot.show_empty()
	elif content == BACK:
		slot.back_colour = _back_colour
		slot.show_back(CutlineCards.back(_owner_seat) if _owner_seat >= 0 else null)
	else:
		slot.show_face(CutlineCards.face(_owner_seat, content) if _owner_seat >= 0 else null, str(content))
	slot.disabled = not (_playable and content > 0)
	slot.set_selected(chosen)
	slot.modulate = DIMMED if content > 0 and not _playable else Color.WHITE
