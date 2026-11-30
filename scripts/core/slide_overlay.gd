class_name SlideOverlay
extends Control
## A full-screen overlay (pause menu, card draft, ...) that drops in from the top of the
## screen when opened and slides back up when closed. Extend this instead of Control and
## open or close the overlay with open() / close(), never by setting `visible` directly.
##
## While it slides out the node stays `visible` (it has to be drawn), so ask is_open() when
## you want to know whether the overlay is logically up.

signal opened   ## The slide in has finished.
signal closed   ## The slide out has finished and the overlay is hidden.

const SLIDE_IN_TIME: float = 0.35
const SLIDE_OUT_TIME: float = 0.28

var _closing: bool = false
var _slide: Tween


## True from the moment open() is called until close() is called.
func is_open() -> bool:
	return visible and not _closing


## Drops the overlay in from the top. Does nothing if it is already open.
func open(animated: bool = true) -> void:
	if is_open():
		return
	_stop_slide()
	_closing = false
	if not visible:
		position.y = -_slide_distance()   # start fully above the screen
		visible = true
	if not animated or not is_inside_tree():
		position.y = 0.0
		opened.emit()
		return
	_slide = Motion.tween(self).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_property(self, "position:y", 0.0, SLIDE_IN_TIME)
	_slide.tween_callback(opened.emit)


## Slides the overlay back up. animated = false hides it on the spot (for example when
## the whole screen is being swapped out).
func close(animated: bool = true) -> void:
	if not visible:
		return
	if not animated or not is_inside_tree():
		_finish_close()
		return
	if _closing:
		return
	_closing = true
	_stop_slide()
	_slide = Motion.tween(self).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_slide.tween_property(self, "position:y", -_slide_distance(), SLIDE_OUT_TIME)
	_slide.tween_callback(_finish_close)


func _finish_close() -> void:
	_stop_slide()
	_closing = false
	visible = false
	position.y = 0.0
	closed.emit()


func _stop_slide() -> void:
	if _slide != null:
		_slide.kill()
		_slide = null


func _slide_distance() -> float:
	return maxf(size.y, get_viewport_rect().size.y)
