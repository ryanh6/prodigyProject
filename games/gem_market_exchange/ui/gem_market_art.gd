class_name GemMarketArt
extends RefCounted
## The card artwork of Gem Market Exchange: one picture per card face (the gem and the signed number are
## part of the picture), named `<kind>_<number>.png` in assets/cards/ (amethyst_4, ruby_1, ...). Cards of the
## same kind and number share a picture, so the three cards worth 3, 3 and 2 of sapphire use two files.
## Every card's back is the same blank gold-edged card, `back.png`. Textures are loaded on first use and kept.

const FOLDER := "res://games/gem_market_exchange/assets/cards/"
## Width / height of the artwork (the cards are shown at this shape).
const ASPECT := 0.705
const BACK := "res://games/gem_market_exchange/assets/cards/back.png"

static var _cache: Dictionary = {}


## The face of `card` (an index into GemMarketCards.CARDS), or null for a card nobody knows, or for a card that
## has no picture yet (a newly added card: it is then drawn as a plain card with `caption`).
static func face(card: int) -> Texture2D:
	if card < 0 or card >= GemMarketCards.card_count():
		return null
	var path := "%s%s_%d.png" % [FOLDER, GemMarketCards.kind_of(card), absi(GemMarketCards.value_of(card))]
	if not _cache.has(path):
		_cache[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[path]


## What a card with no picture says on its plain face: its gem and signed number ("Ruby +3").
static func caption(card: int) -> String:
	if card < 0 or card >= GemMarketCards.card_count():
		return ""
	return "%s %+d" % [GemMarketCards.kind_of(card).capitalize(), GemMarketCards.value_of(card)]


## The back every card shows while it is face down.
static func back() -> Texture2D:
	if not _cache.has(BACK):
		_cache[BACK] = load(BACK) as Texture2D
	return _cache[BACK]
