class_name HeavyLoadPlacePanel
extends HFlowContainer
## The placing row. Placing itself is done by clicking a scale (the scale views flash while one
## is available), so all that is left here is Pass. Emits intent only.

signal pass_requested

@onready var pass_button: Button = %PassButton


func _ready() -> void:
	HeavyLoadStyle.paint_button(pass_button, Color("#8a6a3a"))
	pass_button.pressed.connect(pass_requested.emit)


## What `actor` can do now. `game` is only read.
func show_options(game: HeavyLoad13Game, actor: int) -> void:
	pass_button.visible = game.can_pass(actor)
