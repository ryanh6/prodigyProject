class_name EquationBlock
extends GameBlock
## One Equation Tower block (a GameBlock, so it sizes, drops, flips, flies and pops like every block in the project).
## Long and flat like a brick: low-poly art in its kind's colour (assets/blocks/block_<kind>.png: purple number, red
## plus, green minus, blue times) with what it says spelled out on its front face in faceted white glyphs
## (assets/glyphs/glyph_<char>.png: "7", "+3", "−5", "×2"). A character with no glyph art (a 4, 6, 8 or 9 from the
## "new numbers" option) is printed in the score face instead, in white. With the art missing, the old drawn brick
## (`_draw_fallback`) stands in.
##
## `value` is the block id (EquationTowerSolver); the label comes from the round's numbers, so the screen passes it in
## (`show_piece`). Two marks on top of the block, both drawn here: `hovered` (a thin white outline: "this and everything
## above it would go") and `chosen` (the gold outline: picked up, waiting for a stand or a flip).

## Width / height of a block: that of the art, trimmed to its edges.
const ASPECT := 3.37
const ART_DIR := "res://games/equation_tower/assets/"
const KIND_ART: Array[String] = ["number", "add", "sub", "mul"]   # by EquationTowerSolver.Kind
const GLYPH_NAMES := {"+": "plus", "−": "minus", "-": "minus", "×": "times", "x": "times"}
## Where the front face is in the art (the rest is the lit top and the shaded right side), as fractions of the art.
const FACE := Rect2(0.0, 0.207, 0.927, 0.793)
## Glyph heights as fractions of the front face: digits, then the + and × signs; the gap between glyphs; the shadow.
const DIGIT_H := 0.74
const SIGN_H := 0.5
const MINUS_W := 0.62   # the minus is set by width (it is a long thin bar), as a fraction of the face height
const GLYPH_GAP := 0.04
const SHADOW := Color(0, 0, 0, 0.35)
const SHADOW_OFFSET := 0.03
const CORNER := 0.12   # of the height
const BEVEL_TOP := 0.2
const BEVEL_BOTTOM := 0.16
const TEXT_RATIO := 0.66
const OUTLINE := Color(0, 0, 0, 0.55)

## What is printed on the block.
var label_text: String = "":
	set(new_text):
		label_text = new_text
		queue_redraw()
var hovered: bool = false:
	set(on):
		hovered = on
		queue_redraw()
var chosen: bool = false:
	set(on):
		chosen = on
		queue_redraw()


func _init() -> void:
	super()
	aspect = ASPECT
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func size_for_height(height: float) -> Vector2:
	return GameBlock.size_for(height, ASPECT)


## Which block this is (`id`) and what it says (`text`, EquationTowerSolver.label).
func show_piece(id: int, text: String) -> void:
	show_block(id)
	label_text = text


func kind() -> int:
	return EquationTowerSolver.kind_of(value) if value >= 0 else EquationTowerSolver.Kind.NUMBER


func make_ghost(host: Node) -> GameBlock:
	var ghost := super(host) as EquationBlock
	ghost.label_text = label_text
	return ghost


func _new_ghost() -> GameBlock:
	return EquationBlock.new()


func _texture_for(block_value: int) -> Texture2D:
	var id := block_value if block_value >= 0 else 0
	return GameBlock.cached_art("%sblocks/block_%s.png" % [ART_DIR, KIND_ART[EquationTowerSolver.kind_of(id)]])


static func glyph_art(character: String) -> Texture2D:
	return GameBlock.cached_art("%sglyphs/glyph_%s.png" % [ART_DIR, GLYPH_NAMES.get(character, character)])


