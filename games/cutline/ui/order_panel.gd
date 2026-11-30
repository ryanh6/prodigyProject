class_name CutlineOrderPanel
extends PanelContainer
## What the winner of the bid sees while choosing the placement order: a title, a hint, and Undo / Clear /
## Confirm buttons. The players themselves are picked by clicking them on the roster (the screen does that);
## this panel only reports `undo`, `cleared` and `confirmed`. It only shows what it is told.

signal undo
signal cleared
signal confirmed

@onready var title_label: Label = %Title
@onready var info_label: Label = %Info
@onready var controls: HBoxContainer = %Controls
@onready var undo_button: Button = %Undo
@onready var clear_button: Button = %Reset
@onready var confirm_button: Button = %Confirm


func _ready() -> void:
	add_theme_stylebox_override("panel", CutlineStyle.flat(Color(1, 0.98, 0.94, 0.88), Color(CutlineStyle.INK, 0.45), 2, 12, 8))
	title_label.add_theme_color_override("font_color", CutlineStyle.INK)
	info_label.add_theme_color_override("font_color", CutlineStyle.MUTED)
	undo_button.pressed.connect(func() -> void: undo.emit())
	clear_button.pressed.connect(func() -> void: cleared.emit())
	confirm_button.pressed.connect(func() -> void: confirmed.emit())


## Choosing: `picked` of `total` players are in the order so far.
func show_choosing(title: String, picked: int, total: int) -> void:
	title_label.text = title
	info_label.text = "Click the players in the order they place their cards (%d of %d). The order runs back again on the second lap." % [picked, total]
	controls.visible = true
	undo_button.disabled = picked == 0
	clear_button.disabled = picked == 0
	confirm_button.disabled = picked < total


## Somebody else is choosing.
func show_waiting(text: String) -> void:
	title_label.text = text
	info_label.text = ""
	controls.visible = false
