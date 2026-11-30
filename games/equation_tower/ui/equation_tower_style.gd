class_name EquationTowerStyle
extends RefCounted
## Colours and StyleBox helpers shared by Equation Tower's components, so no component carries its own copy of the
## palette. The four block colours are the show's: purple numbers, red plus, green minus, blue times.

const INK := Color(0.17, 0.1, 0.05)
const MUTED := Color(0.42, 0.36, 0.3)
const GOLD := Color("#f2b705")
const CREAM := Color("#fffaf0")
const GOOD := Color("#2e8b46")
const BAD := Color("#b8352b")
## Block faces by kind (EquationTowerSolver.Kind: NUMBER, ADD, SUB, MUL), and the ink printed on them.
const BLOCK_COLORS: Array[Color] = [Color("#5b2a8c"), Color("#c3222b"), Color("#23863b"), Color("#1f45d6")]
const BLOCK_INK: Array[Color] = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
## The plaques over the stands (target and height): a dark ribbon with the title, a dusty-rose plate with the number.
const PLAQUE_RIBBON := Color("#3b2231")
const PLAQUE_PLATE := Color("#c9a5b8")


static func flat(fill: Color, border: Color, border_width: int, radius: int, pad: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(pad)
	return style


static func paint_button(button: Button, fill: Color, text_color: Color = Color.WHITE) -> void:
	button.add_theme_stylebox_override("normal", flat(fill, fill.darkened(0.4), 3, 10, 6))
	button.add_theme_stylebox_override("hover", flat(fill.lightened(0.15), fill.darkened(0.4), 3, 10, 6))
	button.add_theme_stylebox_override("pressed", flat(fill.darkened(0.15), fill.darkened(0.5), 3, 10, 6))
	button.add_theme_stylebox_override("disabled", flat(Color(0.85, 0.82, 0.75), Color(0.7, 0.66, 0.58), 3, 10, 6))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, text_color)
	button.add_theme_color_override("font_disabled_color", Color(0.55, 0.5, 0.42))
