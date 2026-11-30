class_name SlotView
extends Button
## One of the two places in the middle where a player's chosen tile goes: an
## empty outline until a tile is placed, then a face-down tile (colour only).

const BORDER_COLOR := Color(0.62, 0.45, 0.2, 0.9)

var _pulse: Tween

@onready var frame: Panel = %Frame
@onready var art: TextureRect = %Art


func _ready() -> void:
	UiUtil.clear_button_styles(self)
	focus_mode = Control.FOCUS_NONE
	var outline := StyleBoxFlat.new()
	outline.bg_color = Color(0, 0, 0, 0.18)
	outline.border_color = BORDER_COLOR
	outline.set_border_width_all(3)
	outline.set_corner_radius_all(12)
	frame.add_theme_stylebox_override("panel", outline)


func show_empty() -> void:
	art.texture = null


## A face-down tile (colour only), or its number too when `number` is given (a spectator sees it).
func show_tile(color: StringName, number: int = -1) -> void:
	art.texture = TileArt.face(number) if number >= 0 else TileArt.hidden(color)


## Gently pulses to say "click here to place the selected tile".
func set_pulsing(active: bool) -> void:
	if _pulse != null:
		_pulse.kill()
		_pulse = null
	frame.modulate.a = 1.0
	if active:
		_pulse = Motion.blink(frame, 0.4, 0.55)


func has_tile() -> bool:
	return art.texture != null


## Where a tile sits inside the slot, on screen (the picture is fitted into the slot).
func tile_global_rect() -> Rect2:
	return GameTile.fit_rect(art.get_global_rect(), TileArt.ASPECT)
