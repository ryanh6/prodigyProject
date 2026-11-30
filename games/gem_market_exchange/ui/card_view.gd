class_name GemMarketCardView
extends PlayingCard
## One gem card: a PlayingCard (so it looks, pops, flips and travels like every card in the project). Face down
## it shows the blank gold-edged back (`GemMarketArt.back()`), face up the card's artwork (which carries the gem
## and its signed number), or an empty slot. It only shows what it is told; the screen decides what a player may
## see. A card the player may swap with is pickable (`set_pickable`): it pulses and emits `clicked`.

signal clicked

## The height a card starts at (the board sizes its cards to its slots).
const DEFAULT_HEIGHT := 88.0

## The card shown (an index into GemMarketCards.CARDS), or -1 when face down or empty.
var card: int = -1
var face_up: bool:
	get:
		return is_face_up()


func _init() -> void:
	super._init()
	back_colour = GemMarketStyle.BACK_FILL
	# Its slots sit on the green felt, where the parchment fill of an empty slot would stand out: a faint shade.
	empty_fill = Color(0, 0, 0, 0.1)
	disabled = true
	set_card_height(DEFAULT_HEIGHT)


func _ready() -> void:
	super._ready()
	pressed.connect(clicked.emit)
	if side == CardSide.EMPTY:
		show_empty()


func show_empty() -> void:
	card = -1
	super.show_empty()


## Face down: the blank back (any other `texture` replaces it).
func show_back(texture: Texture2D = null) -> void:
	card = -1
	super.show_back(texture if texture != null else GemMarketArt.back())


## Face up, showing `new_card`.
func show_card(new_card: int) -> void:
	card = new_card
	show_face(GemMarketArt.face(new_card), GemMarketArt.caption(new_card))   # the caption shows only without a picture


## Flying copies are gem cards too, so a back in flight is the same blank back.
func _new_ghost() -> PlayingCard:
	return GemMarketCardView.new()


## Turns the card over to `new_card` (the shared PlayingCard flip).
func flip_to(new_card: int) -> void:
	await flip(show_card.bind(new_card))
