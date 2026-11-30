class_name TurnTimerBar
extends Control
## A turn clock drawn as a line hugging the bottom edge of the screen: it starts the full width (left to right) and
## shrinks towards the left as the time runs out, so at half the time left it reaches halfway. It turns red in the
## last LOW_SECONDS. Any game with a turn timer can use it:
##
##     var bar := TurnTimerBar.new()
##     add_child(bar)              # it pins itself along the bottom of its parent (a full-screen game screen)
##     bar.track(turn_clock)       # a GameTimer; track(null) hides it
##
## It only draws: the clock (GameTimer) and what happens when it runs out are the screen's.

const THICKNESS := 8.0
const COLOR := Color("#f2c14e")
const COLOR_LOW := Color("#e0262e")
const LOW_SECONDS := 10

var _timer: GameTimer


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 90
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 0.0
	offset_right = 0.0
	offset_top = -THICKNESS
	offset_bottom = 0.0


## Draws `timer` (a GameTimer), or nothing (null). It shows while the clock is running, paused or not.
func track(timer: GameTimer) -> void:
	_timer = timer
	_refresh()


func tracked() -> GameTimer:
	return _timer


## How much of the width the line covers now: 1.0 full, 0.0 none (or no clock).
func fraction() -> float:
	return _timer.fraction_left() if _timer != null and _timer.is_running() else 0.0


## True in the last LOW_SECONDS of a running clock.
func is_low() -> bool:
	return _timer != null and _timer.is_running() and _timer.time_left() <= LOW_SECONDS


## The line's rectangle, in this control's coordinates.
func bar_rect() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(size.x * fraction(), size.y))


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	var showing := _timer != null and is_instance_valid(_timer) and _timer.is_running()
	if showing != visible:
		visible = showing
	if showing:
		queue_redraw()


func _draw() -> void:
	var rect := bar_rect()
	if rect.size.x <= 0.0:
		return
	draw_rect(rect, COLOR_LOW if is_low() else COLOR)
