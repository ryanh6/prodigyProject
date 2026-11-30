class_name GemMarketBoard
extends Control
## The game board (assets/board.png): every card on the table sits in one of its slots. Top left, the common zone's
## three cards (they set the multipliers); top right, the discard; along the bottom, one card per player, in the
## order the players play (`set_player_order`), so each card sits right above its owner in the player strip.
## Between the common zone and the discard is an empty stretch of board: the screen puts its buttons there
## (`centre`). Under the common zone there is room for a note (`set_note`), empty by default. In cursed mode the
## discard is the cursed zone, and a label under it says so (`set_cursed`). The deck (`deck`, a CardDeckView of
## this game's cards) sits in the middle of the free stretch: it shuffles and deals at the start of every round.
##
## The board keeps the art's shape (it is fitted into whatever room it gets and centred), and lays the cards out
## over the slots of the art whenever it is resized. Like every component it only shows what it is told and emits
## intent: `common_chosen`, `discard_chosen`, `player_chosen`. The screen decides what is face up and what may be
## clicked.

signal common_chosen(index: int)
signal discard_chosen
signal player_chosen(seat: int)

const CardScene: PackedScene = preload("res://games/gem_market_exchange/scenes/card_view.tscn")

## Measurements of assets/board.png, in its own pixels. If the art is replaced, update these.
const ART_SIZE := Vector2(2172.0, 724.0)
## A slot's outer edge (white line included) and the width of that line.
const SLOT_SIZE := Vector2(167.0, 234.0)
const SLOT_LINE := 5.0
const COMMON_SLOT_LEFTS: Array[float] = [81.0, 267.0, 453.0]
const TOP_ROW_Y := 74.0
const DISCARD_LEFT := 1929.0
## The players' row: the first slot's left edge, the distance from one slot to the next, the row's top.
const PLAYER_ROW_LEFT := 81.0
const PLAYER_ROW_PITCH := 231.0
const PLAYER_ROW_Y := 437.0
const PLAYER_SLOTS := 9
## The common zone's box, the free stretch between it and the discard, and the room under the box for its note.
const COMMON_BOX := Rect2(54.0, 43.0, 594.0, 295.0)
const CENTRE_AREA := Rect2(700.0, 60.0, 1180.0, 260.0)
const NOTE_AREA := Rect2(20.0, 342.0, 662.0, 90.0)
## Under the discard: where "Cursed zone" is written in cursed mode.
const CURSED_AREA := Rect2(1862.0, 312.0, 300.0, 70.0)
const CURSED_COLOR := Color(1.0, 0.58, 0.82)
## A card fills this much of the inside of its slot, so a little of the white line shows around it.
const CARD_FILL := 0.96

@onready var art: TextureRect = %Art
@onready var note_label: Label = %Note
## The free stretch of board between the common zone and the discard (the screen's buttons go here).
@onready var centre: VBoxContainer = %Centre

var common_slots: Array[GemMarketCardView] = []
var discard: GemMarketCardView
## "Cursed zone", under the discard (shown only in cursed mode).
var cursed_label: Label
## The deck: shuffles and deals each round, and holds any cards a round leaves over.
var deck: CardDeckView
## One card per player, indexed by seat id (not by where it sits).
var player_cards: Array[GemMarketCardView] = []
## Seat ids, left to right along the players' row.
var _order: Array[int] = []


func _ready() -> void:
	note_label.add_theme_color_override("font_color", Color(1, 0.98, 0.92))
	note_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	note_label.add_theme_constant_override("outline_size", 4)
	for index in COMMON_SLOT_LEFTS.size():
		var view := _new_card()
		view.clicked.connect(func() -> void: common_chosen.emit(index))
		common_slots.append(view)
	discard = _new_card()
	discard.clicked.connect(discard_chosen.emit)
	cursed_label = Label.new()
	cursed_label.name = "CursedLabel"
	cursed_label.text = "Cursed zone"
	cursed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cursed_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cursed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cursed_label.add_theme_color_override("font_color", CURSED_COLOR)
	cursed_label.add_theme_color_override("font_outline_color", Color(0.15, 0, 0.1, 0.8))
	cursed_label.add_theme_constant_override("outline_size", 5)
	cursed_label.visible = false
	add_child(cursed_label)
	deck = CardDeckView.new()
	deck.name = "Deck"
	deck.show_count = true
	deck.card_factory = func() -> PlayingCard:
		var back := GemMarketCardView.new()
		back.show_back()
		return back
	add_child(deck)
	show_backs()
	resized.connect(_layout)
	_layout()


func _new_card() -> GemMarketCardView:
	var view := CardScene.instantiate() as GemMarketCardView
	view.reserve_headroom = false   # exactly the slot's size: it rises over the board when hovered
	add_child(view)
	return view


## One card per player (`count` of them), in seat order until `set_player_order` says otherwise.
func setup_players(count: int) -> void:
	for view in player_cards:
		view.queue_free()
	player_cards.clear()
	_order.clear()
	for seat in mini(count, PLAYER_SLOTS):
		var view := _new_card()
		view.clicked.connect(func() -> void: player_chosen.emit(seat))
		view.show_empty()
		player_cards.append(view)
		_order.append(seat)
	_layout()


