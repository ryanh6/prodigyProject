class_name GradationSlotView
extends Button
## One of the two places in the middle where a player's tile goes: an empty outline, then the tile face down
## (its colour), and once the round is decided, face up (its number; Gradation reveals every round).

const BORDER_COLOR := Color(0.62, 0.45, 0.2, 0.9)

var color: StringName = &""
var number: int = -1
var _pulse: Tween
var frame: Panel
var art: TextureRect


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(130, 170)
	frame = Panel.new()
	frame.name = "Frame"
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	art = TextureRect.new()
	art.name = "Art"
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.offset_left = 8
	art.offset_top = 8
	art.offset_right = -8
	art.offset_bottom = -8
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.pivot_offset = Vector2.ZERO
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(art)


func _ready() -> void:
	UiUtil.clear_button_styles(self)
	var outline := StyleBoxFlat.new()
	outline.bg_color = Color(0, 0, 0, 0.18)
	outline.border_color = BORDER_COLOR
	outline.set_border_width_all(3)
	outline.set_corner_radius_all(12)
	frame.add_theme_stylebox_override("panel", outline)
	art.resized.connect(func() -> void: art.pivot_offset = art.size / 2.0)


func show_empty() -> void:
	color = &""
	number = -1
	art.texture = null
	art.scale = Vector2.ONE


## The tile face down (`number` -1) or face up.
func show_tile(new_color: StringName, new_number: int = -1) -> void:
	color = new_color
	number = new_number
	art.texture = GradationTileArt.face(new_color, new_number) if new_number >= 0 else GradationTileArt.hidden(new_color)


## Turns the tile over to show its number (the round's reveal).
func reveal(new_number: int) -> void:
	if color == &"" or new_number < 0 or number == new_number:
		return
	var change := func() -> void: show_tile(color, new_number)
	if not is_inside_tree():
		change.call()
		return
	art.pivot_offset = art.size / 2.0
	await Motion.flip(art, ^"scale:x", change, Motion.TILE_FLIP_TIME).finished
	art.scale = Vector2.ONE


func set_pulsing(active: bool) -> void:
	if _pulse != null:
		_pulse.kill()
		_pulse = null
	frame.modulate.a = 1.0
	if active:
		_pulse = Motion.blink(frame, 0.4, 0.55)


func has_tile() -> bool:
	return art.texture != null


## Where a tile sits inside the slot, on screen.
func tile_global_rect() -> Rect2:
	return GameTile.fit_rect(art.get_global_rect(), GradationTileArt.ASPECT)
