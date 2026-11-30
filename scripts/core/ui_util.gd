class_name UiUtil
extends RefCounted
## Small UI helpers shared by the games.


## Buttons that only act as click areas over custom artwork shouldn't draw
## Godot's grey hover/pressed/focus boxes behind it.
static func clear_button_styles(button: Button) -> void:
	for style_name in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(style_name, StyleBoxEmpty.new())
