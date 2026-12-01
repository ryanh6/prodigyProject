class_name Die
extends Resource
## One die: how many faces it has, what each face is worth, and how it looks. The dice roll overlay
## (DiceRollOverlay) rolls whatever Die it is given, and DieView draws one, so a new kind of die is just a new Die:
##
##     Die.d6()                                   # the default: white cube, black pips, worth 1..6
##     Die.numbered(8)                            # a d8: numbers 1..8 on a triangular face
##     var colours := Die.numbered(6)             # a custom die: own labels, values and colours
##     colours.face_labels = PackedStringArray(["R", "G", "B", "R", "G", "B"])
##     colours.face_values = [&"red", &"green", &"blue", &"red", &"green", &"blue"]
##     colours.body_color = Color.BLACK; colours.ink_color = Color.WHITE
##
## Faces are always counted by index, 0 .. sides - 1. `value(face)` is what a face is worth to the game (1..sides
## unless `face_values` says otherwise) and `label(face)` is what it shows. Being a Resource, a custom die can also
## be saved as a .tres and loaded by a game. For a die that draws itself in a way the settings here can't describe,
## extend Die and override `draw_face`.
##
## Who rolls: the game's logic decides the result (`roll(rng)` with the match's seeded RNG, so every peer and a
## replay agree), then the screen shows it with `DiceRollOverlay.roll(face, ...)`. The die itself is only data.

## How a face is marked: pips (dots, like a normal d6; up to 9) or its label (number or text).
enum Marks { LABELS, PIPS }
## The outline of one face. AUTO picks the usual one for `sides` (see `face_shape`).
enum Shape { AUTO, SQUARE, TRIANGLE, KITE, PENTAGON, CIRCLE }

@export_range(2, 100) var sides: int = 6
@export var marks: Marks = Marks.LABELS
@export var shape: Shape = Shape.AUTO
@export var body_color: Color = Color.WHITE
## Pips and labels.
@export var ink_color: Color = Color(0.08, 0.08, 0.08)
@export var edge_color: Color = Color(0.72, 0.72, 0.74)
## What each face shows, by index. Empty (or too short) means its number: "1" .. str(sides).
@export var face_labels: PackedStringArray = PackedStringArray()
## What each face is worth, by index. Empty (or too short) means face + 1.
@export var face_values: Array = []
## A picture for a face, by index (null or missing: draw the pips / label instead).
@export var face_textures: Array[Texture2D] = []


## The default die: a white cube with black pips, worth 1 to 6.
static func d6() -> Die:
	var die := Die.new()
	die.sides = 6
	die.marks = Marks.PIPS
	return die


## A die with `sides` faces numbered 1 .. sides (d4, d8, d10, d12, d20, ...).
static func numbered(face_count: int) -> Die:
	var die := Die.new()
	die.sides = maxi(face_count, 2)
	die.marks = Marks.LABELS
	return die


## Rolls the die: a random face index, 0 .. sides - 1. Pass the match's seeded RNG so the roll is the same on every
## peer and in replays (no RNG: the global one, for things that don't need to agree).
func roll(rng: RandomNumberGenerator = null) -> int:
	if rng == null:
		return randi_range(0, sides - 1)
	return rng.randi_range(0, sides - 1)


## What face `face` is worth to the game.
func value(face: int) -> Variant:
	if face >= 0 and face < face_values.size():
		return face_values[face]
	return face + 1


## What face `face` shows (and what the overlay says it rolled).
func label(face: int) -> String:
	if face >= 0 and face < face_labels.size():
		return face_labels[face]
	return str(face + 1)


## The outline a face is drawn in: the shape you see when the die lies with that face up.
func face_shape() -> Shape:
	if shape != Shape.AUTO:
		return shape
	match sides:
		6:
			return Shape.SQUARE
		4, 8, 20:
			return Shape.TRIANGLE
		10:
			return Shape.KITE
		12:
			return Shape.PENTAGON
	return Shape.CIRCLE


## Draws face `face` filling `rect` of `canvas` (DieView calls this from its _draw). Override for a die that looks
## like nothing the settings above can describe.
func draw_face(canvas: CanvasItem, rect: Rect2, face: int) -> void:
	var inner := draw_body(canvas, rect)
	var texture: Texture2D = face_textures[face] if face >= 0 and face < face_textures.size() else null
	if texture != null:
		canvas.draw_texture_rect(texture, _square_in(inner), false)
	elif marks == Marks.PIPS and sides <= 9 and face + 1 <= 9 and face >= 0:
		draw_pips(canvas, inner, face + 1)
	else:
		draw_label(canvas, inner, label(face))


