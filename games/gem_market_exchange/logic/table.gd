class_name GemMarketTable
extends RefCounted
## The cards that are not in anyone's hand: the common zone (three cards that set the multiplier for emeralds,
## sapphires and rubies) and the discard (one card that counts for nothing, but a player may still swap with it).
## All face down until the reveal, so a copy of the game that may not see them holds UNKNOWN in every place.

const COMMON_SLOTS: int = 3

var common: Array[int] = []
var discard: int = GemMarketCards.UNKNOWN


func _init() -> void:
	forget()


## A new round's cards.
func deal(common_cards: Array, discarded: int) -> void:
	common.clear()
	for card in common_cards:
		common.append(int(card))
	discard = discarded


## Puts `card` into a common slot (a player swapped theirs in).
func put(slot: int, card: int) -> void:
	common[slot] = card


## Puts `card` on the discard (a player swapped theirs in).
func put_discard(card: int) -> void:
	discard = card


## How many cards of this kind are in the common zone.
func count_of(kind: String) -> int:
	return GemMarketCards.count_in_common(kind, common)


## A copy that may not see these cards forgets them.
func forget() -> void:
	common.clear()
	for slot in COMMON_SLOTS:
		common.append(GemMarketCards.UNKNOWN)
	discard = GemMarketCards.UNKNOWN


func to_dict() -> Dictionary:
	return {"common": common.duplicate(), "discard": discard}


static func from_dict(data: Dictionary) -> GemMarketTable:
	var table := GemMarketTable.new()
	table.deal(data["common"], int(data["discard"]))
	return table
