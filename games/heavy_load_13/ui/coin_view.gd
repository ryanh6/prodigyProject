class_name HeavyLoadCoin
extends GameChip
## One Heavy 13 chip (a GameChip, so it sizes, swells, flips and pops like every chip). Drawn from the chip art
## (assets/chips/chip_<kind>.png): a red, blue or green hex chip, or the rainbow chip; `HIDDEN` is the black chip that
## stands in for a pick that is locked but not public yet. A player holds two chips of each colour and one rainbow,
## and every chip is its own view. Passive in a player panel, clickable (`clickable`) in the pick row.
## All it adds is where its art lives and that it is a hexagon.

const ART_DIR := "res://games/heavy_load_13/assets/chips/"
## Width / height of the art (every chip is trimmed to its hexagon, so they all share this framing).
const ASPECT := 240.0 / 204.0

## The chip's height under its Heavy 13 name.
var coin_size: float:
	get:
		return chip_height
	set(new_size):
		chip_height = new_size


func _init() -> void:
	super()
	aspect = ASPECT
	kind = "red"


## The art for a kind, loaded once. Null if the file is missing or not imported yet.
static func art(for_kind: String) -> Texture2D:
	return GameChip.cached_art("%schip_%s.png" % [ART_DIR, for_kind])


## Size of a chip that is `height` tall.
static func size_for_height(height: float) -> Vector2:
	return GameChip.size_for(height, ASPECT)


## A flat-topped hexagon's corners inside `rect`, grown by `grow` pixels all round.
static func hex_points(rect: Rect2, grow: float = 0.0) -> PackedVector2Array:
	var box := rect.grow(grow)
	var x := box.position.x
	var y := box.position.y
	var w := box.size.x
	var h := box.size.y
	return PackedVector2Array([
		Vector2(x + w * 0.25, y), Vector2(x + w * 0.75, y), Vector2(x + w, y + h * 0.5),
		Vector2(x + w * 0.75, y + h), Vector2(x + w * 0.25, y + h), Vector2(x, y + h * 0.5),
		Vector2(x + w * 0.25, y),
	])


func _texture_for(chip_kind: String) -> Texture2D:
	return art(chip_kind)


func _outline_points(rect: Rect2, grow: float = 0.0) -> PackedVector2Array:
	return hex_points(rect, grow)


func _fallback_colour(chip_kind: String) -> Color:
	return HeavyLoadStyle.SCALE_COLORS.get(chip_kind, super._fallback_colour(chip_kind))


## Heavy 13's own gold.
func _selected_colour() -> Color:
	return HeavyLoadStyle.GOLD


func _new_ghost() -> GameChip:
	return HeavyLoadCoin.new()
