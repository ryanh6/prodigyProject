class_name GradationNumberingOverlay
extends SlideOverlay
## Before round 1: the player picks their seven numbers. It drops in like every overlay (SlideOverlay) and is drawn
## the way the coin toss and the card draft are: no box, just the screen dimmed, a big outlined title and the pieces
## laid out in the middle.
##
##                         Player 1: number your tiles
##                  pick 7 numbers, each at most twice, adding up to 30 or less
##
##     [ black ][ dark ][ light ][ white ][ light ][ dark ][ black ]   the tiles, filling in lowest to highest
##
##            [0][1][2][3][4][5][6][7][8][9]                            the number cards: two of each, one row per copy
##            [0][1][2][3][4][5][6][7][8][9]
##                       Total 24 / 30 · 6 of 7
##                      [Clear] [Random] [Done]
##
## Clicking a card plays it: the card flies onto the tile its number goes on (Motion.CARD_MOVE_TIME, like every card
## crossing the table), then fades away, leaving the number on the tile; its place in the spread is left empty.
## Clicking a numbered tile takes the number back: the card fades in over the tile and flies home. Random deals seven
## cards onto the tiles the same way, one after the other. A card that can't be played (a third copy is impossible,
## but a number that would take the total past 30, or an eighth number, is) is greyed out. Done is ready once seven
## numbers are in. Somebody who isn't numbering (online once you are done, a spectator) just sees `waiting_text`.
##
## `add_number` / `remove_at` change the numbers at once with no animation (Random's and the tests' way in); the
## clicks animate on top of the same changes, so `picked` is always up to date even while a card is in the air.

signal numbers_chosen(numbers: Array)

const TILE_HEIGHT := 108.0
const CARD_HEIGHT := 92.0
const CARD_GAP := 10
## Seconds for a card that has landed on its tile to fade away (and for a card taken back to fade in over its tile).
const FADE_TIME := 0.22
## Random: seconds between one card leaving the spread and the next.
const DEAL_STAGGER := 0.07
## A card that can't be played right now.
const GREYED := Color(1, 1, 1, 0.35)
## The place a played card leaves in the spread: just a faint outline, so it can't be mistaken for a greyed card.
const PLAYED_PLACE := Color(1, 1, 1, 0.06)
## A tile still waiting for its number.
const WAITING_TILE := 0.55
const GOLD := Color(0.95, 0.75, 0.3)

var title_label: Label
var rules_label: Label
var total_label: Label
var waiting_label: Label
var done_button: Button
var clear_button: Button
var random_button: Button
## The seven tiles, lowest slot first.
var preview: Array[GradationTileView] = []
## The twenty number cards: `cards[copy * 10 + number]` (copy 0 is the top row).
var cards: Array[PlayingCard] = []
var _picker: Control
## The numbers picked so far, lowest first.
var picked: Array = []
## Cards that have been played (card -> true): shown as empty places in the spread.
var _used: Dictionary = {}
## Cards on their way home (card -> true): still shown empty until they land.
var _returning: Dictionary = {}
## Tile slots a card is flying onto (slot -> true): they show their colour, not yet their number.
var _pending: Dictionary = {}
## Cards in the air on their way to or from a tile. Clicks wait while any are, so a card always lands on the slot
## it was aimed at (another number going in first would move it along).
var _flying: int = 0
var _ghosts: Array[Control] = []
var _tweens: Array[Tween] = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_rng.randomize()
	_build()


## Opens it. `interactive`: this device numbers now (the title says whose tiles); otherwise `waiting_text` shows.
func begin(title: String, interactive: bool, waiting_text: String = "") -> void:
	_cancel_flights()
	title_label.text = title
	_picker.visible = interactive
	waiting_label.visible = not interactive
	waiting_label.text = waiting_text
	if interactive:
		picked = []
		_used.clear()
	_refresh()
	open()


func close(animated: bool = true) -> void:
	_cancel_flights()   # the flying cards are drawn on their own, so they would not slide away with the overlay
	super.close(animated)


## Adds a number at once, playing one of its cards (no animation).
func add_number(number: int) -> void:
	var card := card_for(number)
	if card == null or not can_add(number):
		return
	_play(card, number)
	_refresh()


## Takes back the number on tile `index` at once (no animation).
func remove_at(index: int) -> void:
	if index < 0 or index >= picked.size():
		return
	var card := _take_back(index)
	_returning.erase(card)
	_refresh()


func is_complete() -> bool:
	return picked.size() == GradationGame.TILE_COUNT and GradationGame.numbers_problem(picked) == ""


## Can `number` go on a tile now (a card of it is left, there is a tile free, and it keeps the total in bounds)?
func can_add(number: int) -> bool:
	return picked.size() < GradationGame.TILE_COUNT and picked.count(number) < GradationGame.MAX_COPIES \
		and _total() + number <= GradationGame.MAX_SUM


## A card of `number` still in the spread (the top row's first), or null when both have been played.
func card_for(number: int) -> PlayingCard:
	for copy in GradationGame.MAX_COPIES:
		var card := cards[copy * _numbers() + number]
		if not _used.has(card):
			return card
	return null