## The label in glyph art, centred on the front face (the art itself is drawn by GameBlock before this).
func _draw_label(rect: Rect2) -> void:
	if label_text == "":
		return
	var face := Rect2(rect.position + rect.size * FACE.position, rect.size * FACE.size)
	var gap := face.size.y * GLYPH_GAP
	var pieces: Array = []   # [texture or the character, size]
	var width := 0.0
	var font := ScoreStyle.FONT
	var font_size := maxi(int(face.size.y * DIGIT_H * 1.1), 8)
	for character in label_text:
		var art := glyph_art(character)
		var piece_size: Vector2
		if art == null:
			piece_size = font.get_string_size(character, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			piece_size.y = face.size.y * DIGIT_H
		elif GLYPH_NAMES.get(character, "") == "minus":
			var w := face.size.y * MINUS_W
			piece_size = Vector2(w, w * art.get_height() / art.get_width())
		else:
			var h := face.size.y * (SIGN_H if GLYPH_NAMES.has(character) else DIGIT_H)
			piece_size = Vector2(h * art.get_width() / art.get_height(), h)
		pieces.append([art if art != null else character, piece_size])
		width += piece_size.x
	width += gap * (pieces.size() - 1)
	var x := face.get_center().x - width / 2.0
	var shadow := Vector2.ONE * face.size.y * SHADOW_OFFSET
	for piece in pieces:
		var piece_size: Vector2 = piece[1]
		var at := Vector2(x, face.get_center().y - piece_size.y / 2.0)
		if piece[0] is Texture2D:
			draw_texture_rect(piece[0], Rect2(at + shadow, piece_size), false, SHADOW)
			draw_texture_rect(piece[0], Rect2(at, piece_size), false)
		else:
			var baseline := Vector2(x, face.get_center().y + font_size * 0.36)
			draw_string_outline(font, baseline, piece[0], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
				maxi(roundi(font_size * 0.12), 2), OUTLINE)
			draw_string(font, baseline, piece[0], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
		x += piece_size.x + gap


## The brick: a rounded face with a lit top edge and a shaded bottom edge, and the label in the middle.
func _draw_fallback(rect: Rect2) -> void:
	var face: Color = EquationTowerStyle.BLOCK_COLORS[kind()]
	var radius := maxi(roundi(rect.size.y * CORNER), 2)
	var body := StyleBoxFlat.new()
	body.bg_color = face
	body.border_color = face.darkened(0.45)
	body.set_border_width_all(maxi(roundi(rect.size.y * 0.04), 1))
	body.set_corner_radius_all(radius)
	draw_style_box(body, rect)
	var inset := maxf(rect.size.y * 0.06, 1.5)
	var top := Rect2(rect.position + Vector2(inset, inset), Vector2(rect.size.x - inset * 2.0, rect.size.y * BEVEL_TOP))
	draw_rect(top, face.lightened(0.28))
	var low_h := rect.size.y * BEVEL_BOTTOM
	draw_rect(Rect2(rect.position.x + inset, rect.end.y - inset - low_h, rect.size.x - inset * 2.0, low_h), face.darkened(0.22))
	if label_text == "":
		return
	var font := ScoreStyle.FONT
	var font_size := maxi(int(rect.size.y * TEXT_RATIO), 8)
	var ink: Color = EquationTowerStyle.BLOCK_INK[kind()]
	var baseline := rect.position.y + rect.size.y / 2.0 + font_size * 0.36
	var origin := Vector2(rect.position.x, baseline)
	if ink.get_luminance() > 0.5:
		draw_string_outline(font, origin, label_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size,
			maxi(roundi(font_size * 0.16), 2), OUTLINE)
	draw_string(font, origin, label_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, ink)


func _draw_extra(rect: Rect2) -> void:
	if _texture_for(value) != null:
		_draw_label(rect)
	if not chosen and not hovered:
		return
	var mark := StyleBoxFlat.new()
	mark.draw_center = false
	mark.border_color = EquationTowerStyle.GOLD if chosen else Color(1, 1, 1, 0.9)
	mark.set_border_width_all(3 if chosen else 2)
	mark.set_corner_radius_all(maxi(roundi(rect.size.y * CORNER), 2) + 2)
	mark.expand_margin_left = 2
	mark.expand_margin_right = 2
	mark.expand_margin_top = 2
	mark.expand_margin_bottom = 2
	draw_style_box(mark, rect)
