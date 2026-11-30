class_name MiddleRaceRacer
extends RefCounted
## One racer's state and hand operations. Match rules decide when they apply.
## card_count remains in snapshots for compatibility with earlier versions.

const Roles = preload("res://games/middle_race/logic/roles.gd")

var role: int = -1
var avatar: int = 0
var position: int = 0
var cards: Array[int] = []
var card_count: int = 0
var forward_used: int = 0
## Copy only: the role whose ability they are using until their cards are next reset (-1: none).
var copied: int = -1



## The role whose ability this racer can use: their own, or for Copy the one they copied.
func effective_role() -> int:
	return copied if role == Roles.COPY else role


## Gives the standard hand. Callers decide what a reset means for the match (see
## MiddleRaceGame._reset_hand); this only deals the cards.
func refill_hand() -> void:
	cards.assign([0, 1, 2, 3, 4] if effective_role() == Roles.JUMP else [1, 2, 3, 4])
	card_count = cards.size()
	forward_used = 0


## Spends a card. Returns true when the hand has run low enough that it must now be reset
## (nothing left, or two left for Jump); the match does the reset.
func spend_card(card: int, ability_enabled: bool) -> bool:
	assert(cards.has(card), "Only an available card may be spent.")
	cards.erase(card)
	card_count = cards.size()
	var refill_threshold := 2 if effective_role() == Roles.JUMP and ability_enabled else 0
	return card_count <= refill_threshold


## Hands may hold the same number twice (Offer), so commands are built from these.
func unique_cards() -> Array[int]:
	var result: Array[int] = []
	for card in cards:
		if not result.has(card):
			result.append(card)
	return result


## Offer: the card leaves this hand ...
func give_card(card: int) -> void:
	assert(cards.has(card), "Only a card in hand can be given.")
	cards.erase(card)
	card_count = cards.size()


## ... and joins another. Hands stay sorted, and a hand can grow past four cards.
func receive_card(card: int) -> void:
	cards.append(card)
	cards.sort()
	card_count = cards.size()


func keep_card(card: int) -> void:
	assert(cards.has(card), "Delete must retain a card from the inspected hand.")
	cards.assign([card])
	card_count = 1


func card_directions(ability_enabled: bool) -> Array[int]:
	# Reset never plays cards backward: its ability only triggers when another racer moves it back.
	if ability_enabled and effective_role() == Roles.QUICK:
		return [1, -1]
	return [1]


func can_play_forward(ability_enabled: bool) -> bool:
	return not (effective_role() == Roles.QUICK and ability_enabled and forward_used >= 2)


func snapshot(show_cards: bool) -> Dictionary:
	return {
		"role": role, "avatar": avatar, "position": position,
		"cards": cards.duplicate() if show_cards else [],
		"card_count": card_count, "forward_used": forward_used, "copied": copied,
	}


func restore(data: Dictionary) -> void:
	role = data["role"]
	avatar = data["avatar"]
	position = data["position"]
	cards.assign(data["cards"])
	card_count = data["card_count"]
	forward_used = data["forward_used"]
	copied = data.get("copied", -1)
