class_name GameBlock
extends Control
## THE block. Every solid piece that stands on something (Heavy 13's cubes, HeavyLoadCube) is a GameBlock or a
## subclass of one, the way every card is a PlayingCard and every tile a GameTile. So a block looks, sizes and moves
## the same everywhere:
##
##   shape     a block is `aspect` wide for its height (a game sets its art's shape once, in `_init`);
##             `GameBlock.size_for(height, aspect)` for layouts
##   value     `show_block(value, tint)`: which block it is (`HIDDEN`: face down, a pick nobody may see yet) and, if
##             the tint isn't transparent, a small dot in its owner's colour
##   dimmed    `set_dimmed(true)`: faded (a block that is spent)
##   pickable  `set_pickable(true)`: the slow white pulse a pickable player, card or tile has
##   put down  `put_down()`: dropped onto its place like a heavy weight, with a shadow (Motion.BLOCK_DROP_*)
##   flip      `flip_to(value)`, `flip(change)`: squash to the edge, change, open (Motion.BLOCK_FLIP_TIME)
##   travel    `make_ghost(host)` + `GameBlock.fly_ghosts(host, moves)` (Motion.TRAVEL_*), or carry one in a
##             FlyingIcon when the end points move
##   landing   `pop()` (Motion.pop)
##
## A block is drawn, not built from children, so it is cheap to keep many of them (a scale reuses its blocks) and
## `GameBlock.new()` works without a scene. A subclass says where its art is (`_texture_for`) and draws anything
## extra in `_draw_extra`, which moves, drops and flips with the block. A block in a row the player picks from is a
## GameBlockButton, which carries a GameBlock as its picture and rises like a card.
## Every block's timing is in Motion (BLOCK_DROP_TIME, BLOCK_DROP_HEIGHT, BLOCK_FLIP_TIME, TRAVEL_*).

## The value of a face-down block.
const HIDDEN := -1
## Width / height of a block when a game doesn't say.
const DEFAULT_ASPECT := 1.0
## How far above its place a block starts when it is put down (in block heights), and how long it falls.
const DROP_HEIGHT := Motion.BLOCK_DROP_HEIGHT
const DROP_TIME := Motion.BLOCK_DROP_TIME
## A dimmed (spent) block.
const DIMMED := Color(1, 1, 1, 0.3)
## Drawn blocks (no artwork for that value).
const BLANK_FACE := Color("#e9ded2")
const EDGE := Color("#6f6258")
const INK := Color(0.1, 0.1, 0.1)
## How white a pickable block gets at the top of its pulse.
const PULSE_PEAK := 0.35

static var _art_cache: Dictionary = {}   # path -> Texture2D, null when missing

var value: int = HIDDEN:
	set(new_value):
		value = new_value
		queue_redraw()
## The owner's colour, drawn as a small dot on the block. Transparent: no dot.
var tint: Color = Color.TRANSPARENT:
	set(new_tint):
		tint = new_tint
		queue_redraw()
## Width / height of this block. Set it in a subclass's `_init` to the shape of the game's art.
var aspect: float = DEFAULT_ASPECT
## 1 = open, 0 = edge on. Animated by `flip`.
var flip_squash: float = 1.0:
	set(new_squash):
		flip_squash = new_squash
		queue_redraw()

# Draw-only offset used by put_down(). It never touches position or size, so a layout can move the block at any
# moment without fighting the animation.
var _lift: float = 0.0:   # pixels above where the block rests
	set(new_lift):
		_lift = new_lift
		queue_redraw()
var _put_down: Tween
var _flip_tween: Tween
var _dimmed: bool = false
var _pickable: bool = false
var _flash: ShaderMaterial
var _pulse: Tween


## A subclass's `_init` calls `super()` first, then sets its `aspect`.
func _init() -> void:
	focus_mode = Control.FOCUS_NONE


## Size of a block `height` tall, `block_aspect` wide for its height.
static func size_for(height: float, block_aspect: float = DEFAULT_ASPECT) -> Vector2:
	return Vector2(roundf(height * block_aspect), height)


