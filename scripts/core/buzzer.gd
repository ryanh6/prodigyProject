class_name Buzzer
extends Control
## THE buzzer: a big round arcade button on a dark housing, for any game where players race to claim something. It sits
## under a player like a hand (`PlayerPanel.add_hand(buzzer)`), so every player has their own.
##
##   set_enabled(on)    may it be hit right now? Off, the cap is greyed and clicks pass through
##   set_lit(on)        this player has the floor (buzzed first, holds the lowest bid...): the cap glows and a halo
##                      pulses round it, whether it can be hit or not
##   hotkey             a key that hits it too (a shared keyboard: 1, 2, 3...; KEY_NONE for none); shown on the housing
##   buzzed             it was hit (click or key) while enabled
##   press()            the press animation alone (a bot or another player's buzz arriving)
##
## The cap is the player's colour when `cap_color` is set, the classic red otherwise. Drawn from the art in
## assets/shared/buzzer (housing + cap), not built from children, so `Buzzer.new()` works without a scene (scenes/core/buzzer.tscn is one on a root). Every timing is in Motion.

signal buzzed

const DEFAULT_COLOR := Color("#d7262e")
const DISABLED_TINT := Color(0.62, 0.6, 0.58)
const DEFAULT_SIZE := Vector2(76, 54)
## How long a press takes each way (how far the cap sinks: ART_PRESS_SINK).
const PRESS_TIME := 0.07
const RELEASE_TIME := 0.16
## The halo round a lit buzzer: how strong it gets, and the time for each half of its pulse.
const GLOW_PEAK := 0.85
const GLOW_LOW := 0.25

@export var cap_color: Color = DEFAULT_COLOR:
	set(value):
		cap_color = value
		queue_redraw()
## A key that hits the buzzer (KEY_NONE: none). Its name is printed on the housing.
@export var hotkey: Key = KEY_NONE:
	set(value):
		hotkey = value
		queue_redraw()

var enabled: bool = false
var lit: bool = false

# Animated values (drawn, never moving the control).
var _press: float = 0.0:
	set(value):
		_press = value
		queue_redraw()
var _glow: float = 0.0:
	set(value):
		_glow = value
		queue_redraw()
var _hovered: bool = false
var _press_tween: Tween
var _glow_tween: Tween


func _init() -> void:
	custom_minimum_size = DEFAULT_SIZE
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_entered.connect(func() -> void:
		_hovered = true
		queue_redraw())
	mouse_exited.connect(func() -> void:
		_hovered = false
		queue_redraw())


func set_enabled(on: bool) -> void:
	enabled = on
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_ARROW
	queue_redraw()


func set_lit(on: bool) -> void:
	if on == lit and (not on or _glow_tween != null):
		return
	lit = on
	Motion.stop(_glow_tween)
	_glow_tween = null
	_glow = 0.0
	if on and is_inside_tree():
		_glow = GLOW_PEAK
		_glow_tween = Motion.blink(self, GLOW_LOW, Motion.PULSE_HALF_PERIOD, GLOW_PEAK, ^"_glow")
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and lit and _glow_tween == null:
		lit = false
		set_lit(true)


