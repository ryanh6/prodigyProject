class_name BlackWhitePlayerPanel
extends PlayerPanel
## A player and their tiles: the shared PlayerPanel with the tile hand tucked under the portrait. The screen
## decides whose numbers are visible.

signal tile_chosen(number: int)

@onready var hand: TileHandView = $Head/Content/Hand


func _ready() -> void:
	super()
	hand.tile_chosen.connect(tile_chosen.emit)


## The tile size, and the head-room each tile keeps above itself so it can rise (the panel tucks that away).
func set_tile_size(tile_size: Vector2, gap: float) -> void:
	hand.set_tile_size(tile_size, gap)
	set_hand_headroom(LiftButton.headroom_for(tile_size.y))


## `arrangement`: with the shuffle option, the number at each position (see BlackWhiteScreen); empty without it.
func show_hand(player: BlackWhitePlayer, reveal: bool, enabled: bool, selected: int, dim_idle: bool = true,
		arrangement: Array = []) -> void:
	if reveal and not arrangement.is_empty():
		hand.show_faces_at(arrangement, player.layout, enabled, selected, dim_idle)
	elif reveal:
		hand.show_faces(player.hand, enabled, selected, dim_idle)
	else:
		hand.show_hidden(player.layout, player.gone)
