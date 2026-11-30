class_name CardDeckView
extends Control
## A deck on the table, for any game: a face-down stack of cards that can SHUFFLE (a riffle: it splits in two and
## the halves fall back together, interleaved), DEAL (cards fly off the top, one after another, to the places it is
## given) and COLLECT (cards on the table fly back in). It only shows a count of cards; which cards they are is the
## game's business (CardDeck holds them in the rules).
##
##     deck.card_factory = func() -> PlayingCard: return MyCardView.new()    # how this game's backs look
##     deck.set_card_height(board.card_height())
##     deck.set_count(13)
##     await deck.shuffle()
##     await deck.deal(rects, self, func(index: int) -> void: views[index].show_back())
##
## The control is exactly one card big; place it (position / size) where the deck sits. The stack rises a little
## up from there, one visible layer per card up to MAX_LAYERS (a bigger deck looks the same; `show_count` writes
## the number under it). Everything moves through Motion (its DECK_* and DEAL_* timings), so `Motion.speed_scale`
## speeds it up like every other animation. A flying card is a ghost of the top card (PlayingCard.make_ghost), so
## it is this game's card, face down, and it is freed when it lands.

## A flying card landed on its place: `index` into the list given to `deal`, or into the cards given to `collect`.
signal card_landed(index: int)

## How many cards are drawn in the stack at most.
const MAX_LAYERS := 10
## How far each layer sits above the one under it, as a fraction of the card's height.
const LAYER_STEP := 0.014
## A shuffle: how far each half slides out (fraction of the card's width) and how far it tilts (degrees).
const SPLIT_SPREAD := 0.62
const SPLIT_TILT := 7.0
## A dealt card starts a little turned (degrees, alternating left and right) and straightens as it flies.
const DEAL_TILT := 9.0

## Makes one card of the stack, face down. The default is a plain PlayingCard back; a game passes its own card
## (Gem Market's blank gold back, say). Set it before `set_count`.
var card_factory: Callable = func() -> PlayingCard:
	var plain := PlayingCard.new()
	plain.show_back()
	return plain
## Write the number of cards under the stack.
var show_count: bool = false

## What the deck is doing: &"" (sitting still), &"shuffle", &"deal" or &"collect".
var activity: StringName = &""
var count: int = 0
var card_height: float = 88.0
## The stack's cards, bottom first.
var _layers: Array[PlayingCard] = []
var _count_label: Label
var _busy_tweens: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_label = Label.new()
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_label.add_theme_color_override("font_color", Color(1, 0.98, 0.92))
	_count_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_count_label.add_theme_constant_override("outline_size", 4)
	add_child(_count_label)
	_count_label.visible = false


## The size of one card; the control is this big.
func card_size() -> Vector2:
	return PlayingCard.size_for(card_height)


func set_card_height(height: float) -> void:
	card_height = maxf(height, 1.0)
	custom_minimum_size = card_size()
	size = card_size()
	for index in _layers.size():
		_fit_layer(_layers[index], index)
	_place_label()


## Shows `new_count` cards in the stack (no animation).
func set_count(new_count: int) -> void:
	count = maxi(new_count, 0)
	var wanted := mini(count, MAX_LAYERS)
	while _layers.size() > wanted:
		_layers.pop_back().queue_free()
	while _layers.size() < wanted:
		var layer: PlayingCard = card_factory.call()
		layer.reserve_headroom = false
		layer.lift_enabled = false
		layer.disabled = true
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)
		_layers.append(layer)
		_fit_layer(layer, _layers.size() - 1)
	_count_label.text = "%d" % count
	_count_label.visible = show_count and count > 0
	move_child(_count_label, get_child_count() - 1)


func is_empty() -> bool:
	return count == 0


## True while a shuffle, deal or collect is playing.
func is_animating() -> bool:
	return _busy_tweens > 0


## The screen rectangle of the top card of the stack (where a dealt card leaves from). With an empty deck, where
## the first card would sit.
func top_rect() -> Rect2:
	return Rect2(global_position + _layer_offset(maxi(_layers.size() - 1, 0)), card_size())


# --- Shuffle -------------------------------------------------------------------------------------------------------

## A riffle shuffle, `passes` times: the deck splits into two halves that slide apart, then they fall back together
## one card at a time, interleaved. Await it. Only the look: the order of the cards is CardDeck's.
func shuffle(passes: int = 2) -> void:
	if _layers.size() < 2:
		return
	_begin(&"shuffle")
	for pass_number in passes:
		if not is_inside_tree():
			break
		await _riffle()
	_end()


