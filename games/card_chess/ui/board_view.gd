class_name BoardView
extends Control
## Draws the board. Two layers do two jobs:
##   * CellGrid: clickable cells (a GridContainer, so it resizes with the layout).
##   * PieceLayer: one PieceView per Piece, free to move anywhere. Positions are
##     always derived from the cells' on-screen rectangles, so a different
##     screen layout just works.
##
## It never reads rules. It is told what to show (sync_pieces) or what just
## happened (animate_move, animate_capture).

signal cell_pressed(board_pos: Vector2i)

const CELL_SCENE: PackedScene = preload("res://games/card_chess/scenes/cell_view.tscn")
## The board artwork only exists for this size; other sizes draw plain cells.
const ART_BOARD_SIZE: int = 5
const COLOR_SELECTED := Color(0.0, 1.0, 0.0, 0.45)
const COLOR_LEGAL := Color(0.0, 1.0, 1.0, 0.45)

## How far the playable cells sit inside the artwork, as a fraction of the
## board's size: left, top, right, bottom.
@export var art_margins := Vector4(0.024, 0.02, 0.029, 0.02)
## Piece height as a multiple of one cell's height. Tune to taste.
@export var piece_height_in_cells: float = 1.85
## Where a piece's feet rest inside its cell (0 = top edge, 1 = bottom edge).
@export var piece_foot_ratio: float = 0.97

var board_size: int = 0
var flipped: bool = false
## Portrait boards are turned a quarter so the players face each other
## top-to-bottom instead of left-to-right.
var portrait: bool = false

var _use_art: bool = false
var _cells: Dictionary = {}        # Vector2i board position -> CellView
var _piece_views: Dictionary = {}  # piece id -> PieceView
var _piece_cells: Dictionary = {}  # piece id -> Vector2i (where it logically is)
var _animating: int = 0

@onready var board_texture: TextureRect = %BoardTexture
@onready var cell_grid: GridContainer = %CellGrid
@onready var piece_layer: Control = %PieceLayer


func _ready() -> void:
	resized.connect(_apply_margins)
	# The artwork is rotated about its centre in portrait, so the pivot has to
	# follow its size (it is 0 until the first layout pass).
	board_texture.resized.connect(_center_art_pivot)
	# Fires after the grid has positioned its cells, which is when piece
	# positions can be computed correctly.
	cell_grid.sort_children.connect(_layout_pieces)


# --- Building -----------------------------------------------------------------

## (Re)builds the grid. `flip` shows the board from Player 2's side.
func configure(new_size: int, flip: bool, throne_cells: Array[Vector2i], is_portrait: bool = false) -> void:
	if new_size == board_size and flip == flipped and is_portrait == portrait:
		return

	_clear()
	board_size = new_size
	flipped = flip
	portrait = is_portrait
	_use_art = board_size == ART_BOARD_SIZE
	board_texture.visible = _use_art
	# The artwork is stored for the landscape orientation.
	board_texture.rotation = -PI / 2.0 if portrait else 0.0
	_center_art_pivot()
	cell_grid.columns = board_size
	_apply_margins()

	for screen_y in board_size:
		for screen_x in board_size:
			var cell: CellView = CELL_SCENE.instantiate()
			cell.board_pos = _screen_to_board(Vector2i(screen_x, screen_y))
			cell.name = "Cell_%d_%d" % [screen_x, screen_y]
			cell_grid.add_child(cell)
			cell.set_checker(not _use_art, (cell.board_pos.x + cell.board_pos.y) % 2 == 0)
			cell.set_throne(not _use_art and throne_cells.has(cell.board_pos))
			cell.cell_pressed.connect(cell_pressed.emit)
			_cells[cell.board_pos] = cell


func _clear() -> void:
	for cell in _cells.values():
		cell_grid.remove_child(cell)
		cell.queue_free()
	_cells.clear()

	for view in _piece_views.values():
		view.queue_free()
	_piece_views.clear()
	_piece_cells.clear()
	board_size = 0


## The single place that maps screen rows/columns to board coordinates, so
## flipping the board for Player 2 (or rotating it later) is one edit.
func _screen_to_board(screen_pos: Vector2i) -> Vector2i:
	if portrait:
		if flipped:
			return Vector2i(board_size - 1 - screen_pos.x, board_size - 1 - screen_pos.y)
		return screen_pos
	if flipped:
		return Vector2i(board_size - 1 - screen_pos.y, screen_pos.x)
	return Vector2i(screen_pos.y, board_size - 1 - screen_pos.x)


func _center_art_pivot() -> void:
	board_texture.pivot_offset = board_texture.size / 2.0


