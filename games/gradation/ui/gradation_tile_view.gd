class_name GradationTileView
extends GameTile
## One Gradation tile (a GameTile, so it sizes, pops, flips and flies like every tile). It shows its number on its
## colour, or just its colour (an opponent's tile, a tile placed face down, or a tile not numbered yet).

## A face-up tile was clicked: which slot of the hand it is (-1 for a tile that isn't in a hand).
signal tile_pressed(slot: int)

## Which of the seven tiles this is (set by the hand), or -1.
var slot: int = -1
## The number shown, or -1 when only the colour is shown.
var number: int = -1
var color: StringName = &""


func _init() -> void:
	super()
	aspect = GradationTileArt.ASPECT


func _ready() -> void:
	super._ready()
	pressed.connect(func() -> void: tile_pressed.emit(slot))


func show_number(new_color: StringName, new_number: int) -> void:
	color = new_color
	number = new_number
	show_face(GradationTileArt.face(new_color, new_number), str(new_number))


func show_colour(new_color: StringName) -> void:
	color = new_color
	number = -1
	show_hidden(GradationTileArt.hidden(new_color), GradationTileArt.colour_of(new_color))


func _new_ghost() -> GameTile:
	return GradationTileView.new()
