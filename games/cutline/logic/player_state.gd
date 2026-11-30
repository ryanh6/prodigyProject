class_name CutlinePlayer
extends RefCounted
## One player's cards, coins and score. Every player starts with two sets of 1-6 (twelve cards) and 20 coins.
## A card that has been placed is gone for the rest of the match.
##
## Placed cards are face down until the round is counted. So three things are tracked apart:
##   hand    the cards still held (a copy that may not see this player forgets it: see forget_secrets)
##   placed  this round's cards in the order they were placed; a value is UNKNOWN (0) where this copy
##           of the game may not see it. The number of placed cards is always public.
##   played  the cards of every finished round, in order. Public: they were turned over when counted.
## Anything that wants to reason about another player's cards (a bot) must work it out from `played`
## (their hand when the round began) and `placed.size()` (how many of those are already on the table), never
## from `hand` or from the values in `placed`.

const VALUES: Array[int] = [1, 2, 3, 4, 5, 6]
const SETS: int = 2
const STARTING_COINS: int = 20
## A card value nobody here may see (real values are 1 to 6).
const UNKNOWN: int = 0
## `bid` before this player has bid, and while they have bid but this copy may not see how much.
const NO_BID: int = -1
const BID_HIDDEN: int = -2

## Card values still held, sorted ascending (duplicates are interchangeable).
var hand: Array[int] = []
## Cards of finished rounds, in the order they were placed. Public.
var played: Array[int] = []
## This round's cards in the order they were placed (UNKNOWN where this copy can't see the value).
var placed: Array[int] = []
var score: int = 0
## Coins left to bid with (public).
var coins: int = STARTING_COINS
## This round's bid: NO_BID until they have bid, BID_HIDDEN where this copy may not see the amount.
var bid: int = NO_BID


## The twelve cards every player starts with, sorted.
static func full_set() -> Array[int]:
	var cards: Array[int] = []
	for copy in SETS:
		for value in VALUES:
			cards.append(value)
	cards.sort()
	return cards


## What a player held when the round began, worked out only from the cards of finished rounds (public).
static func unplayed(played_cards: Array) -> Array[int]:
	var cards := full_set()
	for value in played_cards:
		cards.erase(int(value))
	return cards


func deal() -> void:
	played.clear()
	placed.clear()
	hand = full_set()
	score = 0
	coins = STARTING_COINS
	bid = NO_BID


## A new round: nothing placed, no bid. Cards and coins carry over.
func start_round() -> void:
	placed.clear()
	bid = NO_BID


func has_card(value: int) -> bool:
	return hand.has(value)


func has_bid() -> bool:
	return bid != NO_BID


## Places one card of this value: it leaves the hand and goes on this round's table. A value of UNKNOWN
## (a copy of the game that may not see it) only records that a card was placed. False if the card isn't held.
func take_card(value: int) -> bool:
	if value != UNKNOWN:
		var position := hand.find(value)
		if position < 0:
			return false
		hand.remove_at(position)
	placed.append(value)
	return true


## The round was counted and everything turned over: `values` are this round's cards in placement order.
func reveal_round(values: Array) -> void:
	for value in values:
		played.append(int(value))
	placed.clear()
	hand = unplayed(played)


func count_of(value: int) -> int:
	return hand.count(value)


## A copy that may not see this player's cards forgets them. `bids_too` also forgets the amount of a bid.
func forget_secrets(bids_too: bool) -> void:
	for position in placed.size():
		placed[position] = UNKNOWN
	hand = unplayed(played)
	if bids_too and bid != NO_BID:
		bid = BID_HIDDEN


func to_dict() -> Dictionary:
	return {"hand": hand.duplicate(), "played": played.duplicate(), "placed": placed.duplicate(),
			"score": score, "coins": coins, "bid": bid}


func from_dict(data: Dictionary) -> void:
	hand.clear()
	for value in data["hand"]:
		hand.append(int(value))
	played.clear()
	for value in data["played"]:
		played.append(int(value))
	placed.clear()
	for value in data["placed"]:
		placed.append(int(value))
	score = int(data["score"])
	coins = int(data["coins"])
	bid = int(data["bid"])
