class_name OtrioCellView
extends Control
## One space of the Otrio board: three concentric grooves (small, medium, large) round a peg, and the rings sitting in
## them (one OtrioRing per size, reused). It shows what it is told and reports clicks; it never decides what is legal.
##
##   show_slots([c_small, c_medium, c_large])   the colour in each slot, or OtrioBoard.EMPTY
##   set_target(size, colour)                   this space takes a ring of `size` now: that groove is drawn in gold,
##                                              the space takes the click (`chosen`), and under the mouse a faint
##                                              ring of `colour` shows where it would go. size -1: not a target
##   flash(colour)                              a soft glow in `colour` (a line was just scored through it)

signal chosen(cell: int)

## How bright the hover preview is.
const PREVIEW_ALPHA := 0.45
const GLOW_TIME := 1.4

var cell: int = 0
## The ring in each slot (index = size); hidden while the slot is empty.
var rings: Array[OtrioRing] = []
var preview: OtrioRing
var target_size: int = -1
var target_colour: int = -1
## The last ring put down this round sits in this slot (-1: none here): a small dot marks it.
var marked_size: int = -1
var hovered: bool = false

var _glow: float = 0.0:
	set(value):
		_glow = value
		queue_redraw()
var _glow_colour: Color = Color.WHITE
var _glow_tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	for size in OtrioBoard.SIZES:
		var ring := OtrioRing.new()
		ring.show_ring(0, size)
		ring.visible = false
		add_child(ring)
		rings.append(ring)
	preview = OtrioRing.new()
	preview.modulate.a = PREVIEW_ALPHA
	preview.visible = false
	add_child(preview)
	resized.connect(_layout)
	mouse_entered.connect(func() -> void: _set_hovered(true))
	mouse_exited.connect(func() -> void: _set_hovered(false))


func side() -> float:
	return minf(size.x, size.y)


func _layout() -> void:
	for ring_size in OtrioBoard.SIZES:
		_fit(rings[ring_size], ring_size)
	_fit(preview, preview.ring_size())


func _fit(ring: OtrioRing, ring_size: int) -> void:
	var rect := ring_rect_local(ring_size)
	ring.custom_minimum_size = Vector2.ZERO
	ring.chip_height = rect.size.y
	ring.position = rect.position
	ring.size = rect.size
	ring.pivot_offset = rect.size / 2.0


## Where a ring of `ring_size` sits, in this control's coordinates.
func ring_rect_local(ring_size: int) -> Rect2:
	var d := OtrioStyle.diameter(ring_size, side())
	return Rect2(size / 2.0 - Vector2(d, d) / 2.0, Vector2(d, d))


## Where a ring of `ring_size` sits on screen (a flying ring lands there).
func ring_rect(ring_size: int) -> Rect2:
	var local := ring_rect_local(ring_size)
	return Rect2(get_global_transform() * local.position, local.size * get_global_transform().get_scale())


func ring_view(ring_size: int) -> OtrioRing:
	return rings[ring_size]


func show_slots(colours: Array) -> void:
	for ring_size in OtrioBoard.SIZES:
		var colour := int(colours[ring_size])
		rings[ring_size].visible = colour != OtrioBoard.EMPTY
		if colour != OtrioBoard.EMPTY:
			rings[ring_size].show_ring(colour, ring_size)
	_refresh_preview()


## What is in each slot right now (OtrioBoard.EMPTY for an empty one), as drawn.
func shown_slots() -> Array:
	var list: Array = []
	for ring in rings:
		list.append(ring.colour() if ring.visible else OtrioBoard.EMPTY)
	return list


func set_target(ring_size: int, colour: int = -1) -> void:
	target_size = ring_size
	target_colour = colour
	mouse_filter = Control.MOUSE_FILTER_STOP if ring_size >= 0 else Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if ring_size >= 0 else Control.CURSOR_ARROW
	if ring_size < 0:
		hovered = false
	_refresh_preview()
	queue_redraw()


func is_target() -> bool:
	return target_size >= 0


func set_marked(ring_size: int) -> void:
	marked_size = ring_size
	queue_redraw()


func _set_hovered(on: bool) -> void:
	hovered = on and is_target()
	_refresh_preview()


func _refresh_preview() -> void:
	var show := hovered and target_size >= 0 and target_colour >= 0
	preview.visible = show
	if show:
		preview.show_ring(target_colour, target_size)
		_fit(preview, target_size)


## A soft glow in `colour` that fades (a line was scored through this space).
func flash(colour: int) -> void:
	_glow_colour = OtrioStyle.ring_color(colour)
	Motion.stop(_glow_tween)
	_glow = 1.0
	_glow_tween = Motion.tween(self)
	_glow_tween.tween_property(self, "_glow", 0.0, GLOW_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func _gui_input(event: InputEvent) -> void:
	if not is_target():
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		chosen.emit(cell)


func _draw() -> void:
	var s := side()
	var centre := size / 2.0
	if _glow > 0.0:
		draw_circle(centre, s * 0.5, Color(_glow_colour, 0.28 * _glow))
	for ring_size in OtrioBoard.SIZES:
		var band := OtrioStyle.BAND[ring_size] * s
		var radius := OtrioStyle.diameter(ring_size, s) / 2.0 - band / 2.0
		var target := ring_size == target_size
		var groove := Color(OtrioStyle.GOLD, 0.85 if hovered else 0.6) if target else OtrioStyle.GROOVE
		draw_arc(centre, radius, 0.0, TAU, 64, groove, band * (0.62 if target else 0.5), true)
		draw_arc(centre, radius - band * 0.25, deg_to_rad(200), deg_to_rad(340), 32, OtrioStyle.GROOVE_SHADE, maxf(band * 0.12, 1.0), true)
	draw_circle(centre, maxf(s * 0.035, 2.0), OtrioStyle.GROOVE_SHADE)
	if marked_size >= 0 and rings[marked_size].visible:
		draw_circle(centre, maxf(s * 0.03, 2.0), Color(OtrioStyle.ring_color(rings[marked_size].colour()), 0.9))
