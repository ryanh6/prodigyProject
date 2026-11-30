class_name HeavyLoadPlayer
extends RefCounted
## Owns one player's cards, coins, score and this round's pick. No scene-tree dependency.
##
## Cards and coins left are public. `pick` is the secret: it is {} until the player locks in,
## and stays {} on every copy that may not know it (see HeavyLoad13Game.events_for_player).

const NO_CARD: int = -1

var hand: Array = []
## coin kind -> how many are left.
var coins: Dictionary = {}
var score: int = 0
## Public: has this player locked in a pick this round?
var locked: bool = false
## {"card", "coin"}, or {} when this copy may not know it (or nothing is chosen yet).
var pick: Dictionary = {}


## A fresh set: cards 0..card_count-1 and a copy of `purse`.
func deal(card_count: int, purse: Dictionary) -> void:
	hand = range(card_count)
	coins = purse.duplicate()


func start_round() -> void:
	locked = false
	pick = {}


func has_card(card: int) -> bool:
	return hand.has(card)


func coin_count(kind: String) -> int:
	return int(coins.get(kind, 0))


func has_coin(kind: String) -> bool:
	return coin_count(kind) > 0


## The card picked this round, or NO_CARD when unknown.
func card() -> int:
	return int(pick.get("card", NO_CARD))


## The coin picked this round, or "" when unknown.
func coin() -> String:
	return String(pick.get("coin", ""))


## Locks in. A copy that may not know the pick gets NO_CARD and keeps `pick` empty.
func lock(card_choice: int, coin_choice: String) -> void:
	locked = true
	if card_choice != NO_CARD:
		pick = {"card": card_choice, "coin": coin_choice}


## The reveal: everyone's pick becomes public and is spent from the hand and purse.
func reveal(revealed: Dictionary) -> void:
	pick = {"card": int(revealed["card"]), "coin": String(revealed["coin"])}
	hand.erase(card())
	coins[coin()] = coin_count(coin()) - 1


func penalize(count: int) -> void:
	score -= count


func to_dict() -> Dictionary:
	return {
		"hand": hand.duplicate(),
		"coins": coins.duplicate(),
		"score": score,
		"locked": locked,
		"pick": pick.duplicate(),
	}


static func from_dict(data: Dictionary) -> HeavyLoadPlayer:
	var player := HeavyLoadPlayer.new()
	player.hand = Array(data["hand"]).map(func(card): return int(card))
	for kind in data["coins"]:
		player.coins[String(kind)] = int(data["coins"][kind])
	player.score = int(data["score"])
	player.locked = bool(data["locked"])
	var pick: Dictionary = data["pick"]
	player.pick = {} if pick.is_empty() else {"card": int(pick["card"]), "coin": String(pick["coin"])}
	return player
