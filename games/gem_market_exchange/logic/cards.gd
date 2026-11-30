class_name GemMarketCards
extends RefCounted
## The deck of Gem Market Exchange and what a card is worth. All static: there is nothing to instantiate.
##
##     2 amethysts  -4 and -6           2 emeralds   5 and 4
##     2 diamonds    5 and 6           3 sapphires  3, 3 and 2
##                                     4 rubies     2, 2, 1 and 1
##
## A card is its index in CARDS (0..12). An amethyst or diamond scores what is printed on it; an emerald,
## sapphire or ruby card scores its number times the cards of the same gem in the common zone.
## (The amethysts are the "bombs" of the original rules: the code still calls their penalty and the +3 for
## taking one `bomb_takes` / BOMB_BONUS, because those names are stored in saved matches and sent online.)

const AMETHYST := "amethyst"
const DIAMOND := "diamond"
const EMERALD := "emerald"
const SAPPHIRE := "sapphire"
const RUBY := "ruby"
const KINDS: Array[String] = [AMETHYST, DIAMOND, EMERALD, SAPPHIRE, RUBY]

## The cards. A card is its index in this list. To add cards to the game, add entries AT THE END (a card's index
## is stored in saved matches and replays, so never reorder or remove one) and a picture `<kind>_<number>.png` in
## assets/cards/ (GemMarketArt; without one the card is drawn as a plain labelled card). The deck is every card in
## this list: a round deals one card per player, three to the common zone and one to the discard, and any cards
## left over stay in the deck, out of play, until the next shuffle.
const CARDS: Array[Dictionary] = [
	{"kind": AMETHYST, "value": -4}, {"kind": AMETHYST, "value": -6},
	{"kind": DIAMOND, "value": 5}, {"kind": DIAMOND, "value": 6},
	{"kind": EMERALD, "value": 5}, {"kind": EMERALD, "value": 4},
	{"kind": SAPPHIRE, "value": 3}, {"kind": SAPPHIRE, "value": 3}, {"kind": SAPPHIRE, "value": 2},
	{"kind": RUBY, "value": 2}, {"kind": RUBY, "value": 2}, {"kind": RUBY, "value": 1}, {"kind": RUBY, "value": 1},
]
## A card nobody knows (what a copy holds for a card its player may not see).
const UNKNOWN: int = -1
## The -6 amethyst: whoever holds it when a round ends starts the next round.
const BOMB_MINUS_6: int = 1
## Worth of taking an amethyst from a player on your own turn.
const BOMB_BONUS: int = 3


static func is_bomb(card: int) -> bool:
	return card >= 0 and card < card_count() and kind_of(card) == AMETHYST


## How many cards are in the deck (every card in CARDS).
static func card_count() -> int:
	return CARDS.size()


## How many cards one round puts on the table for `player_count` players: one each, the common zone, the discard.
static func cards_dealt(player_count: int) -> int:
	return player_count + GemMarketTable.COMMON_SLOTS + 1


## How many cards stay in the deck after a round's deal (none with the original 13 cards and 9 players).
static func cards_left_over(player_count: int) -> int:
	return maxi(card_count() - cards_dealt(player_count), 0)


static func kind_of(card: int) -> String:
	return String(CARDS[card]["kind"])


static func value_of(card: int) -> int:
	return int(CARDS[card]["value"])


## Emerald, sapphire and ruby are worth their number times the cards of that gem in the common zone.
static func is_multiplied(kind: String) -> bool:
	return kind == EMERALD or kind == SAPPHIRE or kind == RUBY


## How many cards of `kind` are in `common_cards` (UNKNOWN cards count for nothing).
static func count_in_common(kind: String, common_cards: Array) -> int:
	var count := 0
	for card in common_cards:
		if int(card) != UNKNOWN and kind_of(int(card)) == kind:
			count += 1
	return count


## True when `card` is cursed by `cursed_card` (the card in the cursed zone, in cursed mode): the same gem.
## UNKNOWN (or no cursed zone) curses nothing.
static func is_cursed(card: int, cursed_card: int) -> bool:
	return card != UNKNOWN and cursed_card != UNKNOWN and kind_of(card) == kind_of(cursed_card)


## What a card is worth at the reveal, given the cards in the common zone and, in cursed mode, the card in the
## cursed zone (the discard). A card of the cursed zone's gem scores minus its printed number instead (no
## multiplier), so a cursed amethyst's negative number turns positive: -6 scores +6.
static func card_points(card: int, common_cards: Array, cursed_card: int = UNKNOWN) -> int:
	var kind := kind_of(card)
	if is_cursed(card, cursed_card):
		return -value_of(card)
	if is_multiplied(kind):
		return value_of(card) * count_in_common(kind, common_cards)
	return value_of(card)


## A shuffled deck (CardDeck) from `deal_seed`: the top `player_count` cards go to the players, then the common
## zone, then the discard; the rest stay in the deck. Returns {"holdings": [...], "common": [...], "discard": card,
## "left_over": [...]}. (CardDeck shuffles exactly as this game always has, so old replays deal the same cards.)
static func deal_from_seed(deal_seed: int, player_count: int) -> Dictionary:
	var deck := CardDeck.numbered(card_count()).shuffle_with_seed(deal_seed)
	var dealt_holdings := deck.draw(player_count)
	var dealt_common := deck.draw(GemMarketTable.COMMON_SLOTS)
	var dealt_discard := deck.draw_one(UNKNOWN)
	return {"holdings": dealt_holdings, "common": dealt_common, "discard": dealt_discard, "left_over": deck.cards}
