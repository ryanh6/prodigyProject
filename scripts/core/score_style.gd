class_name ScoreStyle
extends RefCounted
## THE look of a player's score, the same in every game and on the round summary: the number and a small
## subscript "pts" after it, no box or chip, in a heavy blackletter-flavoured face (Texturina Score: Texturina at
## its heaviest weight, made by tools/make_score_font.py, with its lining figures), tracked tight, that goes with
## the gothic numerals on the cubes and cards, ringed by a faint white halo so it reads over a portrait as well as
## over the parchment. The ink is a gradient, black at the top-left to the player's colour (their animal's colour,
## PlayerInfo.icon_color) at the bottom-right, across number and "pts".
##
## Two mirror-image layouts, both sitting on the portrait's bottom edge (the number's baseline on it):
##
##   on the right (the usual one)                 on the left (the right-hand player of a 1v1)
##       +-----------+                                      +-----------+
##       |           |                                      |           |
##       | portrait  |                                      | portrait  |
##       |          7pts                                   7pts         |
##       +---------+                                      +-----------+
##       | portrait  |                                      | portrait  |
##       |         17pts                                  17pts         |
##       +-----------+                                      +-----------+
##
## The ones digit is centred in a fixed column (a digit wide) on the portrait's bottom corner: on the right the
## column reaches OVERLAP over the portrait's right edge, on the left it reaches OVERLAP over the left edge. So the
## ones digits of "7", "17" and "21" line up exactly. Tens, hundreds and a minus sign go to its LEFT at the face's
## own tight spacing (TRACKING_RATIO), and "pts" follows the ones digit: on the right it hangs off the portrait, on
## the left it sits over it. "pts" is tucked in a little where the last digit leaves room along the bottom
## (BOTTOM_SPACE, at most MAX_TUCK_RATIO: just under the 7's arm).
##
## Everything is a share of the portrait's side, so a roster seat, Heavy 13's big turn portrait and the round
## summary's icons all look like the same thing at different sizes. The score lives in a "holder" (an empty
## PanelContainer that something can fly into, made by `make_holder`) that is a child of the portrait, so it lifts,
## fades and scales with it:
##
##   ScoreStyle.make_holder(side)               the holder: a "Number" label and a smaller "Unit" ("pts") after it
##   ScoreStyle.place(holder, side)             anchor it on the portrait's bottom-right corner
##   ScoreStyle.place(holder, side, true)       ...or, mirrored, on its bottom-left corner
##   ScoreStyle.show_value(holder, value)       change the number (and put it back in place)
##   ScoreStyle.set_tint(holder, colour)        the gradient's end colour (by default: the portrait's animal)
##
## Setting a holder's number label's text directly is fine too, as long as `place` is called after it.

const FONT: FontFile = preload("res://assets/shared/fonts/TexturinaScore.ttf")
const GRADIENT_SHADER: Shader = preload("res://assets/shared/shaders/score_gradient.gdshader")

## Font size, as a share of the portrait's side (82 px portrait -> 46 px number).
const SIZE_RATIO := 0.56
## The "pts" after the number, as a share of the number's size.
const UNIT_RATIO := 0.42
const UNIT_TEXT := "pts"
## Space between the number and "pts", as a share of the number's size.
const UNIT_GAP_RATIO := 0.03
## Per digit: the empty space between its ink and the end of its advance, along the bottom (from the baseline up
## to "pts"' height, 0.24 of the font size), as a share of the font size. Measured from TexturinaScore.ttf.
const BOTTOM_SPACE := {"0": 0.059, "1": 0.037, "2": 0.009, "3": 0.058, "4": 0.021, "5": 0.037, "6": 0.049,
		"7": 0.186, "8": 0.054, "9": 0.071}
## "pts" tucks into that space by at most this much (a share of the number's size), so it only just slips under
## the 7's arm.
const MAX_TUCK_RATIO := 0.05
## Per digit: the middle of its ink, from the start of its advance, as a share of the font size (the ones digit is
## centred on its column by this). Measured from TexturinaScore.ttf.
const INK_CENTRE := {"0": 0.327, "1": 0.218, "2": 0.266, "3": 0.271, "4": 0.292, "5": 0.249, "6": 0.292,
		"7": 0.253, "8": 0.283, "9": 0.285}
