class_name TileArt
extends RefCounted
## Finds the tile pictures in assets/tiles/:
##   tile_0.png ... tile_8.png                    the numbered faces
##   tile_white_hidden.png, tile_black_hidden.png the colour-only tiles opponents see
## Drop a new picture in with the same name to change a tile.

const DIR := "res://games/black_and_white/assets/tiles/"
## Width / height of a tile picture.
const ASPECT: float = 0.7474

static var _cache: Dictionary = {}


static func face(number: int) -> Texture2D:
	return _load("tile_%d.png" % number)


static func hidden(color: StringName) -> Texture2D:
	return _load("tile_%s_hidden.png" % String(color))


## The colour a hidden tile is drawn in when its picture is missing.
static func colour_of(color: StringName) -> Color:
	return Color(0.95, 0.94, 0.9) if color == &"white" else Color(0.1, 0.1, 0.11)


static func _load(file_name: String) -> Texture2D:
	if not _cache.has(file_name):
		var path := DIR + file_name
		_cache[file_name] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[file_name]
