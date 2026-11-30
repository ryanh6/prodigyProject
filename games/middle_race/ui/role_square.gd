class_name MiddleRaceRoleSquare
extends Button
## One square in the role-select grid, styled like the role cards in the show: a white square
## with the role's token, and the role's name in white on a coloured bar along the bottom.
##
## A role someone has already drafted is greyed out and cannot be clicked. A placeholder (a role
## that does not exist yet) is a plain grey square with a question mark; every grid slot is a
## real role at the moment, so none is drawn.

const SIZE := 132.0
const BAR_HEIGHT := 36.0
## Corner radius of the square (the name bar's bottom corners follow it).
const CORNER_RADIUS := 14
## Space between the square's edge and the token.
const ICON_PAD := 8.0
## The name is drawn with a larger first letter, like the show's captions. Turn off for a
## plain single-size name.
const BIG_INITIAL := true
const INITIAL_FONT_SIZE := 28
const NAME_FONT_SIZE := 17

const WHITE := Color.WHITE
const HOVER_BORDER := Color("#f5d397")
const TAKEN_FACE := Color("#d6d4d1")
const TAKEN_BAR := Color("#a29f9b")
const PLACEHOLDER_FACE := Color("#e6e4e1")
const PLACEHOLDER_BAR := Color("#b8b5b1")
const TAKEN_TOKEN_TINT := Color(1, 1, 1, 0.55)

## Name-bar colour of each role (Offer and Copy are taken from their icons; the rest were
## sampled from the show). Same order as MiddleRaceRoles.
const BAR_COLORS: Array[Color] = [
	Color("#a14f8c"),  # Gravity (amethyst, like its new token)
	Color("#6b3b2c"),  # Reset
	Color("#6f7a1f"),  # Push
	Color("#7d0f12"),  # Delete
	Color("#d0341b"),  # With
	Color("#eb9a10"),  # Union
	Color("#1e7a34"),  # One
	Color("#6e1f80"),  # Mirror
	Color("#1f9c9a"),  # Jump
	Color("#3b3bc4"),  # Silence
	Color("#08a8d8"),  # Quick (sky blue, like its token)
	Color("#8cc414"),  # Offer (lime, like its scales)
	Color("#1a6fd4"),  # Copy (azure, like its eye)
]

## Greyscale copies of token textures, made once: source texture -> greyscale texture.
static var _grey_tokens: Dictionary = {}

var role: int = -1
var taken: bool = false
var placeholder: bool = false


## A square for a real role. `taken` greys it out and disables it; otherwise it can be
## clicked only while `clickable` (online, only the player whose turn it is may pick).
func setup(role_index: int, role_name: String, token: Texture2D, is_taken: bool, clickable: bool) -> void:
	role = role_index
	taken = is_taken
	var bar_color := TAKEN_BAR if taken else BAR_COLORS[role_index]
	var face_color := TAKEN_FACE if taken else WHITE
	var shown_token := token
	if taken and token != null:
		shown_token = _greyscale(token)
	_build(face_color, bar_color, role_name, shown_token, "", clickable and not taken)


## A square for a role that is not designed yet: it cannot be picked.
func setup_placeholder(role_name: String = "???") -> void:
	placeholder = true
	_build(PLACEHOLDER_FACE, PLACEHOLDER_BAR, role_name, null, "?", false)


func _build(face_color: Color, bar_color: Color, role_name: String, token: Texture2D, mark: String, clickable: bool) -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = custom_minimum_size
	flat = false  # a flat Button skips its normal/disabled styleboxes, which is what hid the white face
	focus_mode = Control.FOCUS_NONE
	disabled = not clickable
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if clickable else Control.CURSOR_ARROW
	var resting := _face_style(face_color, Color(0, 0, 0, 0.18), 1)
	var hovered := _face_style(face_color, HOVER_BORDER, 3)
	add_theme_stylebox_override("normal", resting)
	add_theme_stylebox_override("disabled", resting)
	add_theme_stylebox_override("hover", hovered if clickable else resting)
	add_theme_stylebox_override("pressed", hovered if clickable else resting)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	# Everything inside only draws; the button itself takes the clicks.
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)

	var icon_area := MarginContainer.new()
	icon_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "top", "right", "bottom"]:
		icon_area.add_theme_constant_override("margin_" + side, int(ICON_PAD))
	column.add_child(icon_area)

	if token != null:
		var icon := TextureRect.new()
		icon.texture = token
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if taken:
			icon.modulate = TAKEN_TOKEN_TINT
		icon_area.add_child(icon)
	elif not mark.is_empty():
		var question := Label.new()
		question.text = mark
		question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		question.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		question.add_theme_font_size_override("font_size", 48)
		question.add_theme_color_override("font_color", Color("#9a9793"))
		question.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_area.add_child(question)

	var bar := PanelContainer.new()
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = bar_color
	bar_style.content_margin_left = 4
	bar_style.content_margin_right = 4
	bar_style.content_margin_top = 0
	bar_style.content_margin_bottom = 0
	bar_style.corner_radius_bottom_left = CORNER_RADIUS
	bar_style.corner_radius_bottom_right = CORNER_RADIUS
	bar.add_theme_stylebox_override("panel", bar_style)
	bar.custom_minimum_size.y = BAR_HEIGHT
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(bar)
	bar.add_child(_name_label(role_name))


func _name_label(role_name: String) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_color_override("default_color", WHITE)
	label.add_theme_font_size_override("normal_font_size", NAME_FONT_SIZE)
	var safe_name := role_name.replace("[", "[lb]")
	if BIG_INITIAL and safe_name.length() > 1:
		label.text = "[center][font_size=%d]%s[/font_size]%s[/center]" % [INITIAL_FONT_SIZE, safe_name.substr(0, 1), safe_name.substr(1)]
	else:
		label.text = "[center]%s[/center]" % safe_name
	return label


func _face_style(color: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(CORNER_RADIUS)
	style.shadow_color = Color(0, 0, 0, 0.22)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 2)
	return style


## The token without its colour (alpha is kept), so a taken role looks switched off rather
## than merely darker.
static func _greyscale(face: Texture2D) -> Texture2D:
	if _grey_tokens.has(face):
		return _grey_tokens[face]
	var image := face.get_image()
	if image == null:
		return face
	image.convert(Image.FORMAT_LA8)
	image.convert(Image.FORMAT_RGBA8)
	var grey := ImageTexture.create_from_image(image)
	_grey_tokens[face] = grey
	return grey
