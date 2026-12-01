class_name DieView
extends Control
## Draws one face of a Die (the dice roll overlay's die; anything else that wants to show a die can use it too).
## Set `die` and `face`; it redraws itself. It turns and squashes about its centre.

var die: Die = Die.d6():
	set(value):
		die = value if value != null else Die.d6()
		queue_redraw()
## The face showing, 0 .. die.sides - 1.
var face: int = 0:
	set(value):
		face = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(func() -> void: pivot_offset = size / 2.0)


func _draw() -> void:
	die.draw_face(self, Rect2(Vector2.ZERO, size), face)
