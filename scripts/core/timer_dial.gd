class_name TimerDial
extends Control
## A stopwatch face that shows a GameTimer counting down: a red ring with the winding crown on top, and on the face a
## wedge for the time that is left (it shrinks clockwise from 12 o'clock) with the time written over it ("4:59"). In
## the last LOW_SECONDS the ring and the numbers turn bright red. Any game with a clock can use it.
##
##     dial.track(clock)     follow a GameTimer (it redraws every frame while the clock runs)
##     dial.track(null)      no clock: an empty face with "--"
##     dial.caption = "..."  optional small text under the time ("to buzz", "to answer")
##
## Built by drawing, so `TimerDial.new()` works without a scene (scenes/core/timer_dial.tscn is just one on a root).

const RING := Color("#8b1e2b")
const RING_LOW := Color("#e0262e")
const FACE := Color("#f6efe6")
const WEDGE := Color("#b9b0e3")
const WEDGE_PAUSED := Color("#cfc9bf")
const INK := Color(0.17, 0.1, 0.05)
const LOW_SECONDS := 10
## The ring's width and the crown's size, as fractions of the dial's radius.
const RING_RATIO := 0.15
const CROWN_RATIO := 0.22

## Small text under the time; empty for none.
var caption: String = "":
	set(value):
		caption = value
		queue_redraw()

var _timer: GameTimer


func _init() -> void:
	custom_minimum_size = Vector2(96, 104)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Shows `timer` from now on (null: an idle dial).
func track(timer: GameTimer) -> void:
	_timer = timer
	set_process(timer != null)
	queue_redraw()


func tracked() -> GameTimer:
	return _timer


## What the face says right now ("4:59", or "--" with no clock).
func time_text() -> String:
	return GameTimer.format(_timer.time_left()) if _timer != null else "--"


## True in the last LOW_SECONDS of a running clock.
func is_low() -> bool:
	return _timer != null and _timer.is_running() and _timer.time_left() <= LOW_SECONDS


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var crown := minf(size.x, size.y) * CROWN_RATIO * 0.5
	var radius := minf(size.x, size.y - crown) / 2.0
	var centre := Vector2(size.x / 2.0, size.y - radius)
	var ring := RING_LOW if is_low() else RING
	# The crown and the little side button, behind the ring.
	draw_rect(Rect2(centre.x - radius * 0.12, centre.y - radius - crown * 0.9, radius * 0.24, crown), ring.darkened(0.15))
	draw_rect(Rect2(centre.x - radius * 0.26, centre.y - radius - crown * 1.25, radius * 0.52, crown * 0.5), ring)
	draw_set_transform(centre, deg_to_rad(42.0))
	draw_rect(Rect2(-radius * 0.08, -radius - crown * 0.55, radius * 0.16, crown * 0.7), ring.darkened(0.15))
	draw_set_transform(Vector2.ZERO)
	# A soft shadow, the ring and the face.
	draw_circle(centre + Vector2(0, radius * 0.06), radius, Color(0, 0, 0, 0.18))
	draw_circle(centre, radius, ring)
	var face := radius * (1.0 - RING_RATIO)
	draw_circle(centre, face, FACE)
	# The wedge for the time that is left.
	if _timer != null:
		var fraction := _timer.fraction_left()
		if fraction > 0.0:
			var points := PackedVector2Array([centre])
			var steps := maxi(ceili(64 * fraction), 2)
			for step in steps + 1:
				var angle := -PI / 2.0 + TAU * fraction * step / steps
				points.append(centre + Vector2(cos(angle), sin(angle)) * face * 0.94)
			draw_colored_polygon(points, WEDGE_PAUSED if _timer.is_paused() else WEDGE)
	draw_arc(centre, face, 0.0, TAU, 64, ring.darkened(0.35), maxf(radius * 0.03, 1.0), true)
	# The time, and the caption under it.
	var font := ScoreStyle.FONT
	var text := time_text()
	var font_size := int(face * (0.62 if text.length() <= 4 else 0.52))
	var ink := RING_LOW if is_low() else INK
	var baseline := centre.y + font_size * 0.36 - (face * 0.12 if caption != "" else 0.0)
	draw_string_outline(font, Vector2(centre.x - face, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, face * 2.0, font_size,
		maxi(roundi(font_size * 0.18), 2), Color(1, 1, 1, 0.85))
	draw_string(font, Vector2(centre.x - face, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, face * 2.0, font_size, ink)
	if caption != "":
		var small := maxi(int(face * 0.22), 9)
		draw_string(get_theme_default_font(), Vector2(centre.x - face, baseline + small * 1.3), caption,
			HORIZONTAL_ALIGNMENT_CENTER, face * 2.0, small, INK.lerp(FACE, 0.3))
