class_name GradationTileArt
extends RefCounted
## Finds the tile pictures in assets/tiles/ (see the README there):
##   tile_<colour>_<n>.png      a tile of that colour showing number n
##   tile_<colour>_hidden.png   the blank tile of that colour
## Colours: black, dark, light, white (GradationGame.COLORS).

const DIR := "res://games/gradation/assets/tiles/"
## Width / height of a tile picture (the same tiles as Black and White).
const ASPECT: float = 0.7474

static var _cache: Dictionary = {}


static func face(color: StringName, number: int) -> Texture2D:
	return _load("tile_%s_%d.png" % [String(color), number])


static func hidden(color: StringName) -> Texture2D:
	return _load("tile_%s_hidden.png" % String(color))


## A colour to draw a tile in when its picture is missing (and for the round history's chips).
static func colour_of(color: StringName) -> Color:
	match color:
		&"black":
			return Color(0.1, 0.1, 0.11)
		&"dark":
			return Color(0.36, 0.36, 0.38)
		&"light":
			return Color(0.68, 0.68, 0.7)
	return Color(0.95, 0.94, 0.9)


## Text that reads on a tile of `color`: light on the dark tiles, dark on the light ones.
static func ink_of(color: StringName) -> Color:
	return Color(0.95, 0.95, 0.95) if color == &"black" or color == &"dark" else Color(0.1, 0.1, 0.1)


static func _load(file_name: String) -> Texture2D:
	if not _cache.has(file_name):
		var path := DIR + file_name
		_cache[file_name] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[file_name]