## True while a card is flying to or from a tile.
func is_animating() -> bool:
	return _flying > 0


func number_of(card: PlayingCard) -> int:
	return cards.find(card) % _numbers()


# --- Playing and taking back --------------------------------------------------------------------------------------

## Puts `card`'s number in `picked` and marks the card played. Returns the tile slot the number went on.
func _play(card: PlayingCard, number: int) -> int:
	var slot := 0
	while slot < picked.size() and int(picked[slot]) <= number:
		slot += 1
	picked.insert(slot, number)
	_used[card] = true
	return slot


## Takes the number on tile `slot` out of `picked` and gives back one of its played cards (returned, marked as on
## its way home).
func _take_back(slot: int) -> PlayingCard:
	var number := int(picked[slot])
	picked.remove_at(slot)
	for copy in range(GradationGame.MAX_COPIES - 1, -1, -1):
		var card := cards[copy * _numbers() + number]
		if _used.has(card) and not _returning.has(card):
			_used.erase(card)
			_returning[card] = true
			return card
	return null


func _on_card_pressed(card: PlayingCard) -> void:
	var number := number_of(card)
	if _flying > 0 or _used.has(card) or not can_add(number):
		return
	var ghost := _card_ghost(card)
	var slot := _play(card, number)
	_pending[slot] = true
	_refresh()
	_fly_to_tile(ghost, slot, 0.0)


func _on_tile_pressed(slot: int) -> void:
	if _flying > 0 or slot < 0 or slot >= picked.size():
		return
	var number := int(picked[slot])
	var from := preview[slot].tile_global_rect()
	var card := _take_back(slot)
	_refresh()
	if card == null:
		return
	# The card fades in over the tile, then flies home.
	var ghost := _new_ghost(str(number))
	ghost.place_at(from)
	ghost.modulate.a = 0.0
	_flying += 1
	var tween := _track(Motion.tween(self))
	tween.tween_property(ghost, "modulate:a", 1.0, FADE_TIME)
	_move(tween, ghost, card.card_global_rect())
	tween.tween_callback(func() -> void:
		_flying -= 1
		_returning.erase(card)
		_drop_ghost(ghost)
		_refresh()
		card.pop())


func _on_random() -> void:
	_cancel_flights()
	picked = []
	_used.clear()
	var numbers := GradationGame.random_numbers(_rng)
	numbers.sort()
	var ghosts: Array = []
	for number in numbers:
		var card := card_for(int(number))
		ghosts.append(_card_ghost(card))   # made while the card still shows its face
		_play(card, int(number))
	for slot in picked.size():
		_pending[slot] = true
	_refresh()
	for slot in ghosts.size():
		_fly_to_tile(ghosts[slot], slot, slot * DEAL_STAGGER)


func _on_clear() -> void:
	_cancel_flights()
	picked = []
	_used.clear()
	_refresh()


func _on_done() -> void:
	if is_complete():
		numbers_chosen.emit(picked.duplicate())


# --- Flying cards -------------------------------------------------------------------------------------------------

## A flying copy of `card`, on it, with its number at the card's size.
func _card_ghost(card: PlayingCard) -> PlayingCard:
	var ghost := card.make_ghost(self)
	_size_caption(ghost)
	_ghosts.append(ghost)
	return ghost


## A flying number card that isn't copied from one in the spread (one taken back from a tile).
func _new_ghost(text: String) -> PlayingCard:
	var ghost := PlayingCard.new()
	ghost.lift_enabled = false
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.show_face(null, text)
	_size_caption(ghost)
	add_child(ghost)
	ghost.top_level = true
	ghost.z_index = 50
	_ghosts.append(ghost)
	return ghost


## A flying copy has no card height of its own, so its number is sized here to match the cards in the spread.
func _size_caption(ghost: PlayingCard) -> void:
	ghost.caption_label.add_theme_font_size_override("font_size", roundi(CARD_HEIGHT * 0.55))


