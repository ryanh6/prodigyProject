class_name CutlineGroupView
extends PanelContainer
## One group (A-D) drawn as a row, like the board it is based on: its tile (letter and colour) on the left, a chip
## for each card slot, and the limit on counted value and how many slots are used on the right. While
## drafting the chips are in the order they were placed and FACE DOWN (in their owner's colour; the number is
## shown only to the seat the screen says may see it); after the count they are face up, in counting order
## (highest first), each marked as counted or cut. The group is a click target: it emits `chosen` and nothing
## else; the screen decides whether a click means anything. While it can be chosen there is no box around it:
## the leftmost empty slot (where the card would go) pulses slowly white instead.
##
## `reveal()` plays the end of the round: the cards are turned over in the order they were placed, then
## laid out in counting order and marked one at a time with the running total, emitting `card_counted` for
## each so the screen can update the scores in step.

signal chosen(index: int)
signal card_counted(entry: Dictionary)

const ChipScene: PackedScene = preload("res://games/cutline/scenes/chip.tscn")
## The group's tile (its letter on its colour), A to D.
const TILES: Array[Texture2D] = [
	preload("res://games/cutline/assets/groups/group_a.png"),
	preload("res://games/cutline/assets/groups/group_b.png"),
	preload("res://games/cutline/assets/groups/group_c.png"),
	preload("res://games/cutline/assets/groups/group_d.png"),
]

@onready var badge: PanelContainer = %Badge
@onready var tile: TextureRect = %Tile
@onready var letter_label: Label = %Letter   # hidden: the tile shows the letter (kept as the group's name)
@onready var limit_label: Label = %Limit
@onready var count_label: Label = %Count
@onready var sum_label: Label = %Sum
@onready var chip_box: HFlowContainer = %Chips
@onready var info_box: VBoxContainer = %Info

## The cards turn over one after another at the end of the round, each starting this long after the one before
## (each flip itself is the shared PlayingCard flip, Motion.CARD_FLIP_TIME). Then they slide from the order they
## were placed in into counting order (the shared card flight, Motion.CARD_MOVE_TIME).
const FLIP_STEP: float = 0.07

## The messages the sum line shows during the reveal. Kept short on purpose: the info column is sized to
## the widest text it can ever show, so a long message would leave dead space beside "Limit 23" all game.
const TURNING_TEXT: String = "Turning over..."
const COUNTING_TEXT: String = "Counting..."

var index: int = 0
## Icons by seat (the screen gives the match's icons).
var icons: Array = []

var _chips: Array[CutlineChip] = []
var _targetable: bool = false
var _full: bool = false


func _ready() -> void:
	letter_label.add_theme_color_override("font_color", Color.WHITE)
	limit_label.add_theme_color_override("font_color", CutlineStyle.INK)
	count_label.add_theme_color_override("font_color", CutlineStyle.MUTED)
	_restyle()


func setup(new_index: int, new_icons: Array) -> void:
	index = new_index
	icons = new_icons
	letter_label.text = CutlineGroup.NAMES[new_index]
	tile.texture = TILES[posmod(new_index, TILES.size())]
	_restyle()


## Draws the group. With `show_result` the cards are face up with their verdicts. Without it they are face
## down, even if the model already knows them (the screen uses that to play the end of the round itself):
## `peek_seat` is the one seat whose numbers may be shown on the backs (-1: nobody's), and `open` turns
## everything face up as placed (a spectator or a replay).
func show_group(model: CutlineGroup, show_result: bool, peek_seat: int = -1, open: bool = false) -> void:
	_full = model.is_full()
	limit_label.text = "Limit %d" % model.limit
	count_label.text = "FULL  %d / %d cards" % [model.entries.size(), model.capacity] if _full else "Cards  %d / %d" % [model.entries.size(), model.capacity]
	_ensure_chips(model.capacity)
	if show_result:
		var counted := model.counting_order()
		for position in _chips.size():
			if position < counted.size():
				var entry: Dictionary = counted[position]
				_chips[position].show_card(entry, _icon(int(entry["seat"])), CutlineChip.State.REGISTERED if bool(entry["registered"]) else CutlineChip.State.CUT)
			else:
				_chips[position].show_empty()
		sum_label.text = "Counted %d of %d" % [model.registered_total(), model.limit]
		sum_label.add_theme_color_override("font_color", CutlineStyle.GOOD)
	else:
		for position in _chips.size():
			if position < model.entries.size():
				var entry: Dictionary = model.entries[position]
				if open:
					_chips[position].show_card(entry, _icon(int(entry["seat"])), CutlineChip.State.PLACED)
				else:
					var peek := int(entry["value"]) if int(entry["seat"]) == peek_seat else 0
					_chips[position].show_hidden(entry, _icon(int(entry["seat"])), peek)
			else:
				_chips[position].show_empty()
		sum_label.text = "Cards add up to %d" % model.placed_total() if open else ""
		sum_label.add_theme_color_override("font_color", CutlineStyle.MUTED)
	_restyle()


func set_targetable(on: bool) -> void:
	_targetable = on and not _full
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _targetable else Control.CURSOR_ARROW
	_restyle()


## The slot that pulses while the group can be chosen: the leftmost empty one (-1: none).
func target_position() -> int:
	if not _targetable:
		return -1
	for position in _chips.size():
		if _chips[position].is_empty():
			return position
	return -1


## Reserves room for `slots` chips so the Limit / Cards text starts at the same x in every group (right
## beside the longest row of slots).
func set_slot_columns(slots: int) -> void:
	chip_box.custom_minimum_size.x = maxf(0.0, slots * (CutlineChip.SIZE.x + 6.0) - 6.0)


