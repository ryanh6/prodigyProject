class_name GameTile
extends LiftButton
## THE tile. Every tile in every game is a GameTile or a subclass of one (Black and White's numbered tiles are
## TileView), the way every card is a PlayingCard. So a tile looks, sizes and moves the same everywhere:
##
##   shape     a tile is `aspect` wide for its height (a game sets its art's shape once, in `_init`); a size is
##             given as a height (`set_tile_height`) or as a whole size (`set_tile_size`)
##   sides     `show_face(texture, caption)` (what the tile is), `show_hidden(texture, colour)` (only what everyone
##             may see: its colour), `show_empty()` (a faint outline where a tile was). With no texture a face is a
##             cream tile with its caption and a hidden tile is a plain tile in its colour
##   hover     a tile that can be clicked pops up a little under the mouse (LiftButton) and shows the hand cursor; a
##             tile that can't passes the click on to what it sits on
##   selected  `set_selected(true)`: fully raised and grown (and the gold outline, if `outline_when_selected`)
##   dimmed    `set_dimmed(true)`: greyed a little (a hand that isn't playing right now)
##   pickable  `set_pickable(true)`: clickable, with the slow white pulse a pickable player or card has
##   flip      `flip_to_face`, `flip_to_hidden`, `flip(change)`: squash to the edge, change, open (Motion.TILE_FLIP_TIME)
##   travel    `make_ghost(host)` + `GameTile.fly_ghosts(host, moves)`: copies crossing the table
##             (Motion.TILE_MOVE_TIME)
##   landing   `pop()` (Motion.pop)
##
## The tile builds its own children, so `GameTile.new()` works without a scene; a game's tile scene is just a root
## Button with the game's subclass on it. A subclass adds only what is truly its own (which number it is, where its
## art lives) and draws anything extra in `overlay`, which sits over the picture and pops, flips and flies with it.
## Every tile's timing is in Motion (LIFT_TIME, TILE_FLIP_TIME, TILE_MOVE_TIME).

enum TileSide { EMPTY, FACE, HIDDEN }

## Width / height of a tile when a game doesn't say (its art's shape goes in `aspect`).
const DEFAULT_ASPECT := 0.75
## The selected outline (the same gold as a selected card).
const SELECTED_COLOR := PlayingCard.SELECTED_COLOR
## Drawn faces (tiles with no artwork for that side).
const BLANK_FACE := Color("#fffaf0")
const INK := Color(0.17, 0.1, 0.05)
const DEFAULT_HIDDEN := Color(0.2, 0.2, 0.22)
## How grey a dimmed tile is.
const DIMMED := Color(0.78, 0.78, 0.78)
## How white a pickable tile gets at the top of its pulse.
const PULSE_PEAK := 0.35

var side: TileSide = TileSide.EMPTY
var face_texture: Texture2D
var hidden_texture: Texture2D
## Colour of a hidden tile with no artwork (it is what everyone may know about the tile).
var hidden_colour: Color = DEFAULT_HIDDEN
## Shown on a face with no artwork; kept for anything that asks what the tile says.
var caption: String = ""
## Width / height of this tile. Set it in a subclass's `_init` to the shape of the game's art.
var aspect: float = DEFAULT_ASPECT
## The tile's height in pixels (0 until it is sized).
var tile_height: float = 0.0
## True: a selected tile also wears the gold outline (as a selected card does). Off by default: a tile says
## "selected" by rising out of its row.
var outline_when_selected: bool = false:
	set(value):
		outline_when_selected = value
		_refresh_outline()
## False: the tile never rises (a flying copy, a tile laid on the board).
var lift_enabled: bool = true:
	set(value):
		lift_enabled = value
		lift_height = LiftButton.LIFT if value else 0.0
		if tile_height > 0.0:
			set_tile_size(_tile_size)
## 1 = open, 0 = edge on. Animated by `flip`.
var flip_squash: float = 1.0:
	set(value):
		flip_squash = value
		_apply_lift()