## The cap goes down and comes back up. Only the animation: it doesn't emit `buzzed`.
func press() -> void:
	Motion.stop(_press_tween)
	if not is_inside_tree():
		return
	_press_tween = Motion.tween(self)
	_press_tween.tween_property(self, "_press", 1.0, PRESS_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_press_tween.tween_property(self, "_press", 0.0, RELEASE_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Hits the buzzer as a player would (click or key): only while enabled.
func hit() -> void:
	if not enabled:
		return
	press()
	buzzed.emit()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		hit()


func _unhandled_key_input(event: InputEvent) -> void:
	if hotkey == KEY_NONE or not enabled or not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and (key.keycode == hotkey or key.physical_keycode == hotkey):
		get_viewport().set_input_as_handled()
		hit()


# --- Drawing ------------------------------------------------------------------------------------------------------

## The art: the charcoal housing, and the dome cap on its own so it can sink when hit. The white cap is tinted for a
## player colour and for a disabled (greyed) buzzer; the classic red uses the red art as it is.
const BASE_TEXTURE: Texture2D = preload("res://assets/shared/buzzer/buzzer_base.png")
const CAP_TEXTURE: Texture2D = preload("res://assets/shared/buzzer/buzzer_cap.png")
const CAP_WHITE_TEXTURE: Texture2D = preload("res://assets/shared/buzzer/buzzer_cap_white.png")
## Where things are on the art (fractions of its size): the cap's middle and half-size, and the housing's front face.
const ART_CAP_CENTRE := Vector2(0.5, 0.3)
const ART_CAP_RADII := Vector2(0.39, 0.27)
const ART_FACE_Y := 0.79
const ART_FACE_H := 0.22
## How far the cap sinks at the bottom of a press, as a fraction of the art's height.
const ART_PRESS_SINK := 0.06


## The rect the art is drawn in: as big as fits, centred, standing on the bottom edge.
func art_rect() -> Rect2:
	var art := BASE_TEXTURE.get_size()
	var scale_by := minf(size.x / art.x, size.y / art.y)
	var drawn := art * scale_by
	return Rect2(Vector2((size.x - drawn.x) / 2.0, size.y - drawn.y), drawn)


func _draw() -> void:
	var rect := art_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var greyed := not enabled and not lit
	var classic := cap_color.is_equal_approx(DEFAULT_COLOR)
	# A soft shadow under the housing.
	_ellipse(Vector2(rect.get_center().x, rect.end.y - rect.size.y * 0.04),
		Vector2(rect.size.x * 0.47, rect.size.y * 0.07), Color(0, 0, 0, 0.25))
	draw_texture_rect(BASE_TEXTURE, rect, false)
	# The halo of a lit buzzer, behind the cap.
	var cap_centre := rect.position + rect.size * ART_CAP_CENTRE
	var cap_radii := rect.size * ART_CAP_RADII
	if lit and _glow > 0.0:
		for ring in 3:
			var grow := 1.0 + 0.16 * (ring + 1)
			_ellipse(cap_centre, cap_radii * grow,
				Color(cap_color.r, cap_color.g, cap_color.b, 0.22 * _glow / (ring + 1)).lightened(0.3))
	# The cap, sunk by the press, tinted for its state.
	var cap_rect := rect
	cap_rect.position.y += rect.size.y * ART_PRESS_SINK * _press
	var texture := CAP_TEXTURE if classic and not greyed else CAP_WHITE_TEXTURE
	var tint := Color.WHITE if texture == CAP_TEXTURE else cap_color
	if greyed:
		tint = Color(cap_color.r, cap_color.g, cap_color.b).lerp(DISABLED_TINT, 0.65).darkened(0.1)
		tint = tint.lerp(Color.WHITE, 0.25)
	if _hovered and enabled:
		tint = Color(tint.r * 1.18, tint.g * 1.18, tint.b * 1.18, tint.a)
	if lit and _glow > 0.0:
		var boost := 1.0 + 0.25 * _glow
		tint = Color(tint.r * boost, tint.g * boost, tint.b * boost, tint.a)
	draw_texture_rect(texture, cap_rect, false, tint)
	# The hotkey, printed on the front of the housing.
	if hotkey != KEY_NONE:
		var font := get_theme_default_font()
		var face_h := rect.size.y * ART_FACE_H
		var font_size := maxi(int(face_h * 0.6), 9)
		draw_string(font, Vector2(rect.position.x, rect.position.y + rect.size.y * ART_FACE_Y + font_size * 0.35),
			OS.get_keycode_string(hotkey), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size,
			Color(1, 1, 1, 0.75 if enabled else 0.35))


func _ellipse(centre: Vector2, radii: Vector2, colour: Color) -> void:
	if radii.x <= 0.0 or radii.y <= 0.0:
		return
	draw_set_transform(centre, 0.0, Vector2(1.0, radii.y / radii.x))
	draw_circle(Vector2.ZERO, radii.x, colour)
	draw_set_transform(Vector2.ZERO)
