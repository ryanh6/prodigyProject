class_name PlayerBadge
extends VBoxContainer
## A player's icon and name, shared by the games. Dims when it isn't their turn.

const ACTIVE_TINT := Color(1, 1, 1, 1)
const INACTIVE_TINT := Color(0.55, 0.55, 0.55, 0.8)

var player_id: int = -1
var _tween: Tween

@onready var icon: TextureRect = %Icon
@onready var name_label: Label = %NameLabel


func set_player(new_player_id: int, display_name: String, texture: Texture2D) -> void:
	player_id = new_player_id
	name_label.text = display_name
	icon.texture = texture


func set_active(active: bool, animate: bool = true) -> void:
	if _tween != null:
		_tween.kill()

	var target_scale := Vector2.ONE * (1.1 if active else 1.0)
	var target_tint := ACTIVE_TINT if active else INACTIVE_TINT
	icon.pivot_offset = icon.size / 2.0

	if not animate:
		icon.scale = target_scale
		modulate = target_tint
		return

	_tween = Motion.tween(self).set_parallel(true)
	_tween.tween_property(icon, "scale", target_scale, 0.2)
	_tween.tween_property(self, "modulate", target_tint, 0.2)


func set_icon_size(pixels: float) -> void:
	icon.custom_minimum_size = Vector2(pixels, pixels)
