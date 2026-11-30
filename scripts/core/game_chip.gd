class_name GameChip
extends Control
## THE chip. Every token a player holds and spends (Heavy 13's coins, HeavyLoadCoin) is a GameChip or a subclass of
## one, the way every card is a PlayingCard, every tile a GameTile and every block a GameBlock. So a chip looks,
## sizes and moves the same everywhere:
##
##   shape     a chip is `aspect` wide for its height (a game sets its art's shape once, in `_init`); its size is
##             given as a height (`chip_height`). The outline shape is the game's (`_outline_points`; a circle by
##             default)
##   kind      `kind`: which chip it is (its art comes from `_texture_for`). `HIDDEN` is the face-down chip that
##             stands in for a pick nobody may see yet
##   hover     a clickable chip swells a little under the mouse (Motion.CHIP_HOVER_*) and shows the hand cursor
##   selected  `selected = true`: the gold outline just outside its shape
##   enabled   `enabled = false`: faded, and it can't be clicked (a spent chip)
##   pickable  `set_pickable(true)`: clickable, with the slow white pulse a pickable player, card or tile has
##   flip      `flip_to(kind)`, `flip(change)`: squash to the edge, change, open (Motion.CHIP_FLIP_TIME)
##   travel    `make_ghost(host)` + `GameChip.fly_ghosts(host, moves)` (Motion.TRAVEL_*), or carry one in a
##             FlyingIcon when the end points move
##   landing   `pop()` (Motion.pop)
##
## A chip is drawn, not built from children, so `GameChip.new()` works without a scene. A subclass says where its art
## is (`_texture_for`), what shape it is (`_outline_points`) and what colour to draw when the art is missing
## (`_fallback_colour`), and draws anything extra in `_draw_extra`. Emits `pressed` (intent only).

signal pressed

## The kind of the face-down chip (a locked pick nobody may see yet).
const HIDDEN := "hidden"
## Width / height of a chip when a game doesn't say.
const DEFAULT_ASPECT := 1.0
## The selected outline (the same gold as a selected card).
const SELECTED_COLOR := PlayingCard.SELECTED_COLOR
## A spent (disabled) chip.
const DISABLED := Color(1, 1, 1, 0.3)
## Drawn chips (no art for that kind): the rim, and the fill of a hidden chip.
const RIM := Color(0.95, 0.75, 0.2)
const HIDDEN_FILL := Color(0.2, 0.2, 0.22)
const DEFAULT_FILL := Color(0.5, 0.3, 0.7)
## How white a pickable chip gets at the top of its pulse.
const PULSE_PEAK := 0.35

static var _art_cache: Dictionary = {}   # path -> Texture2D, null when missing

## The chip's height; its width follows from `aspect`.
@export var chip_height: float = 64.0:
	set(new_height):
		chip_height = new_height
		custom_minimum_size = size_for(new_height, aspect)
## True: the chip takes clicks (and swells under the mouse).
@export var clickable: bool = false:
	set(on):
		clickable = on
		mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_ARROW
@export var kind: String = "":
	set(new_kind):
		kind = new_kind
		queue_redraw()
var selected: bool = false:
	set(on):
		selected = on
		queue_redraw()
var enabled: bool = true:
	set(on):
		enabled = on
		if not enabled:
			_swell(false)
		queue_redraw()
## Width / height of this chip. Set it in a subclass's `_init` to the shape of the game's art.
var aspect: float = DEFAULT_ASPECT
## 1 = open, 0 = edge on. Animated by `flip`.
var flip_squash: float = 1.0:
	set(new_squash):
		flip_squash = new_squash
		queue_redraw()

var _swell_tween: Tween
var _flip_tween: Tween
var _pickable: bool = false
var _flash: ShaderMaterial
var _pulse: Tween


## A subclass's `_init` calls `super()` first, then sets its `aspect`. A chip ignores the mouse until it is
## `clickable`.
func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Size of a chip `height` tall, `chip_aspect` wide for its height.
static func size_for(height: float, chip_aspect: float = DEFAULT_ASPECT) -> Vector2:
	return Vector2(roundf(height * chip_aspect), height)


