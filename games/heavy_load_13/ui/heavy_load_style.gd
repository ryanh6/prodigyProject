class_name HeavyLoadStyle
extends RefCounted
## Colours and StyleBox helpers shared by Heavy 13's components, so no component carries its
## own copy of the palette.

const INK := Color(0.17, 0.1, 0.05)
const GOLD := Color("#f2b705")
const CREAM := Color("#fffaf0")
const SCALE_COLORS := {
	"red": Color("#d9453b"),
	"blue": Color("#2f78c4"),
	"green": Color("#3b9e4b"),
}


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


