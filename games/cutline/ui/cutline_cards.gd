class_name CutlineCards
extends RefCounted
## The card artwork: one colour per seat, a face for each number 1-6 and one plain back. Seat colours follow
## PlayerInfo.COLORS (red, blue, green, yellow, purple, turquoise, orange, pink), so a card's art matches
## the player's colour everywhere else on screen. Textures are loaded on first use and kept.

const COLOUR_NAMES: Array[String] = ["red", "blue", "green", "yellow", "purple", "turquoise", "orange", "pink"]
const FOLDER := "res://games/cutline/assets/cards/"
## Width / height of the artwork (the cards are shown at this shape).
const ASPECT := 0.705

static var _cache: Dictionary = {}


static func colour_name(seat: int) -> String:
	return COLOUR_NAMES[posmod(seat, COLOUR_NAMES.size())]


## The face of `value` (1-6) in `seat`'s colour, or null for a value that has no card.
static func face(seat: int, value: int) -> Texture2D:
	if value < 1 or value > 6:
		return null
	return _load("%sfaces/%s%d.png" % [FOLDER, colour_name(seat), value])


## The back of `seat`'s cards.
static func back(seat: int) -> Texture2D:
	return _load("%sbacks/%s.png" % [FOLDER, colour_name(seat)])


static func _load(path: String) -> Texture2D:
	if not _cache.has(path):
		_cache[path] = load(path) as Texture2D
	return _cache[path]
