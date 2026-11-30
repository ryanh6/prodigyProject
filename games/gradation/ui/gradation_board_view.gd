class_name GradationBoardView
extends HBoxContainer
## The two places in the middle where this round's tiles go: the viewer's (left) and the other player's (right).

signal placement_requested

var my_slot: GradationSlotView
var opponent_slot: GradationSlotView


func _init() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 20)
	my_slot = GradationSlotView.new()
	my_slot.name = "MySlot"
	add_child(my_slot)
	opponent_slot = GradationSlotView.new()
	opponent_slot.name = "OpponentSlot"
	add_child(opponent_slot)


func _ready() -> void:
	my_slot.pressed.connect(placement_requested.emit)
	opponent_slot.disabled = true


## What is on the table. `left_id` is the player on the left. A placed tile is face down until the round is
## decided (then everyone sees both numbers); `reveal_all` shows numbers at once (a spectator).
func show_placements(game: GradationGame, left_id: int, reveal_all: bool = false) -> void:
	var decided := game.phase == GradationGame.Phase.ROUND_OVER or game.phase == GradationGame.Phase.MATCH_OVER
	for entry in [[my_slot, left_id], [opponent_slot, 1 - left_id]]:
		var slot: GradationSlotView = entry[0]
		var player: GradationPlayer = game.players[entry[1]]
		if player.placed_color == &"":
			slot.show_empty()
		else:
			var shown: int = player.placed_number if (decided or reveal_all) else -1
			slot.show_tile(player.placed_color, shown)
