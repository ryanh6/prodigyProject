class_name GradationHandView
extends HBoxContainer
## One player's seven tiles, in one row under their portrait.
##
##   show_faces()   your own tiles (or, for a spectator, both players'), in gradient order, each in its fixed spot:
##                  black, dark, light, white, light, dark, black, lowest number to highest. A played tile leaves a
##                  gap. Before the tiles are numbered they show just their colours.
##   show_hidden()  somebody else's tiles: only colours, in the order they lie (GradationPlayer.layout: the gradient,
##                  or a random order with the shuffle option), with a gap wherever a tile was played from. Without
##                  the shuffle that is always the right-hand tile of that colour, so a gap never says which went.
##   show_faces_at()  your own tiles with the shuffle option: in the layout's order, which tile is where being this
##                  screen's own arrangement (GradationScreen).

## One of your face-up tiles was clicked (its slot, 0 to 6).
signal tile_chosen(slot: int)

var _tiles: Array[GradationTileView] = []
var _showing_faces: bool = false
## True while tile i is position i of a layout (show_faces_at, show_hidden) rather than slot i.
var _by_position: bool = false


func _ready() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for slot in GradationGame.TILE_COUNT:
		var tile := GradationTileView.new()
		tile.slot = slot
		tile.show_colour(GradationGame.color_of_slot(slot))
		tile.tile_pressed.connect(_on_tile_pressed)
		add_child(tile)
		_tiles.append(tile)


func set_tile_size(tile_size: Vector2, separation: float) -> void:
	add_theme_constant_override("separation", roundi(separation))
	for tile in _tiles:
		tile.set_tile_size(tile_size)


## `player`'s own tiles. `enabled`: they can be clicked. `selected`: the slot picked to play (-1 none).
## `dim_idle`: a hand that can't be clicked is greyed a little (a spectator turns it off for whoever is to move).
func show_faces(player: GradationPlayer, enabled: bool, selected: int, dim_idle: bool = true) -> void:
	_showing_faces = player.knows_tiles()
	_by_position = false
	for slot in _tiles.size():
		var tile := _tiles[slot]
		tile.slot = slot
		var color := GradationGame.color_of_slot(slot)
		var held := not player.knows_tiles() or not bool(player.used[slot])
		if player.knows_tiles():
			tile.show_number(color, int(player.tiles[slot]))
		else:
			tile.show_colour(color)
		var clickable := enabled and held and player.knows_tiles()
		tile.modulate.a = 1.0 if held else 0.0
		tile.disabled = not clickable
		tile.mouse_filter = Control.MOUSE_FILTER_STOP if held else Control.MOUSE_FILTER_IGNORE
		tile.set_dimmed(held and not enabled and dim_idle and player.knows_tiles())
		tile.set_selected(held and slot == selected)


## Somebody else's tiles: the colour at each position, a gap where one was played.
func show_hidden(layout: Array, gone: Array) -> void:
	_showing_faces = false
	_by_position = true
	for index in _tiles.size():
		var tile := _tiles[index]
		var color: StringName = StringName(layout[index]) if index < layout.size() else GradationGame.color_of_slot(index)
		tile.slot = -1
		tile.show_colour(color)
		tile.modulate.a = 0.0 if index < gone.size() and bool(gone[index]) else 1.0
		tile.disabled = true
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.set_dimmed(false)
		tile.set_selected(false)


## Your own tiles where they lie with the shuffle option: `arrangement[i]` is the slot (which of your seven tiles)
## at position i, -1 where one was played.
func show_faces_at(player: GradationPlayer, arrangement: Array, enabled: bool, selected: int, dim_idle: bool = true) -> void:
	_showing_faces = true
	_by_position = true
	for index in _tiles.size():
		var tile := _tiles[index]
		var slot: int = int(arrangement[index]) if index < arrangement.size() else -1
		var held := slot >= 0
		tile.slot = slot
		if held:
			tile.show_number(GradationGame.color_of_slot(slot), int(player.tiles[slot]))
		else:
			tile.show_colour(StringName(player.layout[index]) if index < player.layout.size() else GradationGame.color_of_slot(index))
		tile.modulate.a = 1.0 if held else 0.0
		tile.disabled = not (enabled and held)
		tile.mouse_filter = Control.MOUSE_FILTER_STOP if held else Control.MOUSE_FILTER_IGNORE
		tile.set_dimmed(held and not enabled and dim_idle)
		tile.set_selected(held and slot == selected)


func is_showing_faces() -> bool:
	return _showing_faces


## Your tile `slot` (wherever it lies).
func tile_at(slot: int) -> GradationTileView:
	if _by_position:
		for tile in _tiles:
			if tile.slot == slot and slot >= 0 and tile.modulate.a > 0.5:
				return tile
		return null
	return _tiles[slot] if slot >= 0 and slot < _tiles.size() else null


## The tile a placement flies out of: the position it was played from when tiles are shown by position, that slot
## when the gradient faces are showing, otherwise the last tile of that colour still there.
func source_tile(slot: int, color: StringName, position: int = -1) -> GradationTileView:
	if _by_position and position >= 0 and position < _tiles.size():
		var at := _tiles[position]
		return at if at.modulate.a > 0.5 else null
	if _showing_faces and slot >= 0:
		var tile := _tiles[slot]
		return tile if tile.modulate.a > 0.5 else null
	for index in range(_tiles.size() - 1, -1, -1):
		var tile := _tiles[index]
		if tile.color == color and tile.modulate.a > 0.5:
			return tile
	return null


func _on_tile_pressed(slot: int) -> void:
	if slot >= 0:
		tile_chosen.emit(slot)
