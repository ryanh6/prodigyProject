class_name CardLibrary
extends RefCounted
## Every card in the game. Order here is the order they appear in the draft.

const CARD_PATHS: Array[String] = [
	"res://games/card_chess/data/cards/rook.tres",
	"res://games/card_chess/data/cards/bishop.tres",
	"res://games/card_chess/data/cards/knight.tres",
	"res://games/card_chess/data/cards/attacker.tres",
	"res://games/card_chess/data/cards/jumper.tres",
]

static var _cards: Dictionary = {}
static var _order: Array[StringName] = []


static func _ensure_loaded() -> void:
	if not _cards.is_empty():
		return
	for path in CARD_PATHS:
		var card := load(path) as CardData
		if card != null:
			_cards[card.id] = card
			_order.append(card.id)


static func get_card(card_id: StringName) -> CardData:
	_ensure_loaded()
	return _cards.get(card_id)


static func has_card(card_id: StringName) -> bool:
	_ensure_loaded()
	return _cards.has(card_id)


static func all_ids() -> Array[StringName]:
	_ensure_loaded()
	return _order