## What moves: the picture and everything drawn over it.
var art: Control
## The tile's artwork.
var picture: TextureRect
## The drawn tile when there is no artwork for this side (blank face, plain hidden tile, empty place).
var plate: Panel
var caption_label: Label
## A subclass's extra drawing goes in here (over the picture, under the outline).
var overlay: Control
var outline: Panel

var _tile_size: Vector2 = Vector2.ZERO
var _dimmed: bool = false
var _mark_colour: Color = Color(0, 0, 0, 0)
var _pickable: bool = false
var _flash: ShaderMaterial
var _pulse: Tween
var _flip_tween: Tween


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = false
	art = _full_rect(Control.new(), "Art")
	add_child(art)
	_flash = Fx.flash_material()
	plate = _full_rect(Panel.new(), "Plate")
	art.add_child(plate)
	picture = _full_rect(TextureRect.new(), "Picture")
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.add_child(picture)
	caption_label = _full_rect(Label.new(), "Caption")
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption_label.add_theme_color_override("font_color", INK)
	art.add_child(caption_label)
	overlay = _full_rect(Control.new(), "Overlay")
	art.add_child(overlay)
	outline = _full_rect(Panel.new(), "Outline")
	art.add_child(outline)


func _full_rect(control: Control, node_name: String) -> Control:
	control.name = node_name
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.set_anchors_preset(Control.PRESET_FULL_RECT)
	return control


func _ready() -> void:
	super._ready()
	_refresh()


func _lift_art() -> Control:
	return art


## A tile pops up under the mouse when a click on it would do something.
func _can_hover() -> bool:
	return lift_enabled and not disabled and side != TileSide.EMPTY


func _set_hovered(value: bool) -> void:
	_refresh_mouse()
	super._set_hovered(value)


## A tile that can be clicked keeps the click (STOP); any other tile passes it on to what it sits on (PASS). A tile
## set to ignore the mouse (a flying copy, a gap in a hand) is left alone.
func _refresh_mouse() -> void:
	if mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return
	var live := clickable()
	mouse_filter = Control.MOUSE_FILTER_STOP if live else Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if live else Control.CURSOR_ARROW


## True when a click on this tile does something.
func clickable() -> bool:
	return not disabled and side != TileSide.EMPTY and mouse_filter != Control.MOUSE_FILTER_IGNORE


# --- Size ----------------------------------------------------------------------------------------------------------

## A tile `height` pixels tall, `tile_aspect` wide for its height, is this big.
static func size_for(height: float, tile_aspect: float = DEFAULT_ASPECT) -> Vector2:
	return Vector2(roundf(height * tile_aspect), height)


## The head-room a tile `height` pixels tall keeps above itself to rise into (so a hand can budget for it).
static func headroom_for_height(height: float) -> float:
	return LiftButton.headroom_for(height, LiftButton.LIFT)


## The largest tile of shape `tile_aspect` that fits inside `area`, centred in it (a tile laid in a slot).
static func fit_rect(area: Rect2, tile_aspect: float = DEFAULT_ASPECT) -> Rect2:
	var width := minf(area.size.x, area.size.y * tile_aspect)
	var fitted := Vector2(width, width / tile_aspect)
	return Rect2(area.get_center() - fitted / 2.0, fitted)


## Sizes the tile: `height` tall, `aspect` wide, plus its head-room.
func set_tile_height(height: float) -> void:
	set_tile_size(size_for(height, aspect))


## Sizes the tile to exactly `tile_size` (a layout that works from the tile's width), plus its head-room.
func set_tile_size(tile_size: Vector2) -> void:
	_tile_size = tile_size
	tile_height = tile_size.y
	set_picture_size(tile_size)
	_refresh()


## The tile's rectangle on screen at rest (without its head-room, not raised): where a flying copy starts or lands.
func tile_global_rect() -> Rect2:
	var room := maxf(_headroom, 0.0)
	return get_global_transform() * Rect2(Vector2(0.0, room), Vector2(size.x, size.y - room))