## How far "pts" drops below the number's baseline, as a share of the number's size (0: they share a baseline,
## the "p"'s tail hanging below it).
const UNIT_DROP_RATIO := 0.0
## How far the ones digit's column reaches over the portrait's edge, as a share of the portrait's side.
const OVERLAP_RATIO := 0.14
## Letter spacing, as a share of the font size (negative: tighter than the face's own, so "17" reads as one
## number). Applies to "pts" too.
const TRACKING_RATIO := -0.05
## The faint white halo around number and "pts": its width as a share of the font size, and its colour.
const HALO_RATIO := 0.07
const HALO_COLOR := Color(1, 1, 1, 0.6)
## The face's metrics, as a share of the font size: the digits' height.
const DIGIT_HEIGHT := 0.705
const DIGITS := "0123456789"

## Where the gradient starts (top-left), and where it starts on a dark table (PlayerPanel.set_on_table).
const INK := Color(0.0, 0.0, 0.0, 1)
const TABLE_INK := Color("#f4e8c9")
## The halo on a dark table: a faint dark ring instead of a white one.
const TABLE_HALO_COLOR := Color(0, 0, 0, 0.55)
## The gradient's end when nobody has said whose score it is and the portrait doesn't tell.
const DEFAULT_TINT := Color(0.17, 0.1, 0.05, 1)

## The label's outline is drawn in this colour and the shader swaps in the halo's colour: it tells the outline
## from the letters by its missing green (the letters are drawn white).
const _HALO_MARK := Color(1, 0, 1)

static var _fonts: Dictionary = {}   # font size -> FontVariation (the tracking is in pixels, so one per size)


## The score face at `size` (its letter spacing depends on the size), with lining figures (Texturina's default
## figures are old-style: 3, 4, 5, 7 and 9 drop below the line). Each is built straight on the font file: a
## FontVariation on top of another one loses the letter spacing.
static func font(size: int) -> FontVariation:
	if _fonts.has(size):
		return _fonts[size]
	var sized := FontVariation.new()
	sized.base_font = FONT
	sized.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("lnum"): 1}
	sized.spacing_glyph = roundi(size * TRACKING_RATIO)
	_fonts[size] = sized
	return sized


## The number's size for a portrait `side` pixels wide.
static func font_size(side: float) -> int:
	return maxi(8, roundi(side * SIZE_RATIO))


## The number's face for a portrait `side` pixels wide.
static func number_font(side: float) -> FontVariation:
	return font(font_size(side))


## How far the score reaches over a portrait `side` pixels wide.
static func overlap(side: float) -> float:
	return roundf(side * OVERLAP_RATIO)


## The size of the "pts" after a number on a portrait `side` pixels wide.
static func unit_size(side: float) -> int:
	return maxi(6, roundi(font_size(side) * UNIT_RATIO))


## The gap between the number and "pts" (its ink).
static func unit_gap(side: float) -> float:
	return roundf(font_size(side) * UNIT_GAP_RATIO)


## Where "pts" starts after the end of a number `text`, for a portrait `side` pixels wide: the gap, less a little
## tuck into the room the last digit leaves along the bottom. May be negative.
static func unit_offset(text: String, side: float) -> float:
	var space: float = BOTTOM_SPACE.get(text.right(1), 0.0)
	return roundf(font_size(side) * (UNIT_GAP_RATIO - minf(space, MAX_TUCK_RATIO)))


## The number's baseline, from the top of its label.
static func ascent(side: float) -> float:
	return number_font(side).get_ascent(font_size(side))


## Room to keep free beside a portrait for a two-digit score ("88pts") hanging off its edge. On the right the
## ones digit and "pts" hang off it (the tens digit sits over the portrait); on the left (`on_left`) the ones and
## tens digits do ("pts" sits over the portrait).
static func hang_room(side: float, on_left: bool = false) -> float:
	if on_left:
		return ceilf(text_width("88", side) - overlap(side))
	return ceilf(digit_column(side) + unit_width(side) - overlap(side))


## How wide `text` is in the score's number face for a portrait `side` pixels wide.
static func text_width(text: String, side: float) -> float:
	var size := font_size(side)
	return font(size).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## The width of the ones digit's column: the widest digit's.
static func digit_column(side: float) -> float:
	var widest := 0.0
	for digit in DIGITS:
		widest = maxf(widest, text_width(digit, side))
	return widest


## The middle of the ones (last) digit's ink in `text`, from the start of the text, for a portrait `side` wide.
static func ones_centre(text: String, side: float) -> float:
	if text.is_empty():
		return 0.0
	var last := text.right(1)
	var start := text_width(text, side) - text_width(last, side)
	return start + font_size(side) * float(INK_CENTRE.get(last, 0.0))


