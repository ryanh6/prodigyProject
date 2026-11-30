class_name HeavyLoadScaleView
extends Control
## One scale: a carved pedestal in its colour (assets/scales/scale_<colour>.png) with the number
## cubes stacked on its slab, oldest at the bottom, in two columns. While the player whose turn
## it is may put their cube here, the pedestal flashes white slowly and the whole scale is
## clickable (`chosen`). Cube views are created here and reused
## between refreshes.

signal chosen(color: String)

const CUBE_SCENE: PackedScene = preload("res://games/heavy_load_13/scenes/cube_view.tscn")
const ART_DIR := "res://games/heavy_load_13/assets/scales/"

## The pedestal art (width / height of the trimmed picture).
const ART_ASPECT := 475.0 / 480.0
## Where the cubes stand, as a fraction of the pedestal's height measured down from its top:
## the middle of the slab's lit top surface.
const SLAB_FLOOR := 0.075
## The pedestal never takes more than this share of the control's height, so there is always
## room above the slab for a stack of cubes.
const MAX_PEDESTAL_SHARE := 0.56
## The pedestal is drawn at this fraction of the size the two limits above allow. Lower it for
## smaller platforms (more table showing around them), raise it for bigger ones.
const PEDESTAL_SCALE := 0.85
## Empty space kept under the pedestal, so it stands well clear of the player names below.
const BOTTOM_GAP := 32.0
## Cubes: tallest allowed, smallest allowed, the gap between the columns, and how far apart
## stacked cubes are as a fraction of a cube's height (the next cube sits on the one below's top).
const MAX_CUBE_H := 80.0
const MIN_CUBE_H := 18.0
## The right column's cubes overlap the left column's by this fraction of a cube's width, so they
## hide the left cubes' right-hand depth face and the pair looks attached.
const COLUMN_OVERLAP := 0.12
const STACK_PITCH := 0.86
## How much of the slab's width the two cube columns may use.
const SLAB_USE := 0.84
## Seconds for each half of the "place here" pulse (slow), and how white the pedestal gets.
const FLASH_HALF_PERIOD := 1.0
const FLASH_PEAK := 0.55

## Which scale this is (set in game_screen.tscn).
@export var scale_color: String = "red"

@onready var cubes_box: Control = %Cubes
var clickable: bool = false
var _cube_views: Array[HeavyLoadCube] = []
var _cube_ids: Array[int] = []   # the id of the cube each view shows (same order as _cube_views)
var _held: Dictionary = {}   # cube id -> true: kept out of sight because the cube is still in the air
var _shown_once: bool = false
var _pulse: Tween
var _pulse_material: ShaderMaterial
static var _textures: Dictionary = {}   # colour -> Texture2D, null when missing


func _ready() -> void:
	resized.connect(_on_resized)
	_layout_cubes()


func _on_resized() -> void:
	_layout_cubes()
	queue_redraw()


## `model` is what is on the scale; `can_place` is whether the viewing player may put their cube
## here right now (flashes and accepts clicks).
func show_scale(model: HeavyLoadScale, limit: int, can_place: bool) -> void:
	var added := 0
	while _cube_views.size() > model.size():
		var extra: HeavyLoadCube = _cube_views.pop_back()
		cubes_box.remove_child(extra)
		extra.queue_free()
	while _cube_views.size() < model.size():
		var fresh := CUBE_SCENE.instantiate() as HeavyLoadCube
		cubes_box.add_child(fresh)
		_cube_views.append(fresh)
		added += 1
	_cube_ids.clear()
	for index in model.size():
		var cube: Dictionary = model.cubes[index]
		var owner_id := int(cube["owner"])
		_cube_ids.append(int(cube["id"]))
		_cube_views[index].show_cube(int(cube["weight"]), PlayerInfo.color(owner_id))
		if _held.has(int(cube["id"])):
			_cube_views[index].modulate.a = 0.0
	_layout_cubes()
	if _shown_once:
		for index in range(_cube_views.size() - added, _cube_views.size()):
			if not _held.has(_cube_ids[index]):
				_cube_views[index].put_down()
	_shown_once = true
	_set_clickable(can_place)


# --- Cubes in the air ---------------------------------------------------------------------
# The screen flies a cube to (or away from) a scale itself. While a cube is in the air the scale
# keeps it out of sight; the screen asks for where it rests, and lets it land.

## Keeps cube `id` invisible (whenever it is, or shows up, on this scale) until it lands or is released.
func hold_cube(id: int) -> void:
	_held[id] = true
	var index := _cube_ids.find(id)
	if index >= 0:
		_cube_views[index].modulate.a = 0.0


## Where the cube is drawn, in global coordinates, or an empty rect if it is not on this scale.
func cube_rect(id: int) -> Rect2:
	var index := _cube_ids.find(id)
	return _cube_views[index].get_global_rect() if index >= 0 else Rect2()