## The mouse counts only over the tile itself (resting or raised), never over its empty head-room.
func _has_point(point: Vector2) -> bool:
	var room := maxf(_headroom, 0.0)
	var resting := Rect2(0.0, room, size.x, size.y - room)
	if art == null:
		return resting.has_point(point)
	return resting.merge(Rect2(art.position, art.size)).has_point(point)


# --- Sides ---------------------------------------------------------------------------------------------------------

## Face up: what the tile is. With no `texture` the face is a cream tile showing `text`.
func show_face(texture: Texture2D, text: String = "") -> void:
	side = TileSide.FACE
	face_texture = texture
	caption = text
	_refresh()


## Hidden: only what everyone may know (its colour). With no `texture` it is a plain tile in `colour`.
func show_hidden(texture: Texture2D = null, colour: Color = hidden_colour) -> void:
	side = TileSide.HIDDEN
	hidden_texture = texture
	hidden_colour = colour
	caption = ""
	_refresh()


## An empty place: a faint outline where a tile can go. It never rises and takes no clicks.
func show_empty() -> void:
	side = TileSide.EMPTY
	face_texture = null
	hidden_texture = null
	caption = ""
	if selected:
		set_selected(false)
	_refresh()


func is_face_up() -> bool:
	return side == TileSide.FACE


func is_empty() -> bool:
	return side == TileSide.EMPTY


## Greyed a little: a tile that can't be played right now but is still worth reading.
func set_dimmed(dimmed: bool) -> void:
	_dimmed = dimmed
	if art != null:
		art.modulate = DIMMED if dimmed else Color.WHITE


func is_dimmed() -> bool:
	return _dimmed


## A coloured outline that says something about the tile (a winning tile, say). Transparent: none.
func set_mark_outline(colour: Color) -> void:
	_mark_colour = colour
	_refresh_outline()


## A short swell and settle (Motion.pop): a tile that has just landed or been dealt.
func pop() -> void:
	Motion.pop(self)


## Copies what another tile shows (used for flying copies).
func copy_look(other: GameTile) -> void:
	aspect = other.aspect
	match other.side:
		TileSide.FACE:
			show_face(other.face_texture, other.caption)
		TileSide.HIDDEN:
			show_hidden(other.hidden_texture, other.hidden_colour)
		_:
			show_empty()


func set_selected(value: bool) -> void:
	super.set_selected(value)
	_refresh_outline()


# --- Picking -------------------------------------------------------------------------------------------------------

## Clickable, with the slow white pulse (the same "you can pick this" a pickable player or card has).
func set_pickable(on: bool) -> void:
	_pickable = on
	disabled = not on
	_refresh_mouse()
	Motion.stop(_pulse)
	_pulse = null
	for part: CanvasItem in [picture, plate]:
		part.material = _flash if on else null
	if on and is_inside_tree():
		_pulse = Motion.pulse(self, _flash, PULSE_PEAK)
	else:
		_flash.set_shader_parameter("amount", 0.0)


func is_pickable() -> bool:
	return _pickable


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and _pickable and _pulse == null:
		_pulse = Motion.pulse(self, _flash, PULSE_PEAK)


# --- Flip ----------------------------------------------------------------------------------------------------------

## Turns the tile over: it squashes to its edge, `change` runs (show the new side there), and it opens again. Await
## it to wait for the end. A flip started while another is running finishes the old one at once.
func flip(change: Callable) -> void:
	if is_flipping():
		_flip_tween.custom_step(Motion.TILE_FLIP_TIME * 10.0)
	if not is_inside_tree():
		change.call()
		flip_squash = 1.0
		return
	_flip_tween = Motion.flip(self, ^"flip_squash", change, Motion.TILE_FLIP_TIME)
	await _flip_tween.finished


func flip_to_face(texture: Texture2D, text: String = "") -> void:
	await flip(show_face.bind(texture, text))


func flip_to_hidden(texture: Texture2D = null, colour: Color = hidden_colour) -> void:
	await flip(show_hidden.bind(texture, colour))