func _apply_margins() -> void:
	var margins := art_margins if _use_art else Vector4.ZERO
	cell_grid.offset_left = size.x * margins.x
	cell_grid.offset_top = size.y * margins.y
	cell_grid.offset_right = -size.x * margins.z
	cell_grid.offset_bottom = -size.y * margins.w


# --- Showing state ------------------------------------------------------------

func set_highlights(selected: Vector2i, legal_moves: Array[Vector2i]) -> void:
	for board_pos in _cells:
		var color := Color.TRANSPARENT
		if board_pos == selected:
			color = COLOR_SELECTED
		elif legal_moves.has(board_pos):
			color = COLOR_LEGAL
		_cells[board_pos].set_highlight(color)


## Hard sync: make the piece views match the model exactly, with no animation.
## Call it at the start of a round, after a resync, and after animations finish.
func sync_pieces(board: Board) -> void:
	var alive: Dictionary = {}

	for piece in board.all_pieces():
		alive[piece.id] = true
		var view: PieceView = _piece_views.get(piece.id)
		if view == null:
			view = PieceView.new()
			view.piece_pressed.connect(_on_piece_pressed)
			piece_layer.add_child(view)
			_piece_views[piece.id] = view
		view.setup(piece.id, piece.owner_id, _faces_left(piece.owner_id))
		view.modulate.a = 1.0
		view.scale = Vector2.ONE
		_piece_cells[piece.id] = piece.position

	for piece_id in _piece_views.keys():
		if not alive.has(piece_id):
			_piece_views[piece_id].queue_free()
			_piece_views.erase(piece_id)
			_piece_cells.erase(piece_id)

	_layout_pieces()


## Clicking a piece counts as clicking the cell it stands on.
func _on_piece_pressed(piece_id: int) -> void:
	if _piece_cells.has(piece_id):
		cell_pressed.emit(_piece_cells[piece_id])


## How far (in pixels) the top row's pieces rise above the board, for a board
## drawn `side` pixels wide. The screen leaves that much room above the board.
func piece_overhang(side: float, cells: int) -> float:
	return side / float(cells) * maxf(piece_height_in_cells - piece_foot_ratio, 0.0)


## Pieces face the middle of the board: whoever is on the right looks left.
func _faces_left(owner_id: int) -> bool:
	return (owner_id == 1) != flipped


# --- Animation ----------------------------------------------------------------

## Slides a piece to `to` with a small hop. The piece does the moving (PieceView.hop_to); the board
## keeps track of where it now is. Await it to wait for the finish.
func animate_move(piece_id: int, to: Vector2i) -> void:
	var view: PieceView = _piece_views.get(piece_id)
	if view == null or not _cells.has(to):
		return

	_animating += 1
	view.move_to_front()
	await view.hop_to(_piece_top_left(view, to), _cell_size().y * Motion.HOP_HEIGHT)
	_piece_cells[piece_id] = to
	_animating -= 1
	_sort_piece_depth()


## Shrinks and fades a captured piece, then removes it.
func animate_capture(piece_id: int) -> void:
	var view: PieceView = _piece_views.get(piece_id)
	if view == null:
		return

	_animating += 1
	await view.vanish()
	_piece_views.erase(piece_id)
	_piece_cells.erase(piece_id)
	_animating -= 1


func is_animating() -> bool:
	return _animating > 0


# --- Layout -------------------------------------------------------------------

func _layout_pieces() -> void:
	if _animating > 0 or _cells.is_empty():
		return

	var cell_size := _cell_size()
	if cell_size.x < 1.0:
		return   # the grid hasn't been laid out yet; sort_children will call us again

	for piece_id in _piece_views:
		var view: PieceView = _piece_views[piece_id]
		view.set_piece_height(cell_size.y * piece_height_in_cells)
		view.position = _piece_top_left(view, _piece_cells[piece_id])
	_sort_piece_depth()


func _cell_size() -> Vector2:
	if _cells.is_empty():
		return Vector2.ZERO
	return (_cells.values()[0] as CellView).size


## Where a piece's feet should rest for a given cell, in piece-layer coordinates.
func _foot_position(board_pos: Vector2i) -> Vector2:
	var cell: CellView = _cells[board_pos]
	return cell_grid.position + cell.position \
		+ Vector2(cell.size.x * 0.5, cell.size.y * piece_foot_ratio)


func _piece_top_left(view: PieceView, board_pos: Vector2i) -> Vector2:
	return _foot_position(board_pos) - Vector2(view.size.x * 0.5, view.size.y)


## Pieces lower on the screen are drawn in front of the ones behind them.
func _sort_piece_depth() -> void:
	var ordered: Array = _piece_views.values()
	ordered.sort_custom(func(a: PieceView, b: PieceView) -> bool: return a.position.y < b.position.y)
	for index in ordered.size():
		piece_layer.move_child(ordered[index], index)
