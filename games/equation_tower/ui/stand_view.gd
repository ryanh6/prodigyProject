class_name EquationStandView
extends Control
## One stand: a pale stone plate with "=" on it, and the stand's blocks stacked on it, bottom first. Blocks are long
## and flat (EquationBlock) and only ever sit on stands. The view shows what it is given and emits intent:
##
##   show_stand(ids, labels, total)   the blocks (bottom first), what each says, and the text after "=" ("" for none)
##   interactive = true               the builder may pick a block up: hovering marks it and everything above it,
##                                    a click emits block_chosen(stand, index)
##   set_selected(index)              that block and everything above it are lifted, outlined in gold (-1: none)
##   set_targetable(true)             the plate pulses slowly white and a click anywhere on the stand emits stand_chosen
##   set_goal_height(n)               a faint line where an n-block tower would end
##   set_result(+1 / -1 / 0)          a finished tower glows green, a failed builder's stands flash red
##
## Animations it owns: `play_flip` (the top blocks lift, squash flat, come back in the reverse order and drop), and,
## for a group flying in from another stand, `hold_blocks` / `landing_rect` / `land_blocks` (the screen flies copies,
## then the real blocks are put down: GameBlock.put_down, the same drop as Heavy 13's cubes). Block views are made here
## and reused.

signal block_chosen(stand: int, index: int)
signal stand_chosen(stand: int)

const BLOCK_SCENE: PackedScene = preload("res://games/equation_tower/scenes/block_view.tscn")

## Which stand this is (0-3), set by the screen.
@export var stand_index: int = 0

## Block heights: the tallest, and the smallest a crowded stand shrinks them to.
const MAX_BLOCK_H := 40.0
const MIN_BLOCK_H := 13.0
## Room kept above the top block (for a lifted group), in block heights.
const TOP_ROOM := 0.6
## The plate under the blocks.
const PLATE_H := 30.0
const PLATE_WIDTH_RATIO := 1.24   # of the widest block
const PLATE_FACE := Color("#e9e6e1")
const PLATE_EDGE := Color("#8f887f")
const PLATE_INK := Color(0.25, 0.22, 0.2)
## A chosen group is lifted by this much (block heights).
const CHOSEN_LIFT := 0.28
## The flip: how high the group rises (block heights) before it turns.
const FLIP_RISE := 0.6
const FLIP_RISE_TIME := 0.12
const FLASH_PEAK := 0.55

var interactive: bool = false:
	set(on):
		interactive = on
		if not on:
			_set_hover(-1)
		_update_cursor()
var targetable: bool = false
var selected_index: int = -1

var _ids: Array = []
var _labels: Array = []
var _views: Array[EquationBlock] = []
var _held: Dictionary = {}   # id -> true: kept invisible while a copy of it is in the air
var _hover_index: int = -1
var _total_text: String = ""
var _goal_height: int = 0
var _result: int = 0
var _flip_tween: Tween
var _flip_count: int = 0
var _flip_squash: float = 1.0:
	set(value):
		_flip_squash = value
		_layout()
var _flip_lift: float = 0.0:
	set(value):
		_flip_lift = value
		_layout()
var _pulse: Tween
var _pulse_material: ShaderMaterial
var _flash_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(func() -> void:
		_layout()
		queue_redraw())
	mouse_exited.connect(func() -> void: _set_hover(-1))
	_layout()


# --- What it shows ------------------------------------------------------------------------------------------------

func show_stand(ids: Array, labels: Array, total_text: String = "") -> void:
	_set_ids(ids, labels)
	if total_text != _total_text:
		_total_text = total_text
		queue_redraw()


func blocks() -> Array:
	return _ids.duplicate()


func block_view(index: int) -> EquationBlock:
	return _views[index] if index >= 0 and index < _views.size() else null


func set_selected(index: int) -> void:
	selected_index = index if index >= 0 and index < _ids.size() else -1
	for at in _views.size():
		_views[at].chosen = selected_index >= 0 and at >= selected_index
	_layout()


func set_targetable(on: bool) -> void:
	if on == targetable:
		return
	targetable = on
	_update_cursor()
	Motion.stop(_pulse)
	_pulse = null
	if not on:
		material = null
		return
	if _pulse_material == null:
		_pulse_material = Fx.flash_material(true)
	material = _pulse_material   # only the plate (this control's own drawing) flashes, not the blocks
	_pulse = Motion.pulse(self, _pulse_material, FLASH_PEAK)


func set_goal_height(blocks_high: int) -> void:
	_goal_height = blocks_high
	queue_redraw()


