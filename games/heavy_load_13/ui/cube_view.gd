class_name HeavyLoadCube
extends GameBlock
## One Heavy 13 number cube (a GameBlock, so it sizes, drops, flips and pops like every block). Drawn from the cube
## art (assets/cubes/cube_0..6.png); `weight` HIDDEN shows the blank face-down cube (a pick that is locked but not
## public yet). A tint adds the owner's dot on the front face. Used on the scales, under each player and in the
## pick row (inside a HeavyLoadCubeButton). The scale view owns and reuses the ones on the scales.

const ART_DIR := "res://games/heavy_load_13/assets/cubes/"
## Width / height of the art (it is trimmed to the cube, so every face has the same framing).
const ASPECT := 249.0 / 256.0

## The cube's number (its weight); the block's value under its Heavy 13 name.
var weight: int:
	get:
		return value
	set(new_weight):
		value = new_weight


func _init() -> void:
	super()
	aspect = ASPECT


## The art for a weight, loaded once. Null if the file is missing or not imported yet.
static func art(for_weight: int) -> Texture2D:
	return GameBlock.cached_art(ART_DIR + ("cube_blank.png" if for_weight < 0 else "cube_%d.png" % for_weight))


## Size of a cube that is `height` tall.
static func size_for_height(height: float) -> Vector2:
	return GameBlock.size_for(height, ASPECT)


func show_cube(cube_weight: int, owner_color: Color) -> void:
	show_block(cube_weight, owner_color)


func _texture_for(block_value: int) -> Texture2D:
	return art(block_value)


func _new_ghost() -> GameBlock:
	return HeavyLoadCube.new()
