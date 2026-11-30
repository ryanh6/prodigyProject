class_name HandView
extends HBoxContainer
## A row of card slots. Builds as many slots as the game's hand size needs, so
## nothing here is hardcoded to "two cards".

signal card_chosen(index: int)

const CARD_SCENE: PackedScene = preload("res://games/card_chess/scenes/card_view.tscn")

var _cards: Array[CardView] = []
var _card_height: float = 170.0


func _ready() -> void:
	setup(CardChessGame.HAND_SIZE)


func setup(slot_count: int) -> void:
	for card in _cards:
		remove_child(card)
		card.queue_free()
	_cards.clear()

	for index in slot_count:
		var card: CardView = CARD_SCENE.instantiate()
		card.set_card_height(_card_height)
		add_child(card)
		card.card_pressed.connect(func(_card_id: StringName) -> void: card_chosen.emit(index))
		_cards.append(card)


## Every card in the hand is `height` tall (and PlayingCard.ASPECT wide).
func set_card_height(height: float) -> void:
	_card_height = height
	for card in _cards:
		card.set_card_height(height)


func card_view(index: int) -> CardView:
	if index < 0 or index >= _cards.size():
		return null
	return _cards[index]


func show_cards(card_ids: Array[StringName], enabled: bool, selected_index: int) -> void:
	# Every slot stays in the layout: a slot with no card (before the draft hands them out) shows an empty slot,
	# so the portrait above sits where it will be once the cards arrive.
	for index in _cards.size():
		var card := _cards[index]
		var has_card := index < card_ids.size()
		card.set_card(card_ids[index] if has_card else &"")
		card.disabled = not (enabled and has_card)
		card.set_selected(has_card and index == selected_index)