## A picture loaded once and shared by every block (null if the file is missing or not imported yet).
static func cached_art(path: String) -> Texture2D:
	if not _art_cache.has(path):
		_art_cache[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _art_cache[path]


func show_block(block_value: int, owner_tint: Color = Color.TRANSPARENT) -> void:
	value = block_value
	tint = owner_tint


func is_hidden() -> bool:
	return value == HIDDEN


## The picture for a value. A subclass returns its art (`cached_art`); null draws a plain block with the number.
func _texture_for(_block_value: int) -> Texture2D:
	return null


## Faded: a block that is spent. (Uses self_modulate, so a screen can still hide the block with modulate.)
func set_dimmed(on: bool) -> void:
	_dimmed = on
	self_modulate = DIMMED if on else Color.WHITE


func is_dimmed() -> bool:
	return _dimmed


## The slow white pulse: "you can pick this".
func set_pickable(on: bool) -> void:
	_pickable = on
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


## A short swell and settle (Motion.pop).
func pop() -> void:
	Motion.pop(self)


# --- Put down ------------------------------------------------------------------------------------------------------

## Set down like a heavy weight: the block appears above its place and drops straight down (slow at first, fast at
## the end), then stops dead the moment it touches. It is solid: no squash, no bounce. A shadow on the surface
## darkens as it gets close. Call it right after the block has been laid out. With `fade` false the block is already
## showing when the drop starts (it has just flown in).
func put_down(fade: bool = true) -> void:
	Motion.stop(_put_down)
	_lift = size.y * DROP_HEIGHT
	modulate.a = 0.0 if fade else 1.0
	_put_down = Motion.tween(self)
	if fade:
		_put_down.tween_property(self, "modulate:a", 1.0, 0.05)
		_put_down.parallel().tween_property(self, "_lift", 0.0, DROP_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	else:
		_put_down.tween_property(self, "_lift", 0.0, DROP_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)


## True while the block is still falling onto its place.
func is_dropping() -> bool:
	return _put_down != null and _put_down.is_valid() and _put_down.is_running()


# --- Flip ----------------------------------------------------------------------------------------------------------

## Turns the block: it squashes to its edge, `change` runs, and it opens again. Await it to wait for the end.
func flip(change: Callable) -> void:
	if is_flipping():
		_flip_tween.custom_step(Motion.BLOCK_FLIP_TIME * 10.0)
	if not is_inside_tree():
		change.call()
		flip_squash = 1.0
		return
	_flip_tween = Motion.flip(self, ^"flip_squash", change, Motion.BLOCK_FLIP_TIME)
	await _flip_tween.finished


## Turns the block to show `block_value` (a hidden pick revealed), keeping its tint.
func flip_to(block_value: int) -> void:
	await flip(func() -> void: value = block_value)


func is_flipping() -> bool:
	return _flip_tween != null and _flip_tween.is_valid() and _flip_tween.is_running()


# --- Travel --------------------------------------------------------------------------------------------------------

## A flying copy of this block sitting exactly on it, on top of everything, under `host` (it ignores the mouse).
func make_ghost(host: Node) -> GameBlock:
	var ghost := _new_ghost()
	ghost.aspect = aspect
	ghost.show_block(value, tint)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(ghost)
	ghost.top_level = true
	ghost.z_index = 50
	ghost.size = size
	ghost.global_position = global_position
	return ghost


## The block a flying copy is made from. A subclass returns one of its own kind (so it draws the same art).
func _new_ghost() -> GameBlock:
	return GameBlock.new()


## Flies every ghost in `moves` ([ghost, target Rect2] pairs) to its target with the weighty travel curve, and frees
## them when they land. Returns the tween: `await GameBlock.fly_ghosts(...).finished`.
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

func _draw() -> void:
	if _lift > 0.5:   # shadow on the surface under the falling block, darker the closer it is
		var closeness := 1.0 - clampf(_lift / (size.y * DROP_HEIGHT), 0.0, 1.0)
		draw_set_transform(Vector2(size.x / 2.0, size.y - 3.0), 0.0, Vector2(1.0, 0.2))
		draw_circle(Vector2.ZERO, size.x * (0.3 + 0.2 * closeness), Color(0, 0, 0, 0.3 * closeness))
	# The block itself: only ever moved (and narrowed while it flips), never deformed otherwise.
	draw_set_transform(Vector2(size.x * (1.0 - flip_squash) / 2.0, -_lift), 0.0, Vector2(flip_squash, 1.0))
	var rect := Rect2(Vector2.ZERO, size)
	var texture := _texture_for(value)
	if texture != null:
		draw_texture_rect(texture, rect, false)
	else:
		_draw_fallback(rect)
	if tint.a > 0.0:
		var radius := maxf(size.x * 0.06, 2.5)
		var centre := _tint_dot_centre()
		draw_circle(centre, radius + 1.5, Color(0, 0, 0, 0.6))
		draw_circle(centre, radius, tint)
	_draw_extra(rect)


## Where the owner's dot sits (by default on the front face, top left).
func _tint_dot_centre() -> Vector2:
	return Vector2(size.x * 0.1, size.y * 0.25)


## A subclass's extra drawing, in the block's own (moving, flipping) space.
func _draw_extra(_rect: Rect2) -> void:
	pass


## Used while there is no art for the value: a plain rounded square with the number.
func _draw_fallback(rect: Rect2) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = BLANK_FACE
	box.border_color = EDGE
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	draw_style_box(box, rect)
	if value == HIDDEN:
		return
	var font := get_theme_default_font()
	var font_size := int(rect.size.y * 0.5)
	var pos := Vector2(rect.position.x, rect.position.y + rect.size.y / 2.0 + font_size * 0.36)
	draw_string(font, pos, str(value), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, INK)
