class_name PieceView
extends TextureRect
## One piece on screen. Lives in the board's piece layer and follows a Piece
## by id, which is what lets it be tweened from cell to cell.
##
## Pieces are taller than a cell and "pop out" over the cell behind them, so
## clicks are tested against the artwork's visible pixels: clicking a piece's
## head selects that piece, while clicking the see-through area around it
## falls through to the cell underneath.

signal piece_pressed(piece_id: int)
## Emitted when a hop or vanish ends: it finished, was replaced, or the piece left the screen. The
## board waits on this, so a piece removed mid-motion (a rebuilt board) can never leave it waiting.
signal motion_ended

const WHITE_PIECE: Texture2D = preload("res://games/card_chess/assets/whitePiece.png")
const BLACK_PIECE: Texture2D = preload("res://games/card_chess/assets/blackPiece.png")
const MIN_CLICK_ALPHA: float = 0.1
const HIT_IMAGE_SCALE: float = 0.4   # a small copy of the art is plenty for hit tests (~130 px wide for the 320 px art)

static var _hit_images: Dictionary = {}   # Texture2D -> Image

var piece_id: int = -1
var _motion: Tween


func _init() -> void:
	tree_exiting.connect(motion_ended.emit)   # a piece taken off the screen releases anyone waiting on it
	mouse_filter = Control.MOUSE_FILTER_STOP
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED


func setup(new_piece_id: int, owner_id: int, face_left: bool) -> void:
	piece_id = new_piece_id
	texture = WHITE_PIECE if owner_id == 0 else BLACK_PIECE
	flip_h = face_left


func set_piece_height(height: float) -> void:
	var texture_size := texture.get_size()
	size = Vector2(height * texture_size.x / texture_size.y, height)
	pivot_offset = size / 2.0


## Hops to `finish` (a position in the parent): slides there with an arc `hop` pixels high at
## the middle. Await it to wait for the landing.
func hop_to(finish: Vector2, hop: float) -> void:
	var start := position
	stop_motion()
	_motion = Motion.glide(self, func(progress: float) -> void:
		position = start.lerp(finish, progress) + Vector2(0.0, -Motion.hop_arc(progress, hop)),
		Motion.HOP_TIME, Motion.HOP_TRANS)
	await _wait_for_motion()
	if is_instance_valid(self):
		position = finish


## Shrinks and fades away; the piece frees itself at the end. Await it to wait for that.
func vanish() -> void:
	stop_motion()
	_motion = Motion.tween(self).set_parallel(true)
	_motion.tween_property(self, "modulate:a", 0.0, Motion.VANISH_TIME)
	_motion.tween_property(self, "scale", Vector2.ONE * Motion.VANISH_SCALE, Motion.VANISH_TIME)
	await _wait_for_motion()
	if is_instance_valid(self):
		queue_free()


## Cancels a motion in progress (anyone waiting on it is released).
func stop_motion() -> void:
	if _motion != null:
		_motion.kill()
		_motion = null
		motion_ended.emit()


func _wait_for_motion() -> void:
	_motion.finished.connect(motion_ended.emit)
	await motion_ended


func _has_point(point: Vector2) -> bool:
	if size.x < 1.0 or size.y < 1.0:
		return false
	var image := _hit_image()
	if image == null:
		return Rect2(Vector2.ZERO, size).has_point(point)

	var u := point.x / size.x
	var v := point.y / size.y
	if flip_h:
		u = 1.0 - u
	if u < 0.0 or u >= 1.0 or v < 0.0 or v >= 1.0:
		return false
	return image.get_pixel(int(u * image.get_width()), int(v * image.get_height())).a > MIN_CLICK_ALPHA


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		piece_pressed.emit(piece_id)


func _hit_image() -> Image:
	if texture == null:
		return null
	if not _hit_images.has(texture):
		var image := texture.get_image()
		if image != null:
			if image.is_compressed():
				image.decompress()
			image.resize(maxi(int(image.get_width() * HIT_IMAGE_SCALE), 1),
					maxi(int(image.get_height() * HIT_IMAGE_SCALE), 1))
		_hit_images[texture] = image
	return _hit_images[texture]
