class_name PlayingCard
extends LiftButton
## THE card. Every card in every game is a PlayingCard or a subclass of one: Card Chess's move cards (CardView),
## Middle Race's number cards, Cutline's hand and the cards placed in its groups (CutlineChip), Gem Market
## Exchange's gem cards (GemMarketCardView). So a card looks, sizes and moves the same everywhere:
##
##   shape     every card is ASPECT wide for its height; a size is given as a height (`set_card_height`)
##   sides     `show_face(texture)`, `show_back(texture)`, `show_empty()` (an empty slot). With no texture a face is
##             a cream card with a caption and a back is a plain coloured card
##   corners   the artwork is cut to the same rounded corners as the card's outlines (the flash shader's `corner`),
##             so a card is rounded at any size, whatever the corners drawn in its artwork
##   hover     a card that can be clicked pops up a little under the mouse (LiftButton), with the pointing-hand
##             cursor; a card that can't be used (disabled: someone else's, not your turn, a card on the table)
##             stays still
##   selected  `set_selected(true)`: fully raised, with the gold outline
##   pickable  `set_pickable(true)`: clickable, with the slow white pulse a pickable player has
##   flip      `flip_to_face`, `flip_to_back`, `flip(change)`: squash to the edge, change, open (Motion.CARD_FLIP_TIME)
##   travel    `make_ghost(host)` + `PlayingCard.fly_ghosts(host, moves)`: copies crossing the table
##             (Motion.CARD_MOVE_TIME)
##
## The card builds its own children, so `PlayingCard.new()` works without a scene; a game's card scene is just a
## root node with the game's subclass on it. A subclass adds only what is truly its own (a card id, a verdict) and
## draws anything extra in `overlay`, which sits over the picture and pops, flips and flies with it.
##
## A card takes clicks with `pressed` (Button). It passes clicks it does not use (it is disabled, or empty) on to
## whatever it sits on, so a card in a pickable player's hand or in a clickable group never blocks that click.

enum CardSide { EMPTY, FACE, BACK }

## Width / height of every card. All the card artwork is drawn at this shape.
const ASPECT := 0.705
## The selected outline.
const SELECTED_COLOR := Color(1.0, 0.85, 0.2)
## How far a selected card rises, as a fraction of its height (hovering rises HOVER_FRACTION of that), kept
## between MIN_LIFT and LiftButton.LIFT pixels so a tiny card still visibly pops and a big one doesn't leap.
const LIFT_RATIO := 0.5
const MIN_LIFT := 8.0
## Drawn faces and backs (cards with no artwork for that side).
const BLANK_FACE := Color("#fffaf0")
const INK := Color(0.17, 0.1, 0.05)
const DEFAULT_BACK := Color("#2f4f86")
## An empty slot: one look at every size and over any background (a group on the table, a Cutline hand, a Card Chess
## hand before the draft). The fill is mostly opaque, so a slot over a busy part of the backdrop reads the same as one
## over plain parchment, and its edge scales with the card (see _empty_border_width).
const EMPTY_FILL := Color8(204, 191, 176, 191)
const EMPTY_BORDER := Color(0.17, 0.1, 0.05, 0.28)
## How white a pickable card gets at the top of its pulse.
const PULSE_PEAK := 0.35

var side: CardSide = CardSide.EMPTY
var face_texture: Texture2D
var back_texture: Texture2D
## Colour of a back with no artwork.
var back_colour: Color = DEFAULT_BACK
## An empty slot's fill (EMPTY_FILL). A card laid on something other than the parchment backdrop (Gem Market's
## green felt) can set its own.
var empty_fill: Color = EMPTY_FILL:
	set(value):
		empty_fill = value
		_refresh()
## Shown on a face with no artwork (a plain numbered card); kept for anything that asks what the card says.
var caption: String = ""
## The card's height in pixels (0 until `set_card_height`).
var card_height: float = 0.0
## False: the card is drawn at exactly its size and rises out of it (over whatever is above) instead of keeping
## head-room for the rise inside its own rectangle. For cards laid out where there is no room to spare.
var reserve_headroom: bool = true:
	set(value):
		reserve_headroom = value
		if card_height > 0.0:
			set_card_height(card_height)
