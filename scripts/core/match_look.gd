class_name MatchLook
extends RefCounted
## The look of one match: which background it is played on and which animal
## icon each player gets. Both are rolled from the match seed, so every peer
## of an online match sees the same thing, and no two players share an icon.
## Players beyond the number of icons get a coloured disc (see PlayerInfo).

const BACKGROUND_DIR := "res://assets/shared/backgrounds/"
const BACKGROUNDS: Array[String] = [
	"newBackground", "lighthouse_coast", "suspension_bridge", "venice", "clockwork_station", "nebula",
]

## Index into BACKGROUNDS.
var background_index: int = 0
## player id -> index into PlayerInfo.ICON_PATHS (a shuffle of all of them, with the players' own picks applied).
var icon_order: Array[int] = []
## The shuffle as rolled from the seed, before anyone's pick (apply_choices starts from it every time).
var _rolled: Array[int] = []


func _init(match_seed: int = 0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([match_seed, "match_look"])
	background_index = rng.randi_range(0, BACKGROUNDS.size() - 1)
	icon_order.clear()
	for index in PlayerInfo.ICON_PATHS.size():
		icon_order.append(index)
	for i in range(icon_order.size() - 1, 0, -1):   # Fisher-Yates, from our own rng
		var j := rng.randi_range(0, i)
		var swap := icon_order[i]
		icon_order[i] = icon_order[j]
		icon_order[j] = swap
	_rolled = icon_order.duplicate()


## The animals players picked in the lobby: seat -> index into PlayerInfo.ICON_PATHS. A seat with a pick gets it;
## every other seat keeps its rolled animal unless someone picked that one, and then takes a spare animal nobody
## has (from the end of the shuffle). So nobody shares an animal, and a pick only moves the seats it has to.
## Every peer applies the same picks to the same seed, so they all agree. An empty dictionary undoes the picks.
func apply_choices(choices: Dictionary) -> void:
	icon_order = _rolled.duplicate()
	var claimed := {}   # icon index -> true
	for seat in choices:
		var pick := int(choices[seat])
		var at := int(seat)
		if at < 0 or at >= icon_order.size() or pick < 0 or pick >= icon_order.size() or claimed.has(pick):
			continue
		icon_order[at] = pick
		claimed[pick] = at
	var kept := {}
	var displaced: Array[int] = []
	for seat in icon_order.size():
		if claimed.has(icon_order[seat]) and int(claimed[icon_order[seat]]) == seat:
			continue   # this seat's own pick
		if claimed.has(_rolled[seat]):
			displaced.append(seat)
		else:
			icon_order[seat] = _rolled[seat]
			kept[_rolled[seat]] = true
	var spares: Array[int] = []
	for i in range(_rolled.size() - 1, -1, -1):
		if not claimed.has(_rolled[i]) and not kept.has(_rolled[i]):
			spares.append(_rolled[i])
	for seat in displaced:
		icon_order[seat] = spares.pop_front()


## Which animal (index into PlayerInfo.ICON_PATHS) the player has, or -1 for a coloured disc.
func icon_index(player_id: int) -> int:
	if player_id >= 0 and player_id < icon_order.size():
		return icon_order[player_id]
	return -1


func background() -> Texture2D:
	return load("%s%s.png" % [BACKGROUND_DIR, BACKGROUNDS[background_index]]) as Texture2D


## The player's animal, or a coloured disc once the animals run out.
func icon(player_id: int) -> Texture2D:
	if player_id >= 0 and player_id < icon_order.size():
		return PlayerInfo.icon_at(icon_order[player_id])
	return PlayerInfo.disc(PlayerInfo.color(player_id))
