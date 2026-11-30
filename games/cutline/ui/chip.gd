class_name CutlineChip
extends PlayingCard
## One card sitting in a group: a PlayingCard (so it pops, flips and travels like every card) drawn with the card
## artwork (CutlineCards). While the round is being played it is FACE DOWN: the back is in the colour of whoever
## placed it, with their icon, and the number is hidden (its owner may be shown it on the back so they remember
## what they played). Once the round is turned over it shows the number and, after the count, whether it survived
## (a green or red outline and a "+n" / "cut" tag). A group makes one chip per slot it holds, so an empty slot is a
## chip too (drawn faint). It only shows what it is told; the group view decides what that is. Clicks go through
## to the group.

enum State { EMPTY, PLACED, REGISTERED, CUT, HIDDEN }

## Card height; the size is PlayingCard.size_for(HEIGHT).
const HEIGHT := 68.0
const SIZE := Vector2(48, 68)
## The owner's icon is drawn big, across nearly the whole card, over the artwork. Face down it is solid (it is
## what says whose card it is); face up it is faint so the number printed on the card still reads through it.
const ICON_ALPHA_BACK := 1.0
const ICON_ALPHA_BACK_PEEK := 0.5  # the owner's own number is drawn over it
const ICON_ALPHA_FACE := 0.3
const CUT_TINT := Color(0.72, 0.72, 0.72, 0.62)
## The empty slot a selected card would go into (CutlineGroupView.set_targetable): drawn a little stronger than a
## plain empty slot and pulsing slowly white (Motion.pulse, the project's "you can pick this" flash).
const TARGET_FILL := Color(0.17, 0.1, 0.05, 0.24)
const TARGET_BORDER := Color(0.17, 0.1, 0.05, 0.6)
const TARGET_PEAK := 0.9

var owner_icon: TextureRect
var value_label: Label
var status_label: Label

var state: State = State.EMPTY
## The card's placement number this round (-1 for an empty slot).
var order: int = -1

var _target: bool = false
var _target_material: ShaderMaterial
var _target_pulse: Tween


func _init() -> void:
	super._init()
	reserve_headroom = false
	disabled = true
	var icon_margin := MarginContainer.new()
	icon_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_margin.add_theme_constant_override("margin_left", 4)
	icon_margin.add_theme_constant_override("margin_top", 22)
	icon_margin.add_theme_constant_override("margin_right", 4)
	icon_margin.add_theme_constant_override("margin_bottom", 1)
	overlay.add_child(icon_margin)
	owner_icon = TextureRect.new()
	owner_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	owner_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_margin.add_child(owner_icon)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	overlay.add_child(box)
	value_label = Label.new()
	value_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_label.add_theme_font_size_override("font_size", 22)
	box.add_child(value_label)
	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 14)
	box.add_child(status_label)
	set_card_height(HEIGHT)


func _ready() -> void:
	super._ready()
	show_empty()


func show_empty() -> void:
	state = State.EMPTY
	order = -1
	owner_icon.visible = false
	value_label.text = ""
	value_label.visible = true
	status_label.text = ""
	_style_status(false)
	modulate = Color.WHITE
	value_label.add_theme_color_override("font_color", CutlineStyle.INK)
	set_mark_outline(Color(0, 0, 0, 0))
	super.show_empty()


## A face-down card: `entry` says who placed it and when, `avatar` is their owner_icon. `peek` is the number to show
## on the back (the viewer's own card), or 0 for none.
func show_hidden(entry: Dictionary, avatar: Texture2D, peek: int = 0) -> void:
	state = State.HIDDEN
	order = int(entry["order"])
	owner_icon.visible = true
	owner_icon.texture = avatar
	owner_icon.modulate.a = ICON_ALPHA_BACK_PEEK if peek > 0 else ICON_ALPHA_BACK
	modulate = Color.WHITE
	# The number (the owner's own card only) sits on the back as a large white figure with a dark outline.
	value_label.visible = peek > 0
	value_label.text = str(peek) if peek > 0 else "?"
	value_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.97))
	value_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	value_label.add_theme_constant_override("outline_size", 5)
	# Just the number, in the middle of the card: no tag under it.
	status_label.text = ""
	_style_status(false)
	set_mark_outline(Color(0, 0, 0, 0))
	show_back(CutlineCards.back(int(entry["seat"])))


