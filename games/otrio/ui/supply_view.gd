class_name OtrioSupplyView
extends HBoxContainer
## The rings of one colour a player still has: a small, a medium and a large ring (OtrioRing chips, drawn at their
## true sizes relative to each other) with how many of each are left under them. The same component is a seat's hand
## in the player strip (small, passive) and the picker in the turn column (large, clickable). It shows what it is told
## and reports which size was clicked; it never decides what may be played.
##
##   show_stock(colour, [small, medium, large])   a size with none left is faded
##   set_choosable([sizes])                       these rings take the click (they swell under the mouse); [] none
##   set_selected(size)                           the gold outline on that ring (-1: none)
##   size_chosen(size)                            a choosable ring was clicked

signal size_chosen(size: int)

## How tall the large ring is; the others are their true size against it.
var ring_height: float = 26.0:
	set(value):
		ring_height = value
		_layout()
## Show "x3" under each ring.
var show_counts: bool = true:
	set(value):
		show_counts = value
		for label in counts:
			label.visible = value
var count_font_size: int = 12:
	set(value):
		count_font_size = value
		for label in counts:
			label.add_theme_font_size_override("font_size", value)

var colour: int = 0
var chips: Array[OtrioRing] = []
var counts: Array[Label] = []
var slots: Array[CenterContainer] = []
var _left: Array = [0, 0, 0]


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 4)
	for ring_size in OtrioBoard.SIZES:
		var column := VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		add_child(column)
		var slot := CenterContainer.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(slot)
		slots.append(slot)
		var chip := OtrioRing.new()
		chip.show_ring(0, ring_size)
		chip.pressed.connect(func() -> void: size_chosen.emit(ring_size))
		slot.add_child(chip)
		chips.append(chip)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", count_font_size)
		label.add_theme_color_override("font_color", OtrioStyle.INK)
		label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.85))
		label.add_theme_constant_override("outline_size", 3)
		column.add_child(label)
		counts.append(label)
	_layout()


func _layout() -> void:
	for ring_size in OtrioBoard.SIZES:
		var slot_side := ring_height * 1.12   # a little room for the swell and the outline
		slots[ring_size].custom_minimum_size = Vector2(slot_side, slot_side)
		chips[ring_size].chip_height = roundf(ring_height * OtrioStyle.OUTER[ring_size] / OtrioStyle.OUTER[OtrioBoard.LARGE])


func show_stock(ring_colour: int, left: Array) -> void:
	colour = ring_colour
	_left = left.duplicate()
	for ring_size in OtrioBoard.SIZES:
		chips[ring_size].show_ring(ring_colour, ring_size)
		chips[ring_size].enabled = int(left[ring_size]) > 0
		counts[ring_size].text = "x%d" % int(left[ring_size])
		counts[ring_size].modulate.a = 1.0 if int(left[ring_size]) > 0 else 0.45


func shown_stock() -> Array:
	return _left.duplicate()


func set_choosable(sizes: Array) -> void:
	for ring_size in OtrioBoard.SIZES:
		chips[ring_size].clickable = sizes.has(ring_size)


func choosable() -> Array:
	var list: Array = []
	for ring_size in OtrioBoard.SIZES:
		if chips[ring_size].clickable:
			list.append(ring_size)
	return list


func set_selected(ring_size: int) -> void:
	for each in OtrioBoard.SIZES:
		chips[each].selected = each == ring_size


func chip(ring_size: int) -> OtrioRing:
	return chips[ring_size]