func _riffle() -> void:
	var half := _layers.size() / 2
	var left: Array[PlayingCard] = _layers.slice(0, half)
	var right: Array[PlayingCard] = _layers.slice(half)
	var spread := card_size().x * SPLIT_SPREAD
	var split := Motion.tween(self).set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	for side in [[left, -1.0], [right, 1.0]]:
		var cards: Array[PlayingCard] = side[0]
		var direction: float = side[1]
		for index in cards.size():
			split.tween_property(cards[index], "position", _layer_offset(index) + Vector2(spread * direction, 0.0), Motion.DECK_SPLIT_TIME)
			split.tween_property(cards[index], "rotation", deg_to_rad(SPLIT_TILT * direction), Motion.DECK_SPLIT_TIME)
	await split.finished
	# Interleave from the bottom: left, right, left, right... each card drawn over the ones already back.
	var order: Array[PlayingCard] = []
	for index in maxi(left.size(), right.size()):
		if index < left.size():
			order.append(left[index])
		if index < right.size():
			order.append(right[index])
	var riffle := Motion.tween(self).set_parallel(true)
	for index in order.size():
		var card := order[index]
		var delay := index * Motion.DECK_RIFFLE_STAGGER
		riffle.tween_callback(move_child.bind(card, index)).set_delay(delay)
		riffle.tween_property(card, "position", _layer_offset(index), Motion.DECK_RIFFLE_CARD_TIME) \
				.set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		riffle.tween_property(card, "rotation", 0.0, Motion.DECK_RIFFLE_CARD_TIME).set_delay(delay)
	await riffle.finished
	_layers = order
	move_child(_count_label, get_child_count() - 1)


# --- Deal and collect ----------------------------------------------------------------------------------------------

## Deals one card to each of `targets` (screen rectangles, in the order the cards are dealt), one after another:
## each flies off the top of the stack, face down, and the stack shrinks. `on_land(index)` (optional) runs as each
## one lands, which is the moment to show the real card there; `card_landed` is emitted too. Stops early if the deck
## runs out. `host` holds the flying cards (by default the deck itself). Await it: it returns when the last card
## has landed.
func deal(targets: Array, host: Node = null, on_land: Callable = Callable()) -> void:
	var holder: Node = host if host != null else self
	_begin(&"deal")
	var last: Tween = null
	for index in targets.size():
		if count <= 0 or not is_inside_tree():
			break
		var ghost: PlayingCard = _layers.back().make_ghost(holder) if not _layers.is_empty() else null
		set_count(count - 1)
		if ghost == null:
			continue
		ghost.pivot_offset = ghost.size / 2.0
		ghost.rotation = deg_to_rad(DEAL_TILT * (1.0 if index % 2 == 0 else -1.0))
		var target: Rect2 = targets[index]
		last = _fly(ghost, target, index, on_land)
		await Motion.pause(self, Motion.DEAL_STAGGER)
	if last != null and last.is_valid() and last.is_running():
		await last.finished
	_end()


## Gathers `cards` (PlayingCards on the table) back into the deck, one after another: a copy of each flies to the
## top of the stack, turning face down on the way, and the stack grows as each lands. `on_leave(index)` (optional)
## runs as each card leaves its place, which is the moment to empty that place; `card_landed` is emitted as each
## lands. Await it.
func collect(cards: Array, host: Node = null, on_leave: Callable = Callable()) -> void:
	var holder: Node = host if host != null else self
	_begin(&"collect")
	var last: Tween = null
	for index in cards.size():
		if not is_inside_tree():
			break
		var source := cards[index] as PlayingCard
		if source == null or source.is_empty():
			continue
		var ghost := source.make_ghost(holder)
		if on_leave.is_valid():
			on_leave.call(index)
		if ghost.is_face_up():
			ghost.flip_to_back()   # not awaited: it turns over on the way
		var target := Rect2(global_position + _layer_offset(mini(count, MAX_LAYERS - 1)), card_size())
		last = _fly(ghost, target, index, Callable(), true)
		await Motion.pause(self, Motion.DEAL_STAGGER)
	if last != null and last.is_valid() and last.is_running():
		await last.finished
	_end()


func _begin(what: StringName) -> void:
	_busy_tweens += 1
	activity = what


func _end() -> void:
	_busy_tweens = maxi(_busy_tweens - 1, 0)
	if _busy_tweens == 0:
		activity = &""


func _fly(ghost: PlayingCard, target: Rect2, index: int, on_land: Callable, into_deck: bool = false) -> Tween:
	var flight := Motion.move_rects(self, [[ghost, target]], Motion.DEAL_FLIGHT_TIME, Tween.TRANS_CUBIC, Tween.EASE_OUT)
	flight.tween_property(ghost, "rotation", 0.0, Motion.DEAL_FLIGHT_TIME)
	flight.finished.connect(func() -> void:
		if into_deck:
			set_count(count + 1)
		if on_land.is_valid():
			on_land.call(index)
		card_landed.emit(index)
		if is_instance_valid(ghost):
			ghost.queue_free())
	return flight


# --- Layout --------------------------------------------------------------------------------------------------------

func _layer_offset(index: int) -> Vector2:
	return Vector2(0.0, -index * card_height * LAYER_STEP)


func _fit_layer(layer: PlayingCard, index: int) -> void:
	layer.set_card_height(card_height)
	layer.size = card_size()
	layer.pivot_offset = card_size() / 2.0
	layer.position = _layer_offset(index)
	layer.rotation = 0.0


func _place_label() -> void:
	_count_label.add_theme_font_size_override("font_size", maxi(11, roundi(card_height * 0.16)))
	_count_label.position = Vector2(0.0, card_size().y + 2.0)
	_count_label.size = Vector2(card_size().x, card_height * 0.22)
