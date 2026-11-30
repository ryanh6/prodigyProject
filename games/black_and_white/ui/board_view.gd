class_name BlackWhiteBoardView
extends HBoxContainer
## Owns the two placement slot views. Placement rules stay in BlackWhiteGame.
signal placement_requested
@onready var my_slot: SlotView = $MySlot
@onready var opponent_slot: SlotView = $OpponentSlot
func _ready() -> void:
	my_slot.pressed.connect(placement_requested.emit)
	opponent_slot.disabled = true
## `reveal_numbers`: a spectator sees the number on every placed tile.
func show_placements(game: BlackWhiteGame, left_id: int, reveal_numbers: bool = false) -> void:
	for entry in [[my_slot, left_id], [opponent_slot, 1 - left_id]]:
		var slot: SlotView = entry[0]
		var color: StringName = game.players[entry[1]].placed_color
		if color == &"":
			slot.show_empty()
		else:
			var number: int = game.players[entry[1]].placed_tile if reveal_numbers else -1
			slot.show_tile(color, number)
