class_name LiftButton
extends Button
## A button whose picture "pops up" when it is selected (and a little when the
## mouse is over it): it rises out of its row and grows slightly. Every card (PlayingCard),
## every tile (GameTile) and every block in a pick row (GameBlockButton) is a LiftButton.
##
## The button is made taller than the picture by `lift_height`, which is the
## room the picture needs to rise into. Subclasses say which child is the picture.

## How far a selected picture rises, in pixels. Also the extra height reserved above it.
const LIFT: float = 26.0
## How much bigger a fully raised picture is (0.1 = 10%).
const POP_SCALE: float = 0.1
## A hovered picture rises this fraction of the way.
const HOVER_FRACTION: float = 0.4

@export var lift_height: float = LIFT

## Room reserved above the picture: the lift plus the growth, so a fully raised
## picture never goes past the top of the button. -1 until a size is set.
var _headroom: float = -1.0

var selected: bool = false
var lift: float = 0.0:
	set(value):
		lift = value
		_apply_lift()

var _hovered: bool = false
var _lift_tween: Tween


## The child control that moves and grows. It must fill the button (full-rect anchors).
func _lift_art() -> Control:
	return null


## Whether hovering should raise the picture (tiles/cards that can't be used shouldn't).
func _can_hover() -> bool:
	return not disabled


func _ready() -> void:
	UiUtil.clear_button_styles(self)
	focus_mode = Control.FOCUS_NONE
	mouse_entered.connect(func() -> void: _set_hovered(true))
	mouse_exited.connect(func() -> void: _set_hovered(false))
	var art := _lift_art()
	if art != null:
		art.resized.connect(_update_pivot)
	_apply_lift()


func set_selected(value: bool) -> void:
	selected = value
	_animate_lift()


## The head-room a picture of this height needs above it (so layouts can budget for it).
static func headroom_for(picture_height: float, lift_pixels: float = LIFT) -> float:
	return lift_pixels + POP_SCALE * picture_height if lift_pixels > 0.0 else 0.0


## A button's picture size, plus the head-room it needs.
func set_picture_size(picture_size: Vector2) -> void:
	_headroom = headroom_for(picture_size.y, lift_height)
	custom_minimum_size = Vector2(picture_size.x, picture_size.y + _headroom)
	_apply_lift()


func _set_hovered(value: bool) -> void:
	_hovered = value
	_animate_lift()


func _animate_lift() -> void:
	var target := 0.0
	if selected:
		target = lift_height
	elif _hovered and _can_hover():
		target = lift_height * HOVER_FRACTION
	if _lift_tween != null:
		_lift_tween.kill()
	if not is_node_ready():
		lift = target
		return
	_lift_tween = Motion.tween(self).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_lift_tween.tween_property(self, "lift", target, Motion.LIFT_TIME)


func _apply_lift() -> void:
	var art := _lift_art()
	if art == null:
		return
	var amount := lift if lift_height > 0.0 else 0.0
	var room := _headroom if _headroom >= 0.0 else lift_height
	art.offset_top = room - amount
	art.offset_bottom = -amount
	var raised := amount / lift_height if lift_height > 0.0 else 0.0
	art.scale = Vector2.ONE * (1.0 + POP_SCALE * raised)
	_update_pivot()


func _update_pivot() -> void:
	var art := _lift_art()
	if art != null:
		art.pivot_offset = Vector2(art.size.x / 2.0, art.size.y)   # grow from the bottom centre