## How wide the "pts" after the number is, its gap included (before any tuck).
static func unit_width(side: float) -> float:
	var small := unit_size(side)
	return font(small).get_string_size(UNIT_TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x + unit_gap(side)


## The middle of the ones digit's column (in the usual layout, on the right), in portrait sizes from the portrait's top-left
## corner (a cube flying "into the score" aims here). Independent of the portrait's size, since everything scales.
static func number_centre() -> Vector2:
	var side := 100.0
	var cap := font_size(side) * DIGIT_HEIGHT
	return Vector2(side - overlap(side) + digit_column(side) / 2.0, side - cap / 2.0) / side


## Gives `label` (a holder's "Number") the score look for a portrait `side` pixels wide, and the holder's "pts"
## too.
static func style_label(label: Label, side: float, on_table: bool = false) -> void:
	_style_text(label, font_size(side), on_table)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.set_meta(&"score_side", side)
	label.set_meta(&"score_on_table", on_table)
	var unit := unit_label(label)
	if unit != null:
		_style_text(unit, unit_size(side), on_table)
	_fit_unit(label)
	_paint(label)


static func _style_text(label: Label, size: int, on_table: bool) -> void:
	label.add_theme_font_override("font", font(size))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color.WHITE)   # the gradient (see `_paint`) is the ink
	label.add_theme_color_override("font_outline_color", Color(_HALO_MARK, (TABLE_HALO_COLOR if on_table else HALO_COLOR).a))
	label.add_theme_constant_override("outline_size", maxi(1, roundi(size * HALO_RATIO)))
	label.add_theme_constant_override("line_spacing", 0)
	label.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not label.material is ShaderMaterial:
		var material := ShaderMaterial.new()
		material.shader = GRADIENT_SHADER
		label.material = material


## Puts "pts" straight after the number (`unit_offset`: the row's separation, which may be negative), as a
## subscript: its baseline on the number's baseline (lowered by UNIT_DROP_RATIO).
static func _fit_unit(number: Label) -> void:
	var unit := unit_label(number)
	if unit == null or not number.has_meta(&"score_side"):
		return
	var side: float = number.get_meta(&"score_side")
	var small := unit_size(side)
	var box := StyleBoxEmpty.new()
	box.content_margin_top = roundf(ascent(side) - font(small).get_ascent(small) + font_size(side) * UNIT_DROP_RATIO)
	unit.add_theme_stylebox_override("normal", box)
	number.get_parent().add_theme_constant_override("separation", roundi(unit_offset(number.text, side)))


## The "pts" that goes with a holder's number label (null for a bare label).
static func unit_label(number: Label) -> Label:
	var row := number.get_parent()
	return row.get_node_or_null("Unit") as Label if row != null else null


## The number label inside a holder.
static func number_label(holder: Control) -> Label:
	return holder.find_child("Number", true, false) as Label


## Shows `value` in `holder` and puts it back in place (more digits, or a minus sign, change where the text starts).
static func show_value(holder: Control, value: int) -> void:
	number_label(holder).text = str(value)
	if holder.has_meta(&"score_side"):
		place(holder, holder.get_meta(&"score_side"), holder.get_meta(&"score_on_left"))


## The gradient's end colour for this holder's score, from now on (instead of the portrait's animal colour).
static func set_tint(holder: Control, colour: Color) -> void:
	holder.set_meta(&"score_tint", colour)
	var number := number_label(holder)
	if number != null:
		_paint(number)


## The colour the gradient ends in: one set with `set_tint`, else the colour of the animal on the portrait the
## holder sits on (its nearest TextureRect ancestor), else DEFAULT_TINT.
static func tint_of(holder: Control) -> Color:
	if holder == null:
		return DEFAULT_TINT
	if holder.has_meta(&"score_tint"):
		return holder.get_meta(&"score_tint")
	var node := holder.get_parent()
	for _step in 4:
		if node == null:
			break
		if node is TextureRect and (node as TextureRect).texture != null:
			var colour := PlayerInfo.icon_color((node as TextureRect).texture)
			return colour if colour.a > 0.0 else DEFAULT_TINT
		node = node.get_parent()
	return DEFAULT_TINT


## The holder a number label sits in.
static func _holder_of(number: Label) -> Control:
	var row := number.get_parent()
	return row.get_parent() as Control if row != null else null


