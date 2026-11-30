class_name EquationSolvePanel
extends VBoxContainer
## The builder's controls: how many moves are used out of how many were declared, a hint, Flip (the picked block and
## everything above it) and Give up. Everyone sees the count; only the builder's device gets working buttons. Emits
## intent; the screen decides what each does.

signal flip_requested
signal give_up_requested

@onready var count_label: Label = %MoveCount
@onready var hint_label: Label = %Hint
@onready var flip_button: Button = %Flip
@onready var give_up_button: Button = %GiveUp
@onready var buttons: HBoxContainer = %Buttons


func _ready() -> void:
	count_label.add_theme_font_override("font", ScoreStyle.FONT)
	count_label.add_theme_font_size_override("font_size", 30)
	count_label.add_theme_color_override("font_color", EquationTowerStyle.INK)
	hint_label.add_theme_color_override("font_color", EquationTowerStyle.MUTED)
	hint_label.add_theme_font_size_override("font_size", 14)
	EquationTowerStyle.paint_button(flip_button, Color("#d49a12"), EquationTowerStyle.INK)
	EquationTowerStyle.paint_button(give_up_button, Color("#8a6f5a"))
	flip_button.pressed.connect(flip_requested.emit)
	give_up_button.pressed.connect(give_up_requested.emit)


## `used` of `allowed` moves. `can_act`: this device builds (buttons work). `flip_count`: how many blocks Flip would
## turn over (0 or 1: nothing to flip).
func show_progress(used: int, allowed: int, can_act: bool, flip_count: int, hint: String) -> void:
	count_label.text = "Moves  %d / %d" % [used, allowed]
	hint_label.text = hint
	buttons.visible = can_act
	flip_button.disabled = flip_count < 2
	flip_button.text = "Flip top %d" % flip_count if flip_count >= 2 else "Flip"
