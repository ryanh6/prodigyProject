@tool
class_name PageFrame
extends Control
## The gold margin border drawn over a screen's background (assets/shared/frame/page_frame.png).
##
## The backgrounds and the border are separate pictures: the background covers the screen (cropped, never
## stretched) and this border is fitted to the screen on its own, so it is always whole, at any window shape,
## instead of being cropped away with the picture on a narrow or wide window.
##
## The border is drawn at one uniform scale (the picture's size fitted inside the control), and only plain
## stretches of line are lengthened to fill the rest: two columns across the width and two rows down the height
## (STRETCH_COLUMNS / STRETCH_ROWS, in picture pixels). The corner pieces, the diamonds and the dots keep their
## shape. FrameLayout.inner_rect gives the area inside the lines, for laying a page out within it.
##
## Put it over the background and under everything else, full rect, ignoring the mouse.

const TEXTURE: Texture2D = preload("res://assets/shared/frame/page_frame.png")

## The picture's size, and where its lines run (picture pixels): left and right line x, top and bottom line y.
const SOURCE_SIZE := Vector2(1672, 941)
const LINE_LEFT := 50.0
const LINE_RIGHT := 1621.0
const LINE_TOP := 35.0
const LINE_BOTTOM := 898.0

## Stretches of the picture that hold nothing but straight line (or nothing at all), so they may be drawn longer
## than they are. Each is [start, end) in picture pixels; the parts between them are drawn at the uniform scale.
const STRETCH_COLUMNS: Array[Vector2] = [Vector2(260, 700), Vector2(972, 1412)]
const STRETCH_ROWS: Array[Vector2] = [Vector2(150, 300), Vector2(520, 740)]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var columns := _spans(STRETCH_COLUMNS, SOURCE_SIZE.x, size.x, scale_for(size))
	var rows := _spans(STRETCH_ROWS, SOURCE_SIZE.y, size.y, scale_for(size))
	for row in rows:
		for column in columns:
			var source := Rect2(column[0], row[0], column[1], row[1])
			var target := Rect2(column[2], row[2], column[3], row[3])
			if target.size.x > 0.0 and target.size.y > 0.0:
				draw_texture_rect_region(TEXTURE, target, source)


## The uniform scale the border's corners and ornaments are drawn at on a screen of `screen_size`.
static func scale_for(screen_size: Vector2) -> float:
	return maxf(minf(screen_size.x / SOURCE_SIZE.x, screen_size.y / SOURCE_SIZE.y), 0.0)


## The rectangle the border's lines run along on a screen of `screen_size`.
static func line_rect(screen_size: Vector2) -> Rect2:
	var k := scale_for(screen_size)
	var top_left := Vector2(LINE_LEFT, LINE_TOP) * k
	var bottom_right := screen_size - (SOURCE_SIZE - Vector2(LINE_RIGHT, LINE_BOTTOM)) * k
	return Rect2(top_left, bottom_right - top_left)


## Splits one axis into pieces: [source start, source length, target start, target length] each. Fixed pieces are
## scaled by `k`; the stretch pieces share what is left over equally (never less than their own scaled length,
## because `k` fits the whole picture inside).
static func _spans(stretches: Array[Vector2], source_length: float, target_length: float, k: float) -> Array:
	var stretch_total := 0.0
	for stretch in stretches:
		stretch_total += stretch.y - stretch.x
	var fixed_target := (source_length - stretch_total) * k
	var extra := maxf(target_length - fixed_target, 0.0)
	var pieces: Array = []
	var cursor := 0.0
	var at := 0.0
	for stretch in stretches:
		var fixed := stretch.x - cursor
		pieces.append([cursor, fixed, at, fixed * k])
		at += fixed * k
		var share := extra * (stretch.y - stretch.x) / stretch_total
		pieces.append([stretch.x, stretch.y - stretch.x, at, share])
		at += share
		cursor = stretch.y
	pieces.append([cursor, source_length - cursor, at, (source_length - cursor) * k])
	return pieces