## Lays the gradient over the number and its "pts", both labels sharing it: from the top-left of the digits to
## the bottom-right of the whole score, at the bottom of the "pts" letters (so the subscript "pts" lands at the
## tint end and the number still runs the whole way from dark to tint).
static func _paint(number: Label) -> void:
	if not number.has_meta(&"score_side"):
		return
	var side: float = number.get_meta(&"score_side")
	var on_table: bool = number.get_meta(&"score_on_table", false)
	var size := font_size(side)
	var top := ascent(side) - size * DIGIT_HEIGHT
	var bottom := ascent(side) + size * UNIT_DROP_RATIO
	var number_width := number.get_combined_minimum_size().x
	var unit := unit_label(number)
	var width := number_width
	var unit_left := number_width
	if unit != null:
		unit_left += unit_offset(number.text, side)
		width = unit_left + unit.get_combined_minimum_size().x
	var from := Vector2(0.0, top)
	var to := Vector2(maxf(width, 1.0), bottom)
	var tint := tint_of(_holder_of(number))
	var dark := TABLE_INK if on_table else INK
	var halo := TABLE_HALO_COLOR if on_table else HALO_COLOR
	_set_gradient(number, Vector2.ZERO, from, to, dark, tint, halo)
	if unit != null:
		_set_gradient(unit, Vector2(unit_left, 0.0), from, to, dark, tint, halo)


static func _set_gradient(label: Label, offset: Vector2, from: Vector2, to: Vector2, dark: Color, tint: Color, halo: Color) -> void:
	var material := label.material as ShaderMaterial
	if material == null:
		return
	material.set_shader_parameter(&"offset", offset)
	material.set_shader_parameter(&"from", from)
	material.set_shader_parameter(&"to", to)
	material.set_shader_parameter(&"dark", dark)
	material.set_shader_parameter(&"tint", tint)
	material.set_shader_parameter(&"halo", halo)


## Anchors `holder` (a child of the portrait) so the number's baseline sits on the portrait's bottom edge and its
## ones digit is centred on a fixed column a digit wide: on the right that column reaches `overlap` over the
## portrait's right edge; `on_left`, it reaches `overlap` over the portrait's left edge. Tens, hundreds and a minus
## sign go to its left; "pts" follows it.
static func place(holder: Control, side: float, on_left: bool = false) -> void:
	holder.set_meta(&"score_side", side)
	holder.set_meta(&"score_on_left", on_left)
	# A holder can be lifted clear of something drawn over the portrait's bottom edge (Cutline's hands, see
	# PlayerPanel.set_score_raise): it stays on the same corner, just this many pixels higher.
	var top := -ascent(side) - float(holder.get_meta(&"score_raise", 0.0))
	var number := number_label(holder)
	var centre := 0.0   # the ones digit's middle, from the start of the number
	if number != null:
		_fit_unit(number)
		centre = ones_centre(number.text, side)
	var column := digit_column(side)
	var column_middle: float   # from the anchor (the portrait's right or left edge)
	if on_left:
		column_middle = overlap(side) - column / 2.0
	else:
		column_middle = column / 2.0 - overlap(side)
	var start := roundf(column_middle - centre)
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.anchor_left = 0.0 if on_left else 1.0
	holder.anchor_right = holder.anchor_left
	holder.grow_vertical = Control.GROW_DIRECTION_END
	holder.grow_horizontal = Control.GROW_DIRECTION_END
	holder.offset_top = top
	holder.offset_bottom = top
	holder.offset_left = start
	holder.offset_right = start
	if number != null:
		# Lay the number and "pts" out now, not next frame: a label keeps its old, wider size until its row
		# re-sorts, which would put "pts" in the wrong place (and throw the gradient off) after "10" becomes "7".
		number.reset_size()
		var row := number.get_parent() as Container
		if row != null:
			row.reset_size()
			row.notification(Container.NOTIFICATION_SORT_CHILDREN)
	holder.reset_size()
	holder.offset_right = start + holder.size.x
	holder.offset_bottom = top + holder.size.y
	if number != null:
		_paint(number)


## A holder with nothing drawn behind the score: an empty PanelContainer around the number and its "pts". It
## draws in the portrait's layer, so a hand tucked over the portrait's bottom edge covers a little of it.
static func make_holder(side: float, on_table: bool = false) -> PanelContainer:
	var holder := PanelContainer.new()
	holder.name = "Score"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	holder.add_child(row)
	var label := Label.new()
	label.name = "Number"
	label.text = "0"
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(label)
	var unit := Label.new()
	unit.name = "Unit"
	unit.text = UNIT_TEXT
	unit.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(unit)
	style_label(label, side, on_table)
	return holder
