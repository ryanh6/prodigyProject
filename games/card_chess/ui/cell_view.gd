class_name CellView
extends Button
## One clickable square. It draws highlights only; pieces live in the board's
## separate piece layer so they can slide between cells.

signal cell_pressed(board_pos: Vector2i)

var board_pos := Vector2i.ZERO

const LIGHT_SQUARE := Color(0.93, 0.82, 0.62)
const DARK_SQUARE := Color(0.55, 0.38, 0.22)

@onready var background: ColorRect = %Background
@onready var highlight: ColorRect = %Highlight
@onready var throne_marker: ColorRect = %ThroneMarker


func _ready() -> void:
	pressed.connect(func() -> void: cell_pressed.emit(board_pos))


func set_highlight(color: Color) -> void:
	highlight.color = color
	highlight.visible = color.a > 0.0


## Boards drawn by artwork want invisible cells; other boards get a checker pattern.
func set_checker(enabled: bool, light: bool) -> void:
	background.visible = enabled
	background.color = LIGHT_SQUARE if light else DARK_SQUARE


func set_throne(is_throne: bool) -> void:
	throne_marker.visible = is_throne
