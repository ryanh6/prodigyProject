class_name GemMarketPlayer
extends RefCounted
## One player of Gem Market Exchange: the card they hold, the amethysts they took from players this round
## (each is worth a bonus), their total score and what the last round gave them. A copy of the game that
## may not know this player's card holds UNKNOWN in `card`; the model neither knows nor cares.

var card: int = GemMarketCards.UNKNOWN
## Amethysts this player took from another player, on their own turn, this round.
var bomb_takes: int = 0
var score: int = 0
## What the card alone was worth in the round that just ended, and what the player earned in total
## (card plus amethyst bonuses). Zero before the first reveal.
var round_card_points: int = 0
var round_gain: int = 0


## A new round: this card, nothing taken, nothing earned yet. The score carries over.
func start_round(dealt_card: int) -> void:
	card = dealt_card
	bomb_takes = 0
	round_card_points = 0
	round_gain = 0


## The player now holds `new_card`. `took_bomb` is true when they took an amethyst from a player on their own turn.
func take(new_card: int, took_bomb: bool) -> void:
	card = new_card
	if took_bomb:
		bomb_takes += 1


## The bonus earned this round for amethysts taken.
func bomb_bonus() -> int:
	return GemMarketCards.BOMB_BONUS * bomb_takes


## What this player would earn if the round ended now with `common_cards` in the common zone (and, in cursed
## mode, `cursed_card` in the cursed zone).
func gain_with(common_cards: Array, cursed_card: int = GemMarketCards.UNKNOWN) -> int:
	return GemMarketCards.card_points(card, common_cards, cursed_card) + bomb_bonus()


## The reveal: what the card was worth, what the round gave, and the new total.
func settle(card_points: int, gain: int, new_score: int) -> void:
	round_card_points = card_points
	round_gain = gain
	score = new_score


## A copy that may not see this player's card forgets it (and the bonus, which would give it away).
func forget() -> void:
	card = GemMarketCards.UNKNOWN
	bomb_takes = 0


func to_dict() -> Dictionary:
	return {"card": card, "bomb_takes": bomb_takes, "score": score, "round_card_points": round_card_points, "round_gain": round_gain}


static func from_dict(data: Dictionary) -> GemMarketPlayer:
	var player := GemMarketPlayer.new()
	player.card = int(data["card"])
	player.bomb_takes = int(data["bomb_takes"])
	player.score = int(data["score"])
	player.round_card_points = int(data["round_card_points"])
	player.round_gain = int(data["round_gain"])
	return player