## +1: this stand is the finished tower (it glows green). -1: the builder failed (a red flash). 0: neither.
func set_result(kind: int) -> void:
	_result = kind
	queue_redraw()
	if kind < 0:
		Motion.stop(_flash_tween)
		modulate = Color(1.6, 0.75, 0.75)
		_flash_tween = Motion.tween(self)
		_flash_tween.tween_property(self, "modulate", Color.WHITE, 0.9)
	elif kind == 0:
		Motion.stop(_flash_tween)
		modulate = Color.WHITE


func _set_ids(ids: Array, labels: Array) -> void:
	_ids = ids.duplicate()
	_labels = labels.duplicate()
	while _views.size() > _ids.size():
		var extra: EquationBlock = _views.pop_back()
		remove_child(extra)
		extra.queue_free()
	while _views.size() < _ids.size():
		var fresh := BLOCK_SCENE.instantiate() as EquationBlock
		add_child(fresh)
		_views.append(fresh)
	for index in _ids.size():
		var view := _views[index]
		view.show_piece(int(_ids[index]), String(_labels[index]) if index < _labels.size() else "")
		view.modulate.a = 0.0 if _held.has(int(_ids[index])) else 1.0
		view.hovered = false
		view.chosen = false
	selected_index = -1
	_hover_index = -1
	_layout()


# --- Layout -------------------------------------------------------------------------------------------------------

## The height of every block on this stand right now (they shrink together when the stand is crowded).
func block_height() -> float:
	var count := maxi(_ids.size(), 1)
	var face := EquationBlock.FACE.size.y
	var by_height := (size.y - PLATE_H) / (count * face + (1.0 - face) + TOP_ROOM)
	var by_width := size.x * 0.92 / EquationBlock.ASPECT
	return clampf(minf(minf(by_height, by_width), MAX_BLOCK_H), MIN_BLOCK_H, MAX_BLOCK_H)


## How far apart blocks stack: the height of a block's front face. The art is 3D, so each block sits on the one below
## and covers its top face (only the top block's top face shows).
func block_step() -> float:
	return block_height() * EquationBlock.FACE.size.y


## The y where the front face of the `blocks_high`-th block from the bottom ends (its top face sits above this).
func _stack_y(blocks_high: float) -> float:
	return size.y - PLATE_H - blocks_high * block_step()


func _plate_rect() -> Rect2:
	var widest := minf(size.x * 0.92, MAX_BLOCK_H * EquationBlock.ASPECT)
	var width := minf(widest * PLATE_WIDTH_RATIO, size.x)
	return Rect2((size.x - width) / 2.0, size.y - PLATE_H, width, PLATE_H)


## Where block `index` rests (local coordinates), ignoring lifts and flips.
func _rest_rect(index: int) -> Rect2:
	var h := block_height()
	var block := EquationBlock.size_for_height(h)
	return Rect2((size.x - block.x) / 2.0, _stack_y(index) - h, block.x, h)


func _layout() -> void:
	var count := _views.size()
	if count == 0:
		return
	var h := block_height()
	var lift := h * CHOSEN_LIFT
	var flip_from := count - _flip_count if _flip_count > 0 else count
	var group_top := _stack_y(count) - (h - block_step())
	var group_bottom := _stack_y(flip_from)
	var group_centre := (group_top + group_bottom) / 2.0
	for index in count:
		var rect := _rest_rect(index)
		if selected_index >= 0 and index >= selected_index:
			rect.position.y -= lift
		if index >= flip_from:
			var centre := group_centre + (rect.get_center().y - group_centre) * _flip_squash
			rect.size.y = maxf(h * _flip_squash, 0.5)
			rect.position.y = centre - rect.size.y / 2.0 - _flip_lift
		var view := _views[index]
		view.position = rect.position
		view.size = rect.size
		view.z_index = index


# --- Blocks in the air --------------------------------------------------------------------------------------------

## Keeps these blocks invisible (now, or when they show up here) until they land.
func hold_blocks(ids: Array) -> void:
	for id in ids:
		_held[int(id)] = true
		var index := _ids.find(int(id))
		if index >= 0:
			_views[index].modulate.a = 0.0


## Where block `id` is drawn now (global), or an empty rect if it isn't on this stand.
func block_rect(id: int) -> Rect2:
	var index := _ids.find(id)
	return _views[index].get_global_rect() if index >= 0 else Rect2()


## Where a block lets go above its place: one drop height above where it will rest (global).
func landing_rect(id: int) -> Rect2:
	var index := _ids.find(id)
	if index < 0:
		return Rect2()
	var rect := get_global_transform() * _rest_rect(index)
	rect.position.y -= rect.size.y * GameBlock.DROP_HEIGHT
	return rect


## The held blocks arrive: each appears above its place and drops onto the stand.
func land_blocks(ids: Array) -> void:
	for id in ids:
		_held.erase(int(id))
		var index := _ids.find(int(id))
		if index >= 0:
			_views[index].put_down(false)