## Lays the players' cards out left to right in `order` (seat ids): the order they play, as in the player strip.
func set_player_order(order: Array) -> void:
	var wanted: Array[int] = []
	for entry in order:
		var seat := int(entry)
		if seat >= 0 and seat < player_cards.size() and not wanted.has(seat):
			wanted.append(seat)
	for seat in player_cards.size():
		if not wanted.has(seat):
			wanted.append(seat)
	if wanted == _order:
		return
	_order = wanted
	_layout()


## The seat ids left to right along the players' row.
func player_order() -> Array[int]:
	return _order.duplicate()


# --- What the cards show -------------------------------------------------------------------------

## The common zone and the discard face down (while the round is played).
func show_backs() -> void:
	for view in common_slots:
		view.show_back()
	discard.show_back()
	set_note("")


## The common zone and the discard face up (after the reveal, or for a spectator).
func show_faces(common_cards: Array, discard_card: int) -> void:
	for index in common_slots.size():
		common_slots[index].show_card(int(common_cards[index]))
	discard.show_card(discard_card)


## The common zone and the discard as empty slots (before the deal).
func show_empty() -> void:
	for view in common_slots:
		view.show_empty()
	discard.show_empty()
	set_note("")


## The common zone and the discard can be clicked (or not).
func set_market_clickable(on: bool) -> void:
	for view in common_slots:
		view.set_pickable(on)
	discard.set_pickable(on)


## Exactly the players' cards of the seats in `allowed` can be clicked.
func set_clickable_players(allowed: Array) -> void:
	for seat in player_cards.size():
		player_cards[seat].set_pickable(allowed.has(seat))


## Cursed mode: the discard is the cursed zone (labelled under it).
func set_cursed(on: bool) -> void:
	cursed_label.visible = on


func is_cursed() -> bool:
	return cursed_label.visible


func set_note(text: String) -> void:
	note_label.text = text
	note_label.visible = text != ""


# --- Layout --------------------------------------------------------------------------------------

## Where the board art is drawn, in this control's coordinates: as big as fits, centred.
func board_rect() -> Rect2:
	var fit := minf(size.x / ART_SIZE.x, size.y / ART_SIZE.y)
	var drawn := ART_SIZE * maxf(fit, 0.0)
	return Rect2((size - drawn) / 2.0, drawn)


## How many screen pixels one pixel of the art is.
func art_scale() -> float:
	return board_rect().size.x / ART_SIZE.x


## The distance between two neighbouring players' slots, in screen pixels (the player strip is spaced to match).
func player_pitch() -> float:
	return PLAYER_ROW_PITCH * art_scale()


## The height a card on this board is drawn at.
func card_height() -> float:
	return (SLOT_SIZE.y - SLOT_LINE * 2.0) * CARD_FILL * art_scale()


## A rectangle of the art (in the art's pixels) in this control's coordinates.
func _to_local_rect(art_rect: Rect2) -> Rect2:
	var board := board_rect()
	var factor := art_scale()
	return Rect2(board.position + art_rect.position * factor, art_rect.size * factor)


func _slot_rect(left: float, top: float) -> Rect2:
	return _to_local_rect(Rect2(Vector2(left, top), SLOT_SIZE))


func _place(view: GemMarketCardView, slot: Rect2, height: float) -> void:
	view.set_card_height(height)
	var card_size := PlayingCard.size_for(height)
	view.size = card_size
	view.position = (slot.get_center() - card_size / 2.0).round()


func _layout() -> void:
	if art == null:
		return
	var board := board_rect()
	art.position = board.position
	art.size = board.size
	if board.size.x <= 0.0:
		return
	var height := card_height()
	for index in common_slots.size():
		_place(common_slots[index], _slot_rect(COMMON_SLOT_LEFTS[index], TOP_ROW_Y), height)
	if discard != null:
		_place(discard, _slot_rect(DISCARD_LEFT, TOP_ROW_Y), height)
	for position in _order.size():
		_place(player_cards[_order[position]], _slot_rect(PLAYER_ROW_LEFT + PLAYER_ROW_PITCH * position, PLAYER_ROW_Y), height)
	var centre_rect := _to_local_rect(CENTRE_AREA)
	centre.position = centre_rect.position
	centre.size = centre_rect.size
	deck.set_card_height(height)
	deck.position = (centre_rect.get_center() - deck.card_size() / 2.0).round()
	var note_rect := _to_local_rect(NOTE_AREA)
	note_label.position = note_rect.position
	note_label.size = note_rect.size
	note_label.add_theme_font_size_override("font_size", maxi(11, roundi(26.0 * art_scale())))
	var cursed_rect := _to_local_rect(CURSED_AREA)
	cursed_label.position = cursed_rect.position
	cursed_label.size = cursed_rect.size
	cursed_label.add_theme_font_size_override("font_size", maxi(11, roundi(30.0 * art_scale())))
