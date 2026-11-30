class_name CardChessPlayerPanel
extends PlayerPanel
## A player and their cards: the shared PlayerPanel with the card hand tucked under the portrait. The same scene
## is used for both sides, and at a smaller size in portrait layout (`set_compact`).

const ICON_LARGE := 220.0
const ICON_COMPACT := 150.0
## Card heights (PlayingCard: the width follows).
const CARD_LARGE := 170.0
const CARD_COMPACT := 142.0

@onready var hand: HandView = $Head/Content/Hand

func _ready() -> void:
	super()
	set_compact(false)


func set_player(new_player_id: int, display_name: String, texture: Texture2D) -> void:
	show_player(new_player_id, display_name, texture)


## Compact (portrait) sizing: the same layout, smaller.
func set_compact(compact: bool) -> void:
	var card_height := CARD_COMPACT if compact else CARD_LARGE
	hand.set_card_height(card_height)
	_hand_headroom = PlayingCard.headroom_for_height(card_height)
	set_icon_size(ICON_COMPACT if compact else ICON_LARGE)
