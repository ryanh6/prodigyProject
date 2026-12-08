class_name OtrioBoardView
extends Control
## The Otrio board: a white plate on a blue base with the nine spaces (OtrioCellView, built once and reused), always
## square and centred in whatever room it is given. It draws what it is told and reports which space was clicked:
##
##   show_board(cells)                     cells[cell][size] = colour or OtrioBoard.EMPTY (OtrioBoard.cells)
##   set_targets(size, cells, colour)      these spaces take a ring of `size` now (the rest don't); [] for none
##   show_lines(lines, colour)             a stroke in `colour` through each scored line's spaces, that fades, and
##                                         a glow on each of those spaces
##   cell_chosen(cell)                     a target space was clicked

signal cell_chosen(cell: int)

## The plate's margin round the spaces, and its corners, as fractions of the board's side.
const PADDING := 0.055
const CORNER := 0.07
## The blue base showing under the plate (a fraction of the side).
const BASE_DEPTH := 0.028
const LINE_TIME := 1.6
const LINE_WIDTH := 0.05

var cells: Array[OtrioCellView] = []
## The strokes being shown: [{"line": [a, b, c], "colour": Color}], and how strong they are (fading 1 -> 0).
var _strokes: Array = []
var _stroke_alpha: float = 0.0:
	set(value):
		_stroke_alpha = value
		_line_layer.queue_redraw()
var _stroke_tween: Tween
var _line_layer: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for index in OtrioBoard.CELLS:
		var view := OtrioCellView.new()
		view.cell = index
		view.name = "Cell%d" % index
		view.chosen.connect(func(cell: int) -> void: cell_chosen.emit(cell))
		add_child(view)
		cells.append(view)
	_line_layer = Control.new()
	_line_layer.name = "Lines"
	_line_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line_layer.draw.connect(_draw_strokes)
	add_child(_line_layer)
	resized.connect(_layout)


## The plate, square and centred.
func plate_rect() -> Rect2:
	var side := minf(size.x, size.y / (1.0 + BASE_DEPTH))
	return Rect2(Vector2((size.x - side) / 2.0, (size.y - side * (1.0 + BASE_DEPTH)) / 2.0), Vector2(side, side))


func cell_side() -> float:
	return plate_rect().size.x * (1.0 - PADDING * 2.0) / OtrioBoard.SIDE


@warning_ignore("integer_division")
func _layout() -> void:
	var plate := plate_rect()
	var step := cell_side()
	var origin := plate.position + Vector2.ONE * plate.size.x * PADDING
	for index in cells.size():
		var view := cells[index]
		view.position = origin + Vector2(index % OtrioBoard.SIDE, index / OtrioBoard.SIDE) * step
		view.size = Vector2(step, step)
	_line_layer.position = Vector2.ZERO
	_line_layer.size = size
	queue_redraw()


func cell_view(cell: int) -> OtrioCellView:
	return cells[cell]


func show_board(board_cells: Array) -> void:
	for index in cells.size():
		cells[index].show_slots(board_cells[index])


## Marks the last ring put down this round ({} or {"cell", "size"}).
func mark_last(move: Dictionary) -> void:
	for index in cells.size():
		cells[index].set_marked(int(move["size"]) if not move.is_empty() and int(move["cell"]) == index else -1)


func set_targets(ring_size: int, target_cells: Array, colour: int) -> void:
	for index in cells.size():
		cells[index].set_target(ring_size if target_cells.has(index) else -1, colour)


func clear_targets() -> void:
	set_targets(-1, [], -1)


func targets() -> Array:
	var list: Array = []
	for view in cells:
		if view.is_target():
			list.append(view.cell)
	return list


func show_lines(lines: Array, colour: int) -> void:
	var tint := OtrioStyle.ring_color(colour)
	_strokes = []
	for line: Array in lines:
		_strokes.append({"line": line.duplicate(), "colour": tint})
		for cell: int in line:
			cells[cell].flash(colour)
	Motion.stop(_stroke_tween)
	_stroke_alpha = 1.0
	_stroke_tween = Motion.tween(self)
	_stroke_tween.tween_interval(LINE_TIME * 0.4)
	_stroke_tween.tween_property(self, "_stroke_alpha", 0.0, LINE_TIME * 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func is_showing_lines() -> bool:
	return _stroke_alpha > 0.0


func _draw() -> void:
	var plate := plate_rect()
	var radius := plate.size.x * CORNER
	var depth := plate.size.x * BASE_DEPTH
	_rounded(Rect2(plate.position + Vector2(depth * 0.6, depth * 2.2), plate.size), radius, OtrioStyle.BOARD_SHADOW)
	_rounded(Rect2(plate.position + Vector2(0, depth), plate.size), radius, OtrioStyle.BOARD_BASE)
	_rounded(plate, radius, OtrioStyle.BOARD_EDGE)
	_rounded(plate.grow(-2.0), radius - 2.0, OtrioStyle.BOARD_TOP)


func _rounded(rect: Rect2, radius: float, colour: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(int(radius))
	box.anti_aliasing = true
	draw_style_box(box, rect)


func _draw_strokes() -> void:
	if _stroke_alpha <= 0.0:
		return
	var width := plate_rect().size.x * LINE_WIDTH
	for stroke: Dictionary in _strokes:
		var line: Array = stroke["line"]
		var a := cells[int(line[0])].position + cells[int(line[0])].size / 2.0
		var b := cells[int(line[2])].position + cells[int(line[2])].size / 2.0
		var colour: Color = stroke["colour"]
		_line_layer.draw_line(a, b, Color(colour.darkened(0.2), 0.75 * _stroke_alpha), width, true)
		_line_layer.draw_circle(a, width / 2.0, Color(colour.darkened(0.2), 0.75 * _stroke_alpha))
		_line_layer.draw_circle(b, width / 2.0, Color(colour.darkened(0.2), 0.75 * _stroke_alpha))
