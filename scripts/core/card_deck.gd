class_name CardDeck
extends RefCounted
## A deck of cards, for any game's rules: an ordered pile of card ids (ints: whatever a game's cards are, usually
## an index into its own card list). Index 0 is the TOP of the deck: `draw` takes from there.
##
##     var deck := CardDeck.numbered(13).shuffle_with_seed(deal_seed)
##     var hands := deck.deal_hands(4, 5)       # four hands of five, one card at a time round the table
##     var common := deck.draw(3)
##     var leftover := deck.size()              # what is still in the deck
##
## It is plain data (no nodes), so it belongs in a game's logic and its snapshots (`to_dict` / `from_dict`).
## What a deck LOOKS like, shuffling and dealing on screen, is CardDeckView.
##
## The shuffle is a Fisher-Yates from the back of the pile with `randi() % (position + 1)`. Keep it that way: a
## game that deals from a recorded seed (Gem Market Exchange) needs the same seed to deal the same cards forever,
## or its saved replays would change.

## The cards, top first.
var cards: Array[int] = []


## A deck of exactly these cards, the first one on top.
static func of(ids: Array) -> CardDeck:
	var deck := CardDeck.new()
	for id in ids:
		deck.cards.append(int(id))
	return deck


## A deck of the cards 0 .. count - 1, in order (0 on top).
static func numbered(count: int) -> CardDeck:
	var deck := CardDeck.new()
	for id in maxi(count, 0):
		deck.cards.append(id)
	return deck


func size() -> int:
	return cards.size()


func is_empty() -> bool:
	return cards.is_empty()


func has(id: int) -> bool:
	return cards.has(id)


## Shuffles in place with `rng` (so a game can shuffle from its own seeded generator). Returns the deck.
func shuffle(rng: RandomNumberGenerator) -> CardDeck:
	for position in range(cards.size() - 1, 0, -1):
		var other := rng.randi() % (position + 1)
		var kept := cards[position]
		cards[position] = cards[other]
		cards[other] = kept
	return self


## Shuffles in place from `deal_seed`: the same seed always gives the same order. Returns the deck.
func shuffle_with_seed(deal_seed: int) -> CardDeck:
	var rng := RandomNumberGenerator.new()
	rng.seed = deal_seed
	return shuffle(rng)


## Takes up to `count` cards off the top (fewer if the deck runs out), the top card first.
func draw(count: int = 1) -> Array[int]:
	var taken: Array[int] = cards.slice(0, clampi(count, 0, cards.size()))
	cards = cards.slice(taken.size())
	return taken


## The top card, taken off the deck, or `empty_value` when the deck is empty.
func draw_one(empty_value: int = -1) -> int:
	return cards.pop_front() if not cards.is_empty() else empty_value


## The top `count` cards without taking them.
func peek(count: int = 1) -> Array[int]:
	return cards.slice(0, clampi(count, 0, cards.size()))


## Puts cards on top: the first of `ids` ends up on top.
func put_on_top(ids: Array) -> void:
	var added: Array[int] = []
	for id in ids:
		added.append(int(id))
	added.append_array(cards)
	cards = added


## Puts cards at the bottom, in order.
func put_on_bottom(ids: Array) -> void:
	for id in ids:
		cards.append(int(id))


## Deals `hand_count` hands of `per_hand` cards. `round_robin` (the default, as at a real table) deals one card to
## each hand in turn; otherwise each hand takes its cards in one go. Stops early if the deck runs out (the last
## hands are then short). Returns one Array[int] per hand.
func deal_hands(hand_count: int, per_hand: int, round_robin: bool = true) -> Array:
	var hands: Array = []
	for hand in maxi(hand_count, 0):
		var empty_hand: Array[int] = []
		hands.append(empty_hand)
	if round_robin:
		for lap in maxi(per_hand, 0):
			for hand in hands.size():
				if cards.is_empty():
					return hands
				(hands[hand] as Array[int]).append(cards.pop_front())
	else:
		for hand in hands.size():
			(hands[hand] as Array[int]).append_array(draw(per_hand))
	return hands


## The order a round-robin deal hands cards out, as hand indices: `deal_order(3, 2)` is [0, 1, 2, 0, 1, 2]. A screen
## animating a deal uses it to send each card to the right place in the right order.
static func deal_order(hand_count: int, per_hand: int) -> Array[int]:
	var order: Array[int] = []
	for lap in maxi(per_hand, 0):
		for hand in maxi(hand_count, 0):
			order.append(hand)
	return order


func copy() -> CardDeck:
	return CardDeck.of(cards)


func to_dict() -> Dictionary:
	return {"cards": cards.duplicate()}


static func from_dict(data: Dictionary) -> CardDeck:
	return CardDeck.of(data.get("cards", []))