## Reserves room for the widest line each label in the info column can show, so the board is the same width,
## and stays centred in the same place, however the text changes during the reveal. Each label is measured
## with its own font and size, and there is no minimum beyond that, so the group's outline hugs its content
## and the board is centred on what the player actually sees.
func reserve_info_width() -> void:
	var widest := 0.0
	widest = maxf(widest, _text_width(limit_label, ["Limit 99"]))
	widest = maxf(widest, _text_width(count_label, ["Cards  9 / 9", "FULL  9 / 9 cards"]))
	widest = maxf(widest, _text_width(sum_label, [TURNING_TEXT, COUNTING_TEXT, "Counted 99 of 99", "Cards add up to 99"]))
	info_box.custom_minimum_size.x = ceilf(widest) + 4.0


func _text_width(label: Label, texts: Array) -> float:
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var widest := 0.0
	for text in texts:
		widest = maxf(widest, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	return widest


func is_targetable() -> bool:
	return _targetable


## Plays the count for `model`. `is_stale` is Callable() -> bool: true once the screen has moved on
## (a resync), which ends the reveal early.
func reveal(model: CutlineGroup, step_time: float, is_stale: Callable) -> void:
	# Turn the cards over, in the order they were placed.
	for position in _chips.size():
		if position < model.entries.size():
			var entry: Dictionary = model.entries[position]
			_chips[position].show_hidden(entry, _icon(int(entry["seat"])))
		else:
			_chips[position].show_empty()
	sum_label.text = TURNING_TEXT
	sum_label.add_theme_color_override("font_color", CutlineStyle.MUTED)
	for position in model.entries.size():
		if is_stale.call():
			return
		var flipped: Dictionary = model.entries[position]
		_chips[position].flip_to_card(flipped, _icon(int(flipped["seat"])), CutlineChip.State.PLACED)
		await Motion.pause(self, FLIP_STEP)
	await Motion.pause(self, Motion.CARD_FLIP_TIME + step_time * 2.0)
	if is_stale.call():
		return
	# Then slide them into counting order, from the highest down, and count them.
	var counted := model.counting_order()
	await _slide_to_counting_order(model, counted)
	if is_stale.call():
		return
	sum_label.text = COUNTING_TEXT
	sum_label.add_theme_color_override("font_color", CutlineStyle.MUTED)
	await Motion.pause(self, step_time)
	var running := 0
	for position in counted.size():
		if is_stale.call():
			return
		var entry: Dictionary = counted[position]
		var kept := bool(entry["registered"])
		_chips[position].show_card(entry, _icon(int(entry["seat"])), CutlineChip.State.REGISTERED if kept else CutlineChip.State.CUT)
		if kept:
			running += int(entry["value"])
		sum_label.text = "Counted %d of %d" % [running, model.limit]
		sum_label.add_theme_color_override("font_color", CutlineStyle.GOOD)
		_chips[position].pop()
		card_counted.emit(entry)
		await Motion.pause(self, step_time)


## Re-deals the face-up cards from the order they were placed in to `counted` (counting order). Each card that
## changes place flies there (copies in the air, the real cards hidden until they land), all at the same time.
func _slide_to_counting_order(model: CutlineGroup, counted: Array) -> void:
	var was_at: Dictionary = {}   # placement order -> where that card sits now
	for position in mini(model.entries.size(), _chips.size()):
		was_at[int(model.entries[position]["order"])] = _chips[position].card_global_rect()
	var moves: Array = []
	for position in _chips.size():
		var chip := _chips[position]
		if position >= counted.size():
			chip.show_empty()
			continue
		var entry: Dictionary = counted[position]
		var avatar := _icon(int(entry["seat"]))
		chip.show_card(entry, avatar, CutlineChip.State.PLACED)
		var from: Rect2 = was_at.get(int(entry["order"]), chip.card_global_rect())
		if not chip.is_visible_in_tree() or from.position.distance_to(chip.card_global_rect().position) < 1.0:
			continue
		var ghost := chip.make_card_ghost(self, entry, avatar, CutlineChip.State.PLACED)
		ghost.place_at(from)
		chip.modulate.a = 0.0
		moves.append([ghost, chip.card_global_rect()])
	if moves.is_empty():
		return
	await PlayingCard.fly_ghosts(self, moves)
	for chip in _chips:
		if is_instance_valid(chip) and chip.modulate.a == 0.0:
			chip.modulate.a = 1.0


## The chip showing the card placed `order`-th this round, or null.
func chip_for(order: int) -> CutlineChip:
	for chip in _chips:
		if chip.order == order:
			return chip
	return null


func chip_count() -> int:
	return _chips.size()


func chip_at(position: int) -> CutlineChip:
	return _chips[position]


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _targetable:
		chosen.emit(index)
		accept_event()


func _ensure_chips(count: int) -> void:
	while _chips.size() < count:
		var chip := ChipScene.instantiate() as CutlineChip
		chip_box.add_child(chip)
		_chips.append(chip)
	while _chips.size() > count:
		var extra: CutlineChip = _chips.pop_back()
		chip_box.remove_child(extra)
		extra.queue_free()


func _icon(seat: int) -> Texture2D:
	return icons[seat] as Texture2D if seat >= 0 and seat < icons.size() else null


func _restyle() -> void:
	if not is_node_ready():
		return
	sum_label.visible = sum_label.text != ""
	# Never a box around a group. While it can be chosen, the slot the card would go into pulses instead.
	add_theme_stylebox_override("panel", CutlineStyle.flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 12, 5))
	var target := target_position()
	for position in _chips.size():
		_chips[position].set_target(position == target)