## A picture loaded once and shared by every chip (null if the file is missing or not imported yet).
static func cached_art(path: String) -> Texture2D:
	if not _art_cache.has(path):
		_art_cache[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _art_cache[path]


## A circle's outline inside `rect`, grown by `grow` pixels all round (closed: the last point repeats the first).
static func circle_points(rect: Rect2, grow: float = 0.0, segments: int = 40) -> PackedVector2Array:
	var box := rect.grow(grow)
	var points := PackedVector2Array()
	for i in segments + 1:
		var angle := TAU * float(i) / float(segments)
		points.append(box.get_center() + Vector2(cos(angle) * box.size.x, sin(angle) * box.size.y) / 2.0)
	return points


func _ready() -> void:
	resized.connect(func() -> void: pivot_offset = size / 2.0)
	mouse_entered.connect(func() -> void: _swell(true))
	mouse_exited.connect(func() -> void: _swell(false))
	pivot_offset = size / 2.0


func is_hidden() -> bool:
	return kind == HIDDEN


## The picture for a kind. A subclass returns its art (`cached_art`); null draws a plain chip in `_fallback_colour`.
func _texture_for(_chip_kind: String) -> Texture2D:
	return null


## The chip's outline inside `rect`, grown by `grow` pixels, closed. A subclass returns its own shape (Heavy 13's
## hexagon). Used for the selected outline and the drawn fallback.
func _outline_points(rect: Rect2, grow: float = 0.0) -> PackedVector2Array:
	return circle_points(rect, grow)


## The fill of a drawn chip of `chip_kind` (while its art is missing).
func _fallback_colour(chip_kind: String) -> Color:
	return HIDDEN_FILL if chip_kind == HIDDEN else DEFAULT_FILL


## The colour of the selected outline.
func _selected_colour() -> Color:
	return SELECTED_COLOR


## A subclass's extra drawing, in the chip's own (flipping) space.
func _draw_extra(_rect: Rect2) -> void:
	pass


## Clickable, with the slow white pulse. Off: not clickable, no pulse.
func set_pickable(on: bool) -> void:
	_pickable = on
	clickable = on
	Motion.stop(_pulse)
	_pulse = null
	if _flash == null:
		_flash = Fx.flash_material()
	material = _flash if on else null
	if on and is_inside_tree():
		_pulse = Motion.pulse(self, _flash, PULSE_PEAK)
	else:
		_flash.set_shader_parameter("amount", 0.0)


func is_pickable() -> bool:
	return _pickable


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and _pickable and _pulse == null:
		_pulse = Motion.pulse(self, _flash, PULSE_PEAK)


## A short swell and settle (Motion.pop): a chip that has just landed or been paid.
func pop() -> void:
	Motion.pop(self)


func _swell(hovered: bool) -> void:
	var target := Vector2.ONE * (Motion.CHIP_HOVER_SCALE if hovered and clickable and enabled else 1.0)
	Motion.stop(_swell_tween)
	if not is_inside_tree():
		scale = target
		return
	_swell_tween = Motion.tween(self).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_swell_tween.tween_property(self, "scale", target, Motion.CHIP_HOVER_TIME)


# --- Flip ----------------------------------------------------------------------------------------------------------

## Turns the chip over: it squashes to its edge, `change` runs, and it opens again. Await it to wait for the end.
func flip(change: Callable) -> void:
	if is_flipping():
		_flip_tween.custom_step(Motion.CHIP_FLIP_TIME * 10.0)
	if not is_inside_tree():
		change.call()
		flip_squash = 1.0
		return
	_flip_tween = Motion.flip(self, ^"flip_squash", change, Motion.CHIP_FLIP_TIME)
	await _flip_tween.finished


## Turns the chip over to show `chip_kind` (a hidden pick revealed).
func flip_to(chip_kind: String) -> void:
	await flip(func() -> void: kind = chip_kind)


func is_flipping() -> bool:
	return _flip_tween != null and _flip_tween.is_valid() and _flip_tween.is_running()


# --- Travel --------------------------------------------------------------------------------------------------------

## A flying copy of this chip sitting exactly on it, on top of everything, under `host` (it ignores the mouse).
func make_ghost(host: Node) -> GameChip:
	var ghost := _new_ghost()
	ghost.aspect = aspect
	ghost.kind = kind
	ghost.clickable = false
	host.add_child(ghost)
	ghost.top_level = true
	ghost.z_index = 50
	ghost.custom_minimum_size = Vector2.ZERO
	ghost.size = size
	ghost.global_position = global_position
	return ghost


## The chip a flying copy is made from. A subclass returns one of its own kind (so it draws the same art).
func _new_ghost() -> GameChip:
	return GameChip.new()


## Flies every ghost in `moves` ([ghost, target Rect2] pairs) to its target with the travel curve, and frees them
## when they land. Returns the tween: `await GameChip.fly_ghosts(...).finished`.
static func fly_ghosts(host: Node, moves: Array, duration: float = Motion.TRAVEL_TIME) -> Tween:
	if moves.is_empty():
		var nothing := Motion.tween(host)
		nothing.tween_interval(0.0)
		return nothing
	var made := Motion.move_rects(host, moves, duration, Motion.TRAVEL_TRANS, Motion.TRAVEL_EASE)
	var ghosts: Array = moves.map(func(move: Array) -> Node: return move[0])
	made.finished.connect(func() -> void:
		for ghost: Node in ghosts:
			if is_instance_valid(ghost):
				ghost.queue_free())
	return made


# --- Drawing -------------------------------------------------------------------------------------------------------

## The area the chip fills: the largest one of its shape that fits the control, centred.
func _chip_rect() -> Rect2:
	var height := minf(size.y, size.x / aspect)
	var chip := Vector2(height * aspect, height)
	return Rect2((size - chip) / 2.0, chip)


func _draw() -> void:
	draw_set_transform(Vector2(size.x * (1.0 - flip_squash) / 2.0, 0.0), 0.0, Vector2(flip_squash, 1.0))
	var rect := _chip_rect()
	var texture := _texture_for(kind)
	var shade := Color.WHITE if enabled else DISABLED
	if texture != null:
		draw_texture_rect(texture, rect, false, shade)
	else:
		_draw_fallback(rect, shade)
	_draw_extra(rect)
	if selected:
		_draw_selection(rect)


## The chosen chip: a gold outline just outside its shape, with a soft glow.
func _draw_selection(rect: Rect2) -> void:
	var points := _outline_points(rect, 1.5)
	var colour := _selected_colour()
	draw_polyline(points, Color(colour, 0.45), 7.0, true)
	draw_polyline(points, colour, 3.5, true)


## Used only while the art isn't available: a plain coloured chip of its shape with a gold rim.
func _draw_fallback(rect: Rect2, shade: Color) -> void:
	var points := _outline_points(rect)
	draw_colored_polygon(points.slice(0, points.size() - 1), _fallback_colour(kind) * shade)
	draw_polyline(points, RIM * shade, 3.0, true)


func _gui_input(event: InputEvent) -> void:
	if not clickable or not enabled:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit()
