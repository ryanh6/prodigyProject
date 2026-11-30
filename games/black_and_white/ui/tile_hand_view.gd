class_name TileHandView
extends VBoxContainer
## One player's nine tiles, in a single row under their icon: the 4 white tiles, then the 5 black ones.
##
##     1  3  5  7   0  2  4  6  8
##
## Two ways to show a hand:
##   show_faces()   your own tiles (or, for a spectator, both players' tiles), each in a fixed spot. A tile you've played
##                  leaves a gap, so you can see at a glance what's missing.
##   show_hidden()  somebody else's tiles: just their colours, in the order they lie (BlackWhitePlayer.layout),
##                  with a gap wherever a tile was played from. Without the shuffle option that is always the end of
##                  the white or black group, so no position implies a number.
##   show_faces_at()  your own tiles with the shuffle option: they lie in the layout's random order of colours,
##                  and which number sits at which spot is this screen's own arrangement (see BlackWhiteScreen).

signal tile_chosen(number: int)

const TILE_SCENE: PackedScene = preload("res://games/black_and_white/scenes/tile_view.tscn")
const WHITE_TILES: int = 4   # 1, 3, 5, 7
const BLACK_TILES: int = 5   # 0, 2, 4, 6, 8

## Slots 0-3 are the white tiles, slots 4-8 the black tiles.
var _tiles: Array[TileView] = []
## The white group and the black group, side by side in one line.
var _rows: Array[HBoxContainer] = []
var _line: HBoxContainer
var _showing_faces: bool = false
## True while the tiles are shown by position (show_faces_at / show_hidden): tile i is position i.
var _by_position: bool = false


## The tile number that lives in a slot.
static func number_for_slot(slot: int) -> int:
	return slot * 2 + 1 if slot < WHITE_TILES else (slot - WHITE_TILES) * 2


## The slot a tile number lives in.
static func slot_for_number(number: int) -> int:
	return (number - 1) >> 1 if number % 2 == 1 else WHITE_TILES + (number >> 1)


func _ready() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 0)   # each tile already includes head-room to pop up into
	_line = HBoxContainer.new()
	_line.alignment = BoxContainer.ALIGNMENT_CENTER
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_line)
	for count in [WHITE_TILES, BLACK_TILES]:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_line.add_child(row)
		_rows.append(row)
		for index in count:
			var tile: TileView = TILE_SCENE.instantiate()
			row.add_child(tile)
			tile.tile_pressed.connect(_on_tile_pressed)
			_tiles.append(tile)


func set_tile_size(tile_size: Vector2, separation: float) -> void:
	_line.add_theme_constant_override("separation", roundi(separation))
	for row in _rows:
		row.add_theme_constant_override("separation", roundi(separation))
	for tile in _tiles:
		tile.set_tile_size(tile_size)


## `hand` is the list of numbers still held.
## `dim_idle`: a hand that can't be clicked is greyed a little. A spectator's screen turns that off
## for the hand whose turn it is, so you can tell whose move it is.
func show_faces(hand: Array, enabled: bool, selected_number: int, dim_idle: bool = true) -> void:
	_showing_faces = true
	_by_position = false
	for slot in _tiles.size():
		var tile := _tiles[slot]
		var number := number_for_slot(slot)
		var held := hand.has(number)
		tile.show_number(number)
		tile.modulate.a = 1.0 if held else 0.0
		tile.disabled = not (enabled and held)
		tile.mouse_filter = Control.MOUSE_FILTER_STOP if held else Control.MOUSE_FILTER_IGNORE
		tile.set_dimmed(held and not enabled and dim_idle)
		tile.set_selected(held and number == selected_number)


## Somebody else's tiles: the colour at each position (`layout`), and a gap where one was played (`gone`).
func show_hidden(layout: Array, gone: Array) -> void:
	_showing_faces = false
	_by_position = true
	for slot in _tiles.size():
		var tile := _tiles[slot]
		var held := slot < layout.size() and not bool(gone[slot])
		tile.show_colour(StringName(layout[slot]) if slot < layout.size() else BlackWhiteGame.BLACK)
		tile.modulate.a = 1.0 if held else 0.0
		tile.disabled = true
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.set_dimmed(false)
		tile.set_selected(false)


## Your own tiles where they lie with the shuffle option: `arrangement[i]` is the number at position i (-1: played).
func show_faces_at(arrangement: Array, layout: Array, enabled: bool, selected_number: int, dim_idle: bool = true) -> void:
	_showing_faces = true
	_by_position = true
	for slot in _tiles.size():
		var tile := _tiles[slot]
		var number: int = int(arrangement[slot]) if slot < arrangement.size() else -1
		var held := number >= 0
		if held:
			tile.show_number(number)
		else:
			tile.show_colour(StringName(layout[slot]) if slot < layout.size() else BlackWhiteGame.BLACK)
		tile.modulate.a = 1.0 if held else 0.0
		tile.disabled = not (enabled and held)
		tile.mouse_filter = Control.MOUSE_FILTER_STOP if held else Control.MOUSE_FILTER_IGNORE
		tile.set_dimmed(held and not enabled and dim_idle)
		tile.set_selected(held and number == selected_number)


func is_showing_faces() -> bool:
	return _showing_faces


func tile_for_number(number: int) -> TileView:
	if _by_position:
		for tile in _tiles:
			if tile.number == number and tile.modulate.a > 0.5:
				return tile
		return null
	return _tiles[slot_for_number(number)]


## The tile at position `position` (shown by position).
func tile_at(position: int) -> TileView:
	return _tiles[position] if position >= 0 and position < _tiles.size() else null


## The tile a placement should fly out of: the spot it was played from when the tiles are shown by position, the
## tile with that number when fixed faces are showing, otherwise the last tile of that colour that is still there.
func source_tile(number: int, color: StringName, position: int = -1) -> TileView:
	if _by_position and position >= 0 and position < _tiles.size():
		var at := _tiles[position]
		return at if at.modulate.a > 0.5 else null
	if _showing_faces and number >= 0:
		var tile := tile_for_number(number)
		return tile if tile.modulate.a > 0.5 else null

	var first := 0 if color == BlackWhiteGame.WHITE else WHITE_TILES
	var last := WHITE_TILES - 1 if color == BlackWhiteGame.WHITE else _tiles.size() - 1
	for slot in range(last, first - 1, -1):
		if _tiles[slot].modulate.a > 0.5:
			return _tiles[slot]
	return null


func _on_tile_pressed(number: int) -> void:
	if number >= 0:
		tile_chosen.emit(number)
