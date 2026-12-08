class_name RoundOverlay
extends Control
## "Player 1 wins the round!" with a click-anywhere-to-continue prompt.
## Used for both round results and the final match result.

signal continue_requested

## Ignore clicks for a moment after showing, so a click meant for the last
## move can't skip the result by accident.
const CLICK_GRACE_MS: int = 450

## On: `show_message` shows nothing (a replay shows the table alone, with no intros or results over it).
static var suppressed: bool = false

var _accept_clicks_after: int = 0
var _blink: Tween

@onready var title_label: Label = %TitleLabel
@onready var detail_label: Label = %DetailLabel
@onready var hint_label: Label = %HintLabel


func show_message(title: String, detail: String, hint: String) -> void:
	if suppressed:
		dismiss()
		return
	title_label.text = title
	detail_label.text = detail
	hint_label.text = hint
	# Keep long titles on screen in narrow (portrait) windows.
	title_label.add_theme_font_size_override("font_size", int(clampf(size.x * 0.045, 28.0, 56.0)))
	detail_label.add_theme_font_size_override("font_size", int(clampf(size.x * 0.024, 18.0, 30.0)))
	hint_label.add_theme_font_size_override("font_size", int(clampf(size.x * 0.02, 18.0, 24.0)))
	_accept_clicks_after = Time.get_ticks_msec() + CLICK_GRACE_MS
	visible = true

	if _blink != null:
		_blink.kill()
	hint_label.modulate.a = 1.0
	_blink = Motion.blink(hint_label)


func dismiss() -> void:
	if _blink != null:
		_blink.kill()
		_blink = null
	visible = false


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if Time.get_ticks_msec() >= _accept_clicks_after:
			continue_requested.emit()