## Every block drops in, one after another from the bottom (a fresh deal).
func drop_all(stagger: float = 0.05) -> void:
	for view in _views:
		view.modulate.a = 0.0
	for view in _views.duplicate():
		if not is_instance_valid(view) or not _views.has(view):
			return
		view.put_down(true)
		await Motion.pause(self, stagger)


## Everything held comes back into view (the flights are over or were cancelled).
func release_all() -> void:
	_held.clear()
	for view in _views:
		if not view.is_dropping():
			view.modulate.a = 1.0


# --- Flip ---------------------------------------------------------------------------------------------------------

## The top `count` blocks turn over as one: they rise, squash flat, come back in the reverse order (`ids_after`,
## `labels_after` are the whole stand afterwards) and drop back onto the blocks below. Await it.
func play_flip(ids_after: Array, labels_after: Array, count: int) -> void:
	cancel_animation()
	if not is_inside_tree() or count < 2:
		_set_ids(ids_after, labels_after)
		return
	_flip_count = count
	var half := Motion.BLOCK_FLIP_TIME / 2.0
	_flip_tween = Motion.tween(self)
	_flip_tween.tween_property(self, "_flip_lift", block_height() * FLIP_RISE, FLIP_RISE_TIME) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_flip_tween.tween_property(self, "_flip_squash", 0.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_flip_tween.tween_callback(func() -> void:
		var keep := _flip_count
		_set_ids(ids_after, labels_after)
		_flip_count = keep)
	_flip_tween.tween_property(self, "_flip_squash", 1.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_flip_tween.tween_property(self, "_flip_lift", 0.0, GameBlock.DROP_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await _flip_tween.finished
	_flip_count = 0
	_layout()


func is_flipping() -> bool:
	return _flip_tween != null and _flip_tween.is_valid() and _flip_tween.is_running()


## Stops a flip half way and shows the blocks at rest.
func cancel_animation() -> void:
	Motion.stop(_flip_tween)
	_flip_tween = null
	_flip_count = 0
	_flip_squash = 1.0
	_flip_lift = 0.0


# --- Input --------------------------------------------------------------------------------------------------------

## The block under `local_point`, or -1.
func index_at(local_point: Vector2) -> int:
	for index in range(_views.size() - 1, -1, -1):
		if Rect2(_views[index].position, _views[index].size).has_point(local_point):
			return index
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_set_hover(index_at(event.position) if interactive else -1)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := index_at(event.position) if interactive else -1
		if index >= 0:
			accept_event()
			block_chosen.emit(stand_index, index)
		elif interactive or targetable:
			accept_event()
			stand_chosen.emit(stand_index)


func _set_hover(index: int) -> void:
	if index == _hover_index:
		return
	_hover_index = index
	for at in _views.size():
		_views[at].hovered = index >= 0 and at >= index


func _update_cursor() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if interactive or targetable else Control.CURSOR_ARROW


# --- Drawing ------------------------------------------------------------------------------------------------------

func _draw() -> void:
	var plate := _plate_rect()
	# A finished tower glows.
	if _result > 0 and not _ids.is_empty():
		var top := _rest_rect(_ids.size() - 1)
		var glow := Rect2(top.position.x - 10, top.position.y - 10, top.size.x + 20, plate.position.y - top.position.y + 14)
		draw_style_box(EquationTowerStyle.flat(Color(EquationTowerStyle.GOOD, 0.28), Color(EquationTowerStyle.GOOD, 0.8), 3, 10, 0), glow)
	# Where a tower of the right height ends.
	if _goal_height > 0:
		var y := _stack_y(_goal_height)
		var dash := 6.0
		var x := plate.position.x
		while x < plate.end.x:
			draw_line(Vector2(x, y), Vector2(minf(x + dash, plate.end.x), y), Color(EquationTowerStyle.INK, 0.28), 2.0)
			x += dash * 2.0
	# Shadow, plate, its lit top and the "=".
	draw_set_transform(Vector2(size.x / 2.0, plate.end.y - 3.0), 0.0, Vector2(1.0, 0.12))
	draw_circle(Vector2.ZERO, plate.size.x * 0.5, Color(0, 0, 0, 0.25))
	draw_set_transform(Vector2.ZERO)
	draw_style_box(EquationTowerStyle.flat(PLATE_FACE, PLATE_EDGE, 2, 4, 0), plate)
	draw_rect(Rect2(plate.position + Vector2(3, 3), Vector2(plate.size.x - 6, plate.size.y * 0.22)), Color(1, 1, 1, 0.6))
	var text := "=" if _total_text == "" else "= " + _total_text
	var font := ScoreStyle.FONT
	var font_size := int(PLATE_H * 0.72)
	draw_string(font, Vector2(plate.position.x, plate.position.y + PLATE_H / 2.0 + font_size * 0.36), text,
		HORIZONTAL_ALIGNMENT_CENTER, plate.size.x, font_size, PLATE_INK)