## False: the card never rises (a flying copy).
var lift_enabled: bool = true:
	set(value):
		lift_enabled = value
		if card_height > 0.0:
			set_card_height(card_height)
		else:
			lift_height = LiftButton.LIFT if value else 0.0
## 1 = open, 0 = edge on. Animated by `flip`.
var flip_squash: float = 1.0:
	set(value):
		flip_squash = value
		_apply_lift()

## What moves: the picture and everything drawn over it.
var art: Control
## The card's artwork.
var picture: TextureRect
## The drawn card when there is no artwork for this side (blank face, plain back, empty slot).
var plate: Panel
var caption_label: Label
## A subclass's extra drawing goes in here (over the picture, under the outline).
var overlay: Control
var outline: Panel

var _mark_colour: Color = Color(0, 0, 0, 0)
var _pickable: bool = false
var _flash: ShaderMaterial
## The picture's own material: the flash shader with rounded corners (it pulses with `_flash`).
var _picture_material: ShaderMaterial
## The corner radius as a fraction of the card's height (copied onto a flying copy, which has no card height).
var _corner_fraction: float = 0.08
var _pulse: Tween
var _picture_pulse: Tween
## Whether the card could rise the last time it was drawn (see _notification: the hover follows `disabled`).
var _hover_live: bool = false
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
	_picture_material = Fx.flash_material()
	picture.material = _picture_material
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


## Only a card that can be clicked pops up under the mouse; one that can't be used stays still.
func _can_hover() -> bool:
	return lift_enabled and side != CardSide.EMPTY and not disabled


func _set_hovered(value: bool) -> void:
	_refresh_mouse()
	super._set_hovered(value)


## A card that can be clicked keeps the click (STOP); any other card passes it on to what it sits on (PASS). A card
## set to ignore the mouse (a flying copy) is left alone. Checked whenever the mouse arrives, so it is right by
## the time a click can happen.
func _refresh_mouse() -> void:
	if mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return
	var live := not disabled and side != CardSide.EMPTY
	mouse_filter = Control.MOUSE_FILTER_STOP if live else Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if live else Control.CURSOR_ARROW


## True when a click on this card does something.
func clickable() -> bool:
	return not disabled and side != CardSide.EMPTY and mouse_filter != Control.MOUSE_FILTER_IGNORE


# --- Size ----------------------------------------------------------------------------------------------------------

## A card `height` pixels tall is this wide.
static func width_for(height: float) -> float:
	return roundf(height * ASPECT)


## The size of a card `height` pixels tall.
static func size_for(height: float) -> Vector2:
	return Vector2(width_for(height), height)


## How far a card `height` pixels tall rises when selected.
static func lift_for(height: float) -> float:
	return clampf(height * LIFT_RATIO, MIN_LIFT, LiftButton.LIFT)


## The head-room a card `height` pixels tall keeps above itself (so a hand or panel can budget for it).
static func headroom_for_height(height: float) -> float:
	return LiftButton.headroom_for(height, lift_for(height))


## Sizes the card: `height` tall, ASPECT wide, plus its head-room (unless `reserve_headroom` is off).
func set_card_height(height: float) -> void:
	card_height = height
	lift_height = lift_for(height) if lift_enabled else 0.0
	set_picture_size(size_for(height))
	if not reserve_headroom:
		_headroom = 0.0
		custom_minimum_size = size_for(height)
		_apply_lift()
	_refresh()


## The card's rectangle on screen at rest (without its head-room, not raised): where a flying copy starts or lands.
func card_global_rect() -> Rect2:
	var room := maxf(_headroom, 0.0)
	return get_global_transform() * Rect2(Vector2(0.0, room), Vector2(size.x, size.y - room))


## The mouse counts only over the card itself (resting or raised), never over its empty head-room, so a card never
## steals the mouse from what its head-room overlaps (a portrait, the row of cards above it).
func _has_point(point: Vector2) -> bool:
	var room := maxf(_headroom, 0.0)
	var resting := Rect2(0.0, room, size.x, size.y - room)
	if art == null:
		return resting.has_point(point)
	return resting.merge(Rect2(art.position, art.size)).has_point(point)


# --- Sides ---------------------------------------------------------------------------------------------------------

