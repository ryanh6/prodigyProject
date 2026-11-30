class_name TileView
extends GameTile
## One Black and White tile (a GameTile, so it sizes, pops, flips and flies like every tile). It either shows its
## number (your own tiles) or just its colour (an opponent's tile, or any tile placed face down). All it adds is
## which tile it is and where its art lives (TileArt).

signal tile_pressed(number: int)

## The number being shown, or -1 when only a colour is shown.
var number: int = -1
var color: StringName = &""


func _init() -> void:
	super()
	aspect = TileArt.ASPECT


func _ready() -> void:
	super._ready()
	pressed.connect(func() -> void: tile_pressed.emit(number))


## Face up: the tile's number.
func show_number(new_number: int) -> void:
	number = new_number
	color = BlackWhiteGame.color_of(new_number)
	show_face(TileArt.face(new_number), str(new_number))


## Hidden: only the tile's colour.
func show_colour(new_color: StringName) -> void:
	number = -1
	color = new_color
	show_hidden(TileArt.hidden(new_color), TileArt.colour_of(new_color))


func _new_ghost() -> GameTile:
	return TileView.new()
