class_name FlyingIcon
extends TextureRect
## A character's icon in the air between two places that are not the same node (for example a
## roster seat and a turn column), so the real icon cannot simply be moved. The icon owns the
## flight: it glides with the project's character motion (see Motion), the same timing and curve
## a Middle Race portrait uses, and follows the live position of both ends every frame, so it
## still lands in the right place if the layout shifts mid-flight.
##
## The screen keeps hold of it (add it to a layer above the page), calls `fly()`, and frees it
## when the flight is over.

## Emitted when the flight ends (after `on_landed` has run), so a screen can `await` it.
signal landed

var _glide: Tween
var _on_landed: Callable


func _init() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false   # shown on the flight's first step, once the layout has settled


## True while the icon is on screen in flight.
func in_the_air() -> bool:
	return visible


## Flies from `start_spot` to `end_spot`: each is a Callable returning the global Rect2 where the
## icon is drawn at that end, asked again on every step. `on_takeoff` runs on the first step, when
## the real icon should step out and this copy take over; `on_landed` runs when it arrives. A
## flight started while one is in progress carries on from wherever the icon is now.
## `duration`, `trans` and `ease_type` default to the character glide; long trips pass Motion.TRAVEL_*.
func fly(start_spot: Callable, end_spot: Callable, on_takeoff: Callable, on_landed: Callable,
		duration: float = Motion.GLIDE_TIME, trans: Tween.TransitionType = Motion.GLIDE_TRANS,
		ease_type: Tween.EaseType = Motion.GLIDE_EASE) -> void:
	var resume := visible
	var resume_from := Rect2(global_position, size)
	stop()
	_on_landed = on_landed
	_glide = Motion.glide(self, _step.bind(start_spot, end_spot, resume, resume_from, on_takeoff), duration, trans, ease_type)
	_glide.finished.connect(_arrive)


## Cancels the flight where it is (nothing is called).
func stop() -> void:
	if _glide != null:
		_glide.kill()
		_glide = null


func _step(progress: float, start_spot: Callable, end_spot: Callable, resume: bool,
		resume_from: Rect2, on_takeoff: Callable) -> void:
	if not visible:
		visible = true
		if on_takeoff.is_valid():
			on_takeoff.call()
	var start: Rect2 = resume_from if resume else start_spot.call()
	var end: Rect2 = end_spot.call()
	global_position = start.position.lerp(end.position, progress)
	size = start.size.lerp(end.size, progress)


func _arrive() -> void:
	_glide = null
	visible = false
	if _on_landed.is_valid():
		_on_landed.call()
	landed.emit()