## Face up. With no `texture` the face is a cream card showing `text`.
func show_face(texture: Texture2D, text: String = "") -> void:
	side = CardSide.FACE
	face_texture = texture
	caption = text
	_refresh()


## Face down. With no `texture` the back is a plain card in `back_colour`.
func show_back(texture: Texture2D = null) -> void:
	side = CardSide.BACK
	back_texture = texture
	caption = ""
	_refresh()


## An empty slot: a faint outline where a card can go. It never rises and takes no clicks.
func show_empty() -> void:
	side = CardSide.EMPTY
	face_texture = null
	back_texture = null
	caption = ""
	if selected:
		set_selected(false)
	_refresh()


func is_face_up() -> bool:
	return side == CardSide.FACE


func is_empty() -> bool:
	return side == CardSide.EMPTY


## A coloured outline that says something about the card (Cutline: counted / cut). Transparent: none. The selected
## outline is drawn instead while the card is selected.
func set_mark_outline(colour: Color) -> void:
	_mark_colour = colour
	_refresh_outline()


## A short swell and settle (Motion.pop, the score pop): a card that has just landed or been dealt.
func pop() -> void:
	Motion.pop(self)


## Copies what another card shows (used for flying copies).
func copy_look(other: PlayingCard) -> void:
	back_colour = other.back_colour
	empty_fill = other.empty_fill
	match other.side:
		CardSide.FACE:
			show_face(other.face_texture, other.caption)
		CardSide.BACK:
			show_back(other.back_texture)
		_:
			show_empty()


func set_selected(value: bool) -> void:
	super.set_selected(value)
	_refresh_outline()


# --- Picking -------------------------------------------------------------------------------------------------------

## Clickable, with the slow white pulse (the same "you can pick this" a pickable player has). Off: not clickable.
func set_pickable(on: bool) -> void:
	_pickable = on
	disabled = not on
	_refresh_mouse()
	Motion.stop(_pulse)
	Motion.stop(_picture_pulse)
	_pulse = null
	_picture_pulse = null
	# The plate's pulse material is only on it while it pulses (like a pickable player's portrait). The picture
	# always draws through its own material (the rounded corners), which pulses alongside. A card that asks for
	# its parent's material (Middle Race's queue fade) takes that instead, as before.
	plate.material = _flash if on else null
	if on and is_inside_tree():
		_start_pulse()
	else:
		_flash.set_shader_parameter("amount", 0.0)
		_picture_material.set_shader_parameter("amount", 0.0)


func is_pickable() -> bool:
	return _pickable


func _start_pulse() -> void:
	_pulse = Motion.pulse(self, _flash, PULSE_PEAK)
	_picture_pulse = Motion.pulse(self, _picture_material, PULSE_PEAK)


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and _pickable and _pulse == null:
		_start_pulse()
	elif what == NOTIFICATION_DRAW:
		# Changing `disabled` redraws the button: a card under the mouse that stops (or starts) being usable
		# settles (or rises) without waiting for the mouse to move.
		var live := _can_hover()
		if live != _hover_live:
			_hover_live = live
			if _hovered:
				_animate_lift()


# --- Flip ----------------------------------------------------------------------------------------------------------

