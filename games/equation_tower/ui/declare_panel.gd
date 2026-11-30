class_name EquationDeclarePanel
extends VBoxContainer
## What the player who buzzed in sees: "How many moves?", a stepper (− number +) and Declare. The screen gives the
## range (0 up to one fewer than the lowest declaration so far) and a starting number; the panel emits `declared`.
## The mouse wheel over the number steps it too.

signal declared(moves: int)

@onready var prompt: Label = %Prompt
@onready var minus_button: Button = %Minus
@onready var plus_button: Button = %Plus
@onready var number_label: Label = %Number
@onready var declare_button: Button = %Declare

var moves: int = 0
var lowest: int = 0
var highest: int = 15


func _ready() -> void:
	prompt.add_theme_color_override("font_color", EquationTowerStyle.INK)
	prompt.add_theme_font_size_override("font_size", 18)
	number_label.add_theme_font_override("font", ScoreStyle.FONT)
	number_label.add_theme_font_size_override("font_size", 52)
	number_label.add_theme_color_override("font_color", EquationTowerStyle.INK)
	number_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.8))
	number_label.add_theme_constant_override("outline_size", 6)
	number_label.mouse_filter = Control.MOUSE_FILTER_STOP
	number_label.gui_input.connect(_on_number_input)
	for button: Button in [minus_button, plus_button]:
		EquationTowerStyle.paint_button(button, Color("#7a5c3e"))
		button.add_theme_font_size_override("font_size", 26)
	EquationTowerStyle.paint_button(declare_button, EquationTowerStyle.GOOD)
	minus_button.pressed.connect(func() -> void: _step(-1))
	plus_button.pressed.connect(func() -> void: _step(1))
	declare_button.pressed.connect(func() -> void: declared.emit(moves))


## Asks `who` for a number between `low` and `high`, starting at `start`.
func ask(who: String, low: int, high: int, start: int) -> void:
	lowest = low
	highest = maxi(high, low)
	prompt.text = "%s: how many moves?" % who
	_set_moves(clampi(start, lowest, highest))


func _step(delta: int) -> void:
	_set_moves(clampi(moves + delta, lowest, highest))


func _set_moves(value: int) -> void:
	moves = value
	number_label.text = str(moves)
	minus_button.disabled = moves <= lowest
	plus_button.disabled = moves >= highest
	declare_button.text = "Declare %d move%s" % [moves, "" if moves == 1 else "s"]


func _on_number_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_step(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_step(-1)
