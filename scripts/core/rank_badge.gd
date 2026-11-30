class_name RankBadge
extends RefCounted
## The rank emblems: a faint gold, silver or bronze laurel wreath over the portraits of the players in the top
## three places, and a skull over the player(s) in last place. Art lives in assets/shared/ranks/. This is the
## rule (who gets what, `kinds_for`) and the art; RankEmblem is the node that shows one on a portrait, and
## PlayerPanel.set_rank_badge / RoundSummarySeat.set_badge use it, so an emblem looks the same everywhere.
##
## Ties are real ties: everybody tied for first gets gold, everybody tied for last gets the skull, and the places
## after a tie are skipped (two golds, then bronze: "1st, 1st, 3rd"). A game can also hand out emblems itself
## (a skull for every eliminated player, say) by calling set_rank_badge on the panels it wants.

enum Kind { NONE, GOLD, SILVER, BRONZE, SKULL }

const DIR := "res://assets/shared/ranks/"
## Fewer players than this and nobody is ranked, so nobody gets an emblem.
const MIN_PLAYERS := 3

## How see-through they are (1.0 would hide the portrait) and how big they are, as a share of the portrait.
const WREATH_ALPHA := 0.5
const SKULL_ALPHA := 0.3
const WREATH_SIZE := 1.28
const SKULL_SIZE := 1.2
## Portraits are bottom-aligned in their square, so their visual middle sits a little below the square's
## centre: this nudges the wreath up (negative = down) so the portrait looks centred in it (portrait shares).
const WREATH_LIFT := -0.05
## The skull sits lower than the portrait's centre (a share of the portrait's height).
const SKULL_DROP := 0.1
## A new emblem fades in over this long (seconds), then stays still.
const FADE_IN_TIME := 0.6

const _ART := {Kind.GOLD: "wreath_gold", Kind.SILVER: "wreath_silver", Kind.BRONZE: "wreath_bronze", Kind.SKULL: "skull"}

static var _textures: Dictionary = {}


## The emblem every player gets (a Kind each, in seat order) for these `scores` (higher is better). `recency`
## (optional, per seat, -1 = never) breaks ties the way RoundSummaryScreen.ranks_for does: the player who took
## points most recently ranks lower. Players with the same score and recency are tied. Nobody gets anything with
## fewer than MIN_PLAYERS players or when everybody is level.
static func kinds_for(scores: Array, recency: Array = []) -> Array[int]:
	var count := scores.size()
	var kinds: Array[int] = []
	kinds.resize(count)
	kinds.fill(Kind.NONE)
	if count < MIN_PLAYERS:
		return kinds
	var places: Array[int] = []   # 0 = first; tied players share a place, and the places after them are skipped
	for seat in count:
		var ahead := 0
		for other in count:
			if _ranks_above(other, seat, scores, recency):
				ahead += 1
		places.append(ahead)
	var last: int = places.max()
	if last == 0:
		return kinds   # everybody level
	for seat in count:
		if places[seat] == last:
			kinds[seat] = Kind.SKULL
		elif places[seat] < 3:
			kinds[seat] = [Kind.GOLD, Kind.SILVER, Kind.BRONZE][places[seat]]
	return kinds


static func _ranks_above(a: int, b: int, scores: Array, recency: Array) -> bool:
	if int(scores[a]) != int(scores[b]):
		return int(scores[a]) > int(scores[b])
	var recent_a := int(recency[a]) if a < recency.size() else -1
	var recent_b := int(recency[b]) if b < recency.size() else -1
	return recent_a < recent_b


## The art for `kind` (null for NONE).
static func texture(kind: int) -> Texture2D:
	if not _ART.has(kind):
		return null
	var name: String = _ART[kind]
	if not _textures.has(name):
		var path := "%s%s.png" % [DIR, name]
		_textures[name] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _textures[name]


## True for a laurel wreath, false for the skull and for none.
static func is_wreath(kind: int) -> bool:
	return kind == Kind.GOLD or kind == Kind.SILVER or kind == Kind.BRONZE
