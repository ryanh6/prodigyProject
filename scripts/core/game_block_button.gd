class_name GameBlockButton
extends LiftButton
## A block the player picks from a row (Heavy 13's cube row, HeavyLoadCubeButton). It is a LiftButton like every
## card and tile, so it behaves the same way: it rises a little under the mouse and pops up when chosen. Its picture
## (`art`) is the game's GameBlock, the same block that stands on the board, so the two always look alike.
##
##   size      `set_block_height(h)`: the block is h tall; the button adds the head-room the rise needs
##   value     `show_value(value, tint)`; `value` reads it back
##   spent     `set_spent(true)`: dimmed, put down, and it can't be used
##   pickable  `set_pickable(true)`: clickable, with the slow white pulse
##
## Builds its own picture, so `GameBlockButton.new()` works without a scene. A subclass returns its game's block
## from `_make_block()` and adds only what is truly its own. Emits `block_pressed(value)` and never changes game state.

signal block_pressed(value: int)

## How tall the block is drawn when nobody says.
const DEFAULT_HEIGHT := 50.0

## The block it shows, which moves and grows when the button rises.
var art: GameBlock
var block_height: float = 0.0

var value: int:
	get:
		return art.value


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	art = _make_block()
	art.name = "Art"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(art)


## The block this button shows. A subclass returns its game's block.
func _make_block() -> GameBlock:
	return GameBlock.new()


func _lift_art() -> Control:
	return art


func _ready() -> void:
	super._ready()
	if block_height <= 0.0:
		set_block_height(DEFAULT_HEIGHT)
	pressed.connect(func() -> void: block_pressed.emit(art.value))


## Sizes the button: the block `height` tall, plus the head-room it rises into.
func set_block_height(height: float) -> void:
	block_height = height
	set_picture_size(GameBlock.size_for(height, art.aspect))


func show_value(block_value: int, tint: Color = Color.TRANSPARENT) -> void:
	art.show_block(block_value, tint)


## A spent block (already played) is dimmed, put down and can't be used.
func set_spent(spent: bool) -> void:
	disabled = spent
	art.set_dimmed(spent)
	if spent and selected:
		set_selected(false)


func is_spent() -> bool:
	return art.is_dimmed()


## Clickable, with the slow white pulse. Off: not clickable.
func set_pickable(on: bool) -> void:
	disabled = not on
	art.set_pickable(on)


## The block's rectangle on screen at rest (without its head-room, not raised): where a flying copy starts or lands.
func block_global_rect() -> Rect2:
	var room := maxf(_headroom, 0.0)
	return get_global_transform() * Rect2(Vector2(0.0, room), Vector2(size.x, size.y - room))