## True while the card is face down.
func is_hidden() -> bool:
	return state == State.HIDDEN


## `entry` is a CutlineGroup entry; `avatar` is the placing player's owner_icon.
func show_card(entry: Dictionary, avatar: Texture2D, new_state: State) -> void:
	state = new_state
	order = int(entry["order"])
	owner_icon.visible = true
	owner_icon.texture = avatar
	owner_icon.modulate.a = ICON_ALPHA_FACE
	var face := CutlineCards.face(int(entry["seat"]), int(entry["value"]))
	# The artwork shows the number itself; the label only keeps it readable to anything that asks for it.
	value_label.text = str(int(entry["value"]))
	value_label.visible = face == null
	value_label.remove_theme_color_override("font_outline_color")
	value_label.remove_theme_constant_override("outline_size")
	modulate = Color.WHITE
	value_label.add_theme_color_override("font_color", CutlineStyle.INK)
	match new_state:
		State.REGISTERED:
			status_label.text = "+%d" % int(entry["points"])
			status_label.add_theme_color_override("font_color", Color.WHITE)
			_style_status(true, CutlineStyle.GOOD)
			set_mark_outline(CutlineStyle.GOOD)
		State.CUT:
			status_label.text = "cut"
			status_label.add_theme_color_override("font_color", Color.WHITE)
			_style_status(true, CutlineStyle.BAD)
			set_mark_outline(CutlineStyle.BAD)
			modulate = CUT_TINT
		_:
			status_label.text = ""
			_style_status(false)
			set_mark_outline(Color(0, 0, 0, 0))
	show_face(face)


## Turns the card over to show it face up (the shared PlayingCard flip).
func flip_to_card(entry: Dictionary, avatar: Texture2D, new_state: State) -> void:
	await flip(show_card.bind(entry, avatar, new_state))


## Marks this (empty) slot as where the selected card would go: it pulses slowly white. Off: a plain slot again.
func set_target(on: bool) -> void:
	if on == _target:
		return
	_target = on
	Motion.stop(_target_pulse)
	_target_pulse = null
	if on:
		if _target_material == null:
			_target_material = Fx.flash_material()
		plate.material = _target_material
		if is_inside_tree():
			_target_pulse = Motion.pulse(self, _target_material, TARGET_PEAK)
	else:
		plate.material = null
	_refresh()


func is_target() -> bool:
	return _target


func _refresh() -> void:
	super._refresh()
	if _target and side == CardSide.EMPTY and plate != null:
		plate.add_theme_stylebox_override("panel", _box(TARGET_FILL, TARGET_BORDER, _outline_width()))


## A flying copy of this card showing `entry` face up the way show_card draws it (owner icon and all), sitting on
## this card. Used to slide the cards into counting order.
func make_card_ghost(host: Node, entry: Dictionary, avatar: Texture2D, new_state: State) -> CutlineChip:
	var ghost := make_ghost(host) as CutlineChip
	ghost.show_card(entry, avatar, new_state)
	return ghost


func _new_ghost() -> PlayingCard:
	return CutlineChip.new()


## A small coloured pill behind the status text so it reads over the artwork (`on` false: no pill). The tag takes
## no room when it is empty, so a number on its own sits in the middle of the card.
func _style_status(on: bool, fill: Color = Color(0, 0, 0, 0.6)) -> void:
	status_label.visible = status_label.text != ""
	if on:
		status_label.add_theme_stylebox_override("normal", CutlineStyle.flat(Color(fill, 0.88), Color(0, 0, 0, 0), 0, 6, 1))
	else:
		status_label.remove_theme_stylebox_override("normal")
