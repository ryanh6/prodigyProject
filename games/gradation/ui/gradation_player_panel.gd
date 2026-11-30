class_name GradationPlayerPanel
extends PlayerPanel
## A player and their seven tiles: the shared PlayerPanel with the hand tucked under the portrait.

signal tile_chosen(slot: int)

@onready var hand: GradationHandView = $Head/Content/Hand


func _ready() -> void:
	super()
	hand.tile_chosen.connect(tile_chosen.emit)


func set_tile_size(tile_size: Vector2, gap: float) -> void:
	hand.set_tile_size(tile_size, gap)
	set_hand_headroom(LiftButton.headroom_for(tile_size.y))


## `reveal`: show this player's numbers (only for the viewer's own tiles, or for a spectator). `arrangement`: with
## the shuffle option, the slot at each position (GradationScreen); empty without it.
func show_hand(player: GradationPlayer, reveal: bool, enabled: bool, selected: int, dim_idle: bool = true,
		arrangement: Array = []) -> void:
	if reveal and player.knows_tiles() and not arrangement.is_empty():
		hand.show_faces_at(player, arrangement, enabled, selected, dim_idle)
	elif reveal and player.knows_tiles():
		hand.show_faces(player, enabled, selected, dim_idle)
	else:
		hand.show_hidden(player.layout, player.gone)