## Turns the card over: it squashes to its edge, `change` runs (show the new side there), and it opens again. Await
## it to wait for the end. A flip started while another is running finishes the old one at once.
func flip(change: Callable) -> void:
	if _flip_tween != null and _flip_tween.is_valid() and _flip_tween.is_running():
		_flip_tween.custom_step(Motion.CARD_FLIP_TIME * 10.0)
	if not is_inside_tree():
		change.call()
		flip_squash = 1.0
		return
	var half := Motion.CARD_FLIP_TIME / 2.0
	_flip_tween = Motion.tween(self)
	_flip_tween.tween_property(self, "flip_squash", 0.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_flip_tween.tween_callback(change)
	_flip_tween.tween_property(self, "flip_squash", 1.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await _flip_tween.finished


func flip_to_face(texture: Texture2D, text: String = "") -> void:
	await flip(show_face.bind(texture, text))


func flip_to_back(texture: Texture2D = null) -> void:
	await flip(show_back.bind(texture))


func is_flipping() -> bool:
	return _flip_tween != null and _flip_tween.is_valid() and _flip_tween.is_running()


# --- Travel --------------------------------------------------------------------------------------------------------

## A flying copy of this card sitting exactly on it, on top of everything, under `host` (it never rises and ignores
## the mouse). Change what it shows if it should look different in flight, then send it with `fly_ghosts`.
func make_ghost(host: Node) -> PlayingCard:
	var ghost := _new_ghost()
	ghost.lift_enabled = false
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.copy_look(self)
	ghost.set_corner_fraction(_corner_fraction)
	host.add_child(ghost)
	ghost.top_level = true
	ghost.z_index = 50
	ghost.place_at(card_global_rect())
	return ghost


## The card a flying copy is made from: a plain PlayingCard. A subclass whose sides draw something of their own
## (Gem Market's ? on its backs) returns one of its own kind, ready to take `copy_look`.
func _new_ghost() -> PlayingCard:
	return PlayingCard.new()


## Puts this card exactly on `rect` (a screen rectangle), whatever its usual size.
func place_at(rect: Rect2) -> void:
	custom_minimum_size = Vector2.ZERO
	size = rect.size
	global_position = rect.position


## Flies every ghost in `moves` ([ghost, target Rect2] pairs) to its target at the same time, then frees them.
## Await it. The caller hides the real cards while their copies are in the air.
static func fly_ghosts(host: Node, moves: Array) -> void:
	if moves.is_empty():
		return
	var tween := Motion.move_rects(host, moves, Motion.CARD_MOVE_TIME)
	await tween.finished
	for move: Array in moves:
		var ghost: Node = move[0]
		if is_instance_valid(ghost):
			ghost.queue_free()


# --- Drawing -------------------------------------------------------------------------------------------------------

func _apply_lift() -> void:
	super._apply_lift()
	if art != null:
		art.scale.x *= flip_squash


## Rounded enough to read as rounded even on the smallest cards (a Cutline hand), never bubbly on big ones.
func _corner_radius() -> int:
	return clampi(roundi(card_height * 0.08), 3, 12) if card_height > 0.0 else 6


## The picture's corner radius as a fraction of its height. Set from the card height; a flying copy (which is
## sized by rectangle, with no card height) is given its card's.
func set_corner_fraction(fraction: float) -> void:
	_corner_fraction = fraction
	if _picture_material != null:
		_picture_material.set_shader_parameter("corner", fraction)


func _outline_width() -> int:
	return clampi(roundi(card_height * 0.025), 2, 4) if card_height > 0.0 else 3


## An empty slot's edge: the same share of the card's height at every size (1 px on a tiny hand card, 2 on a table
## card, 3 on a big one), so a small slot is a true miniature of a large one rather than a heavier outline.
func _empty_border_width() -> int:
	return clampi(roundi(card_height * 0.03), 1, 3) if card_height > 0.0 else 2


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
		CardSide.FACE:
			texture = face_texture
			if texture == null:
				plate_style = _box(BLANK_FACE, INK, 2)
		CardSide.BACK:
			texture = back_texture
			if texture == null:
				var back := _box(back_colour, back_colour.lightened(0.55), 2)
				back.set_expand_margin_all(0)
				plate_style = back
		CardSide.EMPTY:
			plate_style = _box(empty_fill, EMPTY_BORDER, _empty_border_width())
	picture.texture = texture
	if card_height > 0.0:
		set_corner_fraction(_corner_radius() / card_height)
	else:
		set_corner_fraction(_corner_fraction)
	plate.add_theme_stylebox_override("panel", plate_style)
	caption_label.text = caption
	caption_label.visible = side == CardSide.FACE and texture == null and caption != ""
	if card_height > 0.0:
		caption_label.add_theme_font_size_override("font_size", maxi(8, roundi(card_height * 0.55)))
	overlay.visible = side != CardSide.EMPTY
	_refresh_outline()
	_refresh_mouse()
	if _hovered:
		_animate_lift()


func _refresh_outline() -> void:
	if outline == null:
		return
	var colour := SELECTED_COLOR if selected and side != CardSide.EMPTY else _mark_colour
	outline.visible = colour.a > 0.0 and side != CardSide.EMPTY
	if outline.visible:
		outline.add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0), colour, _outline_width()))