func is_flipping() -> bool:
	return _flip_tween != null and _flip_tween.is_valid() and _flip_tween.is_running()


# --- Travel --------------------------------------------------------------------------------------------------------

## A flying copy of this tile sitting exactly on it, on top of everything, under `host` (it never rises and ignores
## the mouse). Change what it shows if it should look different in flight, then send it with `fly_ghosts`.
func make_ghost(host: Node) -> GameTile:
	var ghost := _new_ghost()
	ghost.lift_enabled = false
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.copy_look(self)
	host.add_child(ghost)
	ghost.top_level = true
	ghost.z_index = 50
	ghost.place_at(tile_global_rect())
	return ghost


## The tile a flying copy is made from: a plain GameTile. A subclass whose sides draw something of their own returns
## one of its own kind, ready to take `copy_look`.
func _new_ghost() -> GameTile:
	return GameTile.new()


## Puts this tile exactly on `rect` (a screen rectangle), whatever its usual size.
func place_at(rect: Rect2) -> void:
	custom_minimum_size = Vector2.ZERO
	_headroom = 0.0
	tile_height = rect.size.y
	size = rect.size
	global_position = rect.position
	_apply_lift()
	_refresh()


## Flies every ghost in `moves` ([ghost, target Rect2] pairs) to its target at the same time, and frees them when
## they land. Returns the tween: `await GameTile.fly_ghosts(...).finished`, or add steps to it first (a copy that
## turns face down half way). The caller hides the real tiles while their copies are in the air.
static func fly_ghosts(host: Node, moves: Array, duration: float = Motion.TILE_MOVE_TIME) -> Tween:
	if moves.is_empty():
		var nothing := Motion.tween(host)
		nothing.tween_interval(0.0)
		return nothing
	var made := Motion.move_rects(host, moves, duration)
	var ghosts: Array = moves.map(func(move: Array) -> Node: return move[0])
	made.finished.connect(func() -> void:
		for ghost: Node in ghosts:
			if is_instance_valid(ghost):
				ghost.queue_free())
	return made


# --- Drawing -------------------------------------------------------------------------------------------------------

func _apply_lift() -> void:
	super._apply_lift()
	if art != null:
		art.scale.x *= flip_squash


func _corner_radius() -> int:
	return clampi(roundi(tile_height * 0.08), 3, 12) if tile_height > 0.0 else 6


func _outline_width() -> int:
	return clampi(roundi(tile_height * 0.03), 2, 4) if tile_height > 0.0 else 3


func _box(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(_corner_radius())
	style.anti_aliasing = true
	return style


func _refresh() -> void:
	if art == null:
		return
	var texture: Texture2D = null
	var plate_style: StyleBox = StyleBoxEmpty.new()
	match side:
		TileSide.FACE:
			texture = face_texture
			if texture == null:
				plate_style = _box(BLANK_FACE, INK, 2)
		TileSide.HIDDEN:
			texture = hidden_texture
			if texture == null:
				plate_style = _box(hidden_colour, hidden_colour.lightened(0.45), 2)
		TileSide.EMPTY:
			plate_style = _box(Color(0, 0, 0, 0.1), Color(INK, 0.28), 2)
	picture.texture = texture
	plate.add_theme_stylebox_override("panel", plate_style)
	caption_label.text = caption
	caption_label.visible = side == TileSide.FACE and texture == null and caption != ""
	if tile_height > 0.0:
		caption_label.add_theme_font_size_override("font_size", maxi(8, roundi(tile_height * 0.5)))
	overlay.visible = side != TileSide.EMPTY
	_refresh_outline()
	_refresh_mouse()
	if _hovered:
		_animate_lift()


func _refresh_outline() -> void:
	if outline == null:
		return
	var colour := SELECTED_COLOR if selected and outline_when_selected and side != TileSide.EMPTY else _mark_colour
	outline.visible = colour.a > 0.0 and side != TileSide.EMPTY
	if outline.visible:
		outline.add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0), colour, _outline_width()))
