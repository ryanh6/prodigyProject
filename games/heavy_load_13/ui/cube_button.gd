class_name HeavyLoadCubeButton
extends GameBlockButton
## One cube (weight 0-6) in the pick row: a GameBlockButton, so it rises under the mouse and pops up when chosen,
## like every card, tile and block in the project. Its picture is a HeavyLoadCube (the same art that stands on the
## scales). Emits `cube_pressed` with its weight and never changes game state.

signal cube_pressed(number: int)

## How tall the cube is drawn. The button is taller than that by the room the lift needs.
const CUBE_HEIGHT := 50.0

var number: int = 0


func _make_block() -> GameBlock:
	return HeavyLoadCube.new()


func _ready() -> void:
	set_block_height(CUBE_HEIGHT)
	super._ready()
	block_pressed.connect(func(_value: int) -> void: cube_pressed.emit(number))


func show_number(new_number: int) -> void:
	number = new_number
	show_value(new_number)
