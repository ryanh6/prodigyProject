class_name MiddleRaceHandView
extends HBoxContainer
## Public move-card hand. Emits intent; never changes game state.
signal card_chosen(number: int)
const MoveCard = preload("res://games/middle_race/scenes/move_card.tscn")
## The first card drawn for each number. A hand can hold the same number twice (Offer hands a
## card to someone who already has it): both are drawn, but this is how a card is looked up by
## its number, and clicking either one chooses that number.
var cards: Dictionary[int, PlayingCard] = {}
## Every card drawn, in hand order (parallel to _numbers).
var all_cards: Array[PlayingCard] = []
var _numbers: Array[int] = []
var _card_height: float = ROSTER_HEIGHT


func show_cards(numbers: Array[int], faces: Dictionary[int, Texture2D], enabled: bool, selected: int) -> void:
	if _numbers != numbers:
		for child in get_children():
			remove_child(child)
			child.queue_free()
		cards.clear()
		all_cards.clear()
		for number in numbers:
			var card := MoveCard.instantiate() as PlayingCard
			card.show_face(faces[number], str(number))
			card.set_card_height(_card_height)
			card.pressed.connect(func() -> void: card_chosen.emit(number))
			add_child(card)
			all_cards.append(card)
			if not cards.has(number):
				cards[number] = card
		_numbers = numbers.duplicate()
	for card in all_cards:
		card.disabled = not enabled
	set_selected_number(selected)


## Raises every card showing `number` (-1: none).
func set_selected_number(number: int) -> void:
	for index in all_cards.size():
		all_cards[index].set_selected(_numbers[index] == number)


## Card heights: in the roster, on stage, and in a compact (chosen-target) hand, which is a stage hand scaled
## by COMPACT_SCALE. The width (and how far a card pops up) follows the height (PlayingCard).
const ROSTER_HEIGHT := 27.0
const STAGE_HEIGHT := 52.0
const COMPACT_SCALE := 0.7


## The card height for a hand shown `large` (on stage) and `small` (a compact copy on stage).
static func card_height_for(large: bool, small: bool = false) -> float:
	if not large:
		return ROSTER_HEIGHT
	return roundf(STAGE_HEIGHT * COMPACT_SCALE) if small else STAGE_HEIGHT


func set_large(large: bool, small: bool = false) -> void:
	_card_height = card_height_for(large, small)
	add_theme_constant_override("separation", 3 if (large and small) else (4 if large else 2))
	for card in all_cards:
		card.set_card_height(_card_height)