## The card flies onto tile `slot` (after `delay`), the tile shows its number, and the card fades away over it.
func _fly_to_tile(ghost: PlayingCard, slot: int, delay: float) -> void:
	_flying += 1
	var tween := _track(Motion.tween(self))
	if delay > 0.0:
		tween.tween_interval(delay)
	_move(tween, ghost, preview[slot].tile_global_rect())
	tween.tween_callback(func() -> void:
		_flying -= 1
		_pending.erase(slot)
		_refresh()
		preview[slot].pop())
	tween.tween_property(ghost, "modulate:a", 0.0, FADE_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(_drop_ghost.bind(ghost))


## Adds the move of `ghost` onto `target` (a screen rectangle) to `tween`: the card-crossing-the-table move.
func _move(tween: Tween, ghost: Control, target: Rect2) -> void:
	tween.tween_property(ghost, "global_position", target.position, Motion.CARD_MOVE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(ghost, "size", target.size, Motion.CARD_MOVE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func _track(tween: Tween) -> Tween:
	_tweens.append(tween)
	return tween


func _drop_ghost(ghost: Control) -> void:
	_ghosts.erase(ghost)
	if is_instance_valid(ghost):
		ghost.queue_free()


## Stops every card in the air where it is and drops it: the numbers are already right, so the tiles and the spread
## just show them.
func _cancel_flights() -> void:
	for tween in _tweens:
		if tween.is_valid():
			tween.kill()
	_tweens.clear()
	for ghost in _ghosts:
		if is_instance_valid(ghost):
			ghost.queue_free()
	_ghosts.clear()
	_pending.clear()
	_returning.clear()
	_flying = 0


# --- Showing it ---------------------------------------------------------------------------------------------------

func _numbers() -> int:
	return GradationGame.MAX_NUMBER + 1


func _total() -> int:
	var total := 0
	for value in picked:
		total += int(value)
	return total


func _refresh() -> void:
	_tweens = _tweens.filter(func(tween: Tween) -> bool: return tween.is_valid())
	for slot in preview.size():
		var tile := preview[slot]
		var color := GradationGame.color_of_slot(slot)
		if slot < picked.size() and not _pending.has(slot):
			tile.show_number(color, int(picked[slot]))
			tile.modulate.a = 1.0
			tile.disabled = false
			tile.tooltip_text = "Click to take back the %d" % int(picked[slot])
		else:
			tile.show_colour(color)
			tile.modulate.a = WAITING_TILE
			tile.disabled = true
			tile.tooltip_text = ""
	for card in cards:
		var number := number_of(card)
		if _used.has(card) or _returning.has(card):
			card.show_empty()
			card.disabled = true
			card.modulate = Color.WHITE
			card.tooltip_text = ""
		else:
			card.show_face(null, str(number))
			var playable := can_add(number)
			card.disabled = not playable
			card.modulate = Color.WHITE if playable else GREYED
			card.tooltip_text = "" if playable else _why_not(number)
	total_label.text = "Total %d / %d   ·   %d of %d numbers" % [_total(), GradationGame.MAX_SUM, picked.size(), GradationGame.TILE_COUNT]
	done_button.disabled = not is_complete()
	clear_button.disabled = picked.is_empty()


func _why_not(number: int) -> String:
	if picked.size() >= GradationGame.TILE_COUNT:
		return "All seven tiles are numbered"
	return "That would take the total past %d" % GradationGame.MAX_SUM if _total() + number > GradationGame.MAX_SUM else ""


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.74)   # the card draft's dim: the pieces sit straight on it, with no box
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(middle)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 14)
	middle.add_child(column)

	title_label = _label(44, Color.WHITE, 8)
	column.add_child(title_label)

	_picker = VBoxContainer.new()
	_picker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picker.add_theme_constant_override("separation", 12)
	column.add_child(_picker)

	rules_label = _label(17, Color(0.92, 0.92, 0.94), 5)
	rules_label.text = "Play %d cards from 0 to %d onto your tiles: each number at most twice, adding up to %d or less.\nThey go on lowest to highest: one black tile gets the lowest, the other black the highest." \
		% [GradationGame.TILE_COUNT, GradationGame.MAX_NUMBER, GradationGame.MAX_SUM]
	rules_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_label.custom_minimum_size.x = 760
	_picker.add_child(rules_label)

	var tiles_row := HBoxContainer.new()
	tiles_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tiles_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tiles_row.add_theme_constant_override("separation", 10)
	_picker.add_child(tiles_row)
	for slot in GradationGame.TILE_COUNT:
		var tile := GradationTileView.new()
		tile.slot = slot
		tile.set_tile_size(Vector2(TILE_HEIGHT * GradationTileArt.ASPECT, TILE_HEIGHT))
		tile.tile_pressed.connect(_on_tile_pressed)
		tiles_row.add_child(tile)
		preview.append(tile)

	var spread := VBoxContainer.new()
	spread.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spread.add_theme_constant_override("separation", 0)
	_picker.add_child(spread)
	for copy in GradationGame.MAX_COPIES:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", CARD_GAP)
		spread.add_child(row)
		for number in _numbers():
			var card := PlayingCard.new()
			card.name = "Card%d_%d" % [number, copy]
			card.set_card_height(CARD_HEIGHT)
			card.empty_fill = PLAYED_PLACE
			card.show_face(null, str(number))
			card.pressed.connect(_on_card_pressed.bind(card))
			row.add_child(card)
			cards.append(card)

	total_label = _label(22, GOLD, 6)
	_picker.add_child(total_label)

	var buttons := HBoxContainer.new()
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_picker.add_child(buttons)
	clear_button = _button("Clear", _on_clear)
	buttons.add_child(clear_button)
	random_button = _button("Random", _on_random)
	buttons.add_child(random_button)
	done_button = _button("Done", _on_done)
	done_button.name = "DoneButton"
	buttons.add_child(done_button)

	waiting_label = _label(26, Color(0.95, 0.95, 0.97), 6)
	waiting_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	waiting_label.custom_minimum_size.x = 520
	column.add_child(waiting_label)


## Outlined text, like the coin toss's: it reads over any part of the dimmed screen.
func _label(font_size: int, colour: Color, outline: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", outline)
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(120, 40)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button
