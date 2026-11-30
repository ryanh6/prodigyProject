class_name EquationTargetPanel
extends VBoxContainer
## The two plaques on the left of the stands, one over the other, as on the show: TARGET (the number the tower must make) and FLOORS (how many blocks
## it must have). Each is a dark ribbon with its title over a dusty-rose plate with the number. Shows what it is given.

@onready var target_label: Label = %TargetNumber
@onready var height_label: Label = %HeightNumber
@onready var target_plate: PanelContainer = %TargetPlate
@onready var height_plate: PanelContainer = %HeightPlate

const NUMBER_SIZE := 46
const TITLE_SIZE := 14
## How far above the baseline the middle of the score font's (old-style) digits sits, as a fraction of the font size.
## The font's ascent is far taller than its digits, so a plain centred Label leaves a band of empty plate over the
## number; the number is placed by hand instead so the digits themselves sit in the middle of the plate.
const DIGIT_MIDDLE := 0.27


func _ready() -> void:
	for ribbon: PanelContainer in [%TargetRibbon, %HeightRibbon]:
		ribbon.add_theme_stylebox_override("panel", _box(EquationTowerStyle.PLAQUE_RIBBON, 4))
	for plate: PanelContainer in [target_plate, height_plate]:
		plate.add_theme_stylebox_override("panel", _box(EquationTowerStyle.PLAQUE_PLATE, 6))
	for title: Label in [%TargetTitle, %HeightTitle]:
		title.add_theme_font_size_override("font_size", TITLE_SIZE)
		title.add_theme_color_override("font_color", Color("#f3e6ee"))
	for number: Label in [target_label, height_label]:
		number.add_theme_font_override("font", ScoreStyle.FONT)
		number.add_theme_font_size_override("font_size", NUMBER_SIZE)
		number.add_theme_color_override("font_color", Color.WHITE)
		number.add_theme_color_override("font_outline_color", Color(0.18, 0.08, 0.14, 0.9))
		number.add_theme_constant_override("outline_size", 8)
	for box: Control in [%TargetBox, %HeightBox]:
		box.resized.connect(_place_numbers)
	_place_numbers()


func show_target(target: int, floors: int) -> void:
	target_label.text = str(target)
	height_label.text = "%d" % floors
	_place_numbers()


## Centres each number's digits (not its line box) in its plate.
func _place_numbers() -> void:
	for label: Label in [target_label, height_label]:
		var box := label.get_parent() as Control
		var font := label.get_theme_font("font")
		var baseline := font.get_ascent(NUMBER_SIZE)
		label.size = Vector2(box.size.x, label.get_minimum_size().y)
		label.position = Vector2(0, round(box.size.y / 2.0 - baseline + NUMBER_SIZE * DIGIT_MIDDLE))


## Both plates swell and settle (a new round).
func pop() -> void:
	Motion.pop(target_plate)
	Motion.pop(height_plate)


func _box(fill: Color, pad: int) -> StyleBoxFlat:
	var style := EquationTowerStyle.flat(fill, fill.darkened(0.35), 2, 3, pad)
	style.shadow_color = Color(0, 0, 0, 0.25)
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 2)
	return style
