class_name HeavyLoadFlyingLoot
extends FlyingIcon
## A cube or a coin in the air: between a roster seat and the turn column, from the turn column to
## a scale, or from a scale to the player who took the cube. It is a FlyingIcon (same glide, same
## live end-point following) that carries a cube or coin view and keeps it the size of the flyer,
## so it grows and shrinks on the way.

var _piece: Control


func show_cube(weight: int, tint: Color = Color.TRANSPARENT) -> void:
	var cube := HeavyLoadCube.new()
	cube.show_cube(weight, tint)
	_hold(cube)


func show_coin(kind: String) -> void:
	var coin := HeavyLoadCoin.new()
	coin.kind = kind
	_hold(coin)


func _hold(piece: Control) -> void:
	_piece = piece
	piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
	piece.position = Vector2.ZERO
	add_child(piece)
	resized.connect(_fit)


func _fit() -> void:
	if _piece != null:
		_piece.size = size