## Where a cube is when it lets go above its place: one drop height above where it rests.
func landing_rect(id: int) -> Rect2:
	var rect := cube_rect(id)
	rect.position.y -= rect.size.y * HeavyLoadCube.DROP_HEIGHT
	return rect


## A held cube arrives: it appears above its place and drops onto the platform.
func land_cube(id: int) -> void:
	_held.erase(id)
	var index := _cube_ids.find(id)
	if index >= 0:
		_cube_views[index].put_down(false)


## Everything held comes back into view at once (the flights it was waiting for are over or cancelled).
func release_all() -> void:
	_held.clear()
	for view in _cube_views:
		if not view.is_dropping():
			view.modulate.a = 1.0


## A collapse: the scale flushes red and fades back.
func flash() -> void:
	modulate = Color(1.7, 0.7, 0.7)
	Motion.tween(self).tween_property(self, "modulate", Color.WHITE, 0.8)


## The y of the top of the pedestal: the slab's top surface starts here.
func plate_top() -> float:
	return _pedestal_rect().position.y


## Where the pedestal is drawn: centred, BOTTOM_GAP above the control's bottom edge, at
## PEDESTAL_SCALE of the largest size the control allows.
func _pedestal_rect() -> Rect2:
	var height := minf(size.x / ART_ASPECT, size.y * MAX_PEDESTAL_SHARE) * PEDESTAL_SCALE
	var width := height * ART_ASPECT
	return Rect2((size.x - width) / 2.0, size.y - BOTTOM_GAP - height, width, height)


## The pedestal picture for a colour, loaded once. Null if it is missing or not imported yet.
static func art(for_color: String) -> Texture2D:
	if not _textures.has(for_color):
		var path := ART_DIR + "scale_%s.png" % for_color
		_textures[for_color] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _textures[for_color]


# --- Cubes ------------------------------------------------------------------------------

## Two columns, filled left then right, row by row from the slab up. The cubes shrink when the
## stack would otherwise be taller than the space above the slab.
func _layout_cubes() -> void:
	if cubes_box == null:
		return
	var count := _cube_views.size()
	var rows := maxi(ceili(count / 2.0), 1)
	var pedestal := _pedestal_rect()
	var floor_y := pedestal.position.y + pedestal.size.y * SLAB_FLOOR
	var by_height := (floor_y - 2.0) / (1.0 + STACK_PITCH * (rows - 1))
	var by_width := (pedestal.size.x * SLAB_USE / (2.0 - COLUMN_OVERLAP)) / HeavyLoadCube.ASPECT
	var cube_h := clampf(minf(by_height, by_width), MIN_CUBE_H, MAX_CUBE_H)
	var cube_size := HeavyLoadCube.size_for_height(cube_h)
	var column_step := cube_size.x * (1.0 - COLUMN_OVERLAP)
	var left := (size.x - (cube_size.x + column_step)) / 2.0
	for index in count:
		var column := index % 2
		var row := floori(index / 2.0)
		var view := _cube_views[index]
		view.size = cube_size
		view.position = Vector2(left + column * column_step,
			floor_y - cube_size.y - row * cube_size.y * STACK_PITCH)
		view.z_index = row   # a cube sits in front of the one it rests on


# --- Pedestal ---------------------------------------------------------------------------

func _draw() -> void:
	var pedestal := _pedestal_rect()
	# Soft shadow on the table.
	draw_set_transform(Vector2(size.x / 2.0, pedestal.end.y - 2.0), 0.0, Vector2(1.0, 0.1))
	draw_circle(Vector2.ZERO, pedestal.size.x * 0.46, Color(0, 0, 0, 0.22))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var texture := art(scale_color)
	if texture != null:
		draw_texture_rect(texture, pedestal, false)
	else:   # art not imported yet: a plain block in the scale's colour
		var base: Color = HeavyLoadStyle.SCALE_COLORS[scale_color]
		draw_style_box(HeavyLoadStyle.flat(base, base.darkened(0.5), 2, 6, 0), pedestal)


# --- Click and flash --------------------------------------------------------------------

func _set_clickable(value: bool) -> void:
	if value == clickable:
		return
	clickable = value
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if value else Control.CURSOR_ARROW
	_set_pulse(value)


func _gui_input(event: InputEvent) -> void:
	if clickable and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		chosen.emit(scale_color)


## Only the pedestal flashes: the material applies to this control's own drawing, not the cubes.
func _set_pulse(on: bool) -> void:
	if _pulse != null:
		_pulse.kill()
		_pulse = null
	if not on:
		material = null
		return
	if _pulse_material == null:
		_pulse_material = Fx.flash_material(true)   # the table shadow is pure black: keep it
	material = _pulse_material
	_pulse = Motion.pulse(self, _pulse_material, FLASH_PEAK, FLASH_HALF_PERIOD)