## Draws the body (outline, fill and edge) and returns the area left for the marks.
func draw_body(canvas: CanvasItem, rect: Rect2) -> Rect2:
	var side := minf(rect.size.x, rect.size.y)
	var edge := maxf(side * 0.035, 1.5)
	var kind := face_shape()
	if kind == Shape.SQUARE:
		var style := StyleBoxFlat.new()
		style.bg_color = body_color
		style.border_color = edge_color
		style.set_border_width_all(int(round(edge)))
		style.set_corner_radius_all(int(side * 0.18))
		style.corner_detail = 10
		style.anti_aliasing = true
		style.draw(canvas.get_canvas_item(), rect)
		return rect.grow(-side * 0.14)
	var points := outline(rect, kind)
	canvas.draw_colored_polygon(points, body_color)
	var closed := points.duplicate()
	closed.append(points[0])
	canvas.draw_polyline(closed, edge_color, edge, true)
	# The biggest square that comfortably fits inside the outline, around its visual centre.
	var middle := _centroid(points)
	var room: float = side * {Shape.TRIANGLE: 0.36, Shape.KITE: 0.42, Shape.PENTAGON: 0.5, Shape.CIRCLE: 0.56}.get(kind, 0.5)
	return Rect2(middle - Vector2(room, room) / 2.0, Vector2(room, room))


## Draws `count` pips (1..9) in the usual dice pattern inside `area`.
func draw_pips(canvas: CanvasItem, area: Rect2, count: int) -> void:
	var square := _square_in(area)
	var radius := square.size.x * 0.115
	var half := square.size / 2.0 - Vector2(radius, radius) * 1.15
	var middle := square.get_center()
	for spot in Die.pip_layout(count):
		canvas.draw_circle(middle + spot * half, radius, ink_color, true, -1.0, true)


## Draws `text` centred in `area`, as big as fits.
func draw_label(canvas: CanvasItem, area: Rect2, text: String) -> void:
	var font := ThemeDB.fallback_font
	var font_size := int(area.size.y * 0.8)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if width > area.size.x and width > 0.0:
		font_size = int(font_size * area.size.x / width)
	var ascent := font.get_ascent(font_size)
	var descent := font.get_descent(font_size)
	var baseline := area.get_center().y + (ascent - descent) / 2.0
	canvas.draw_string(font, Vector2(area.position.x, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x,
		font_size, ink_color)
	# An underline under 6 and 9 so they can't be told apart only by which way up the die is.
	if marks == Marks.LABELS and (text == "6" or text == "9") and sides > 6:
		var line_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var y := baseline + descent * 0.6
		canvas.draw_line(Vector2(area.get_center().x - line_width / 2.0, y), Vector2(area.get_center().x + line_width / 2.0, y),
			ink_color, maxf(font_size * 0.07, 1.5), true)


## Where the pips go for `count` (1..9), each in -1..1 across and down a square (the classic arrangement).
static func pip_layout(count: int) -> Array[Vector2]:
	var tl := Vector2(-1, -1)
	var tr := Vector2(1, -1)
	var ml := Vector2(-1, 0)
	var mr := Vector2(1, 0)
	var bl := Vector2(-1, 1)
	var br := Vector2(1, 1)
	var c := Vector2.ZERO
	var tm := Vector2(0, -1)
	var bm := Vector2(0, 1)
	match count:
		1:
			return [c]
		2:
			return [tl, br]
		3:
			return [tl, c, br]
		4:
			return [tl, tr, bl, br]
		5:
			return [tl, tr, c, bl, br]
		6:
			return [tl, tr, ml, mr, bl, br]
		7:
			return [tl, tr, ml, c, mr, bl, br]
		8:
			return [tl, tm, tr, ml, mr, bl, bm, br]
		9:
			return [tl, tm, tr, ml, c, mr, bl, bm, br]
	return []


## The corners of a face of shape `kind` filling `rect`.
static func outline(rect: Rect2, kind: Shape) -> PackedVector2Array:
	var middle := rect.get_center()
	var r := minf(rect.size.x, rect.size.y) / 2.0
	var points := PackedVector2Array()
	match kind:
		Shape.SQUARE:
			points = PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
		Shape.TRIANGLE:
			# Point up, base at the bottom, nudged down so it sits in the middle of the rect.
			for i in 3:
				var angle := -PI / 2.0 + TAU * i / 3.0
				points.append(middle + Vector2(cos(angle), sin(angle)) * r * 1.12 + Vector2(0, r * 0.2))
		Shape.KITE:
			points = PackedVector2Array([middle + Vector2(0, -r), middle + Vector2(r * 0.82, -r * 0.18),
				middle + Vector2(0, r), middle + Vector2(-r * 0.82, -r * 0.18)])
		Shape.PENTAGON:
			for i in 5:
				var angle := -PI / 2.0 + TAU * i / 5.0
				points.append(middle + Vector2(cos(angle), sin(angle)) * r * 1.02 + Vector2(0, r * 0.05))
		_:
			for i in 40:
				var angle := TAU * i / 40.0
				points.append(middle + Vector2(cos(angle), sin(angle)) * r)
	return points


static func _centroid(points: PackedVector2Array) -> Vector2:
	var total := Vector2.ZERO
	for point in points:
		total += point
	return total / maxf(points.size(), 1)


static func _square_in(area: Rect2) -> Rect2:
	var side := minf(area.size.x, area.size.y)
	return Rect2(area.get_center() - Vector2(side, side) / 2.0, Vector2(side, side))
