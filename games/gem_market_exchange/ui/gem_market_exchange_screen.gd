class_name GemMarketExchangeScreen
extends GameScreenBase
## Gem Market Exchange's screen. The page layout lives in scenes/game_screen.tscn; this script wires the
## components together, handles input and plays events.
##
## The table is the game board (GemMarketBoard): the common zone, the discard and one card per player, the players'
## cards along the bottom in the order they play, each right above its owner in the player strip (PlayerStrip) at the
## bottom of the page. The strip carries only the players (portrait, score, the reveal's result line), no cards.
##
##   click a player (their portrait or their card), a common card or the discard -> controller.submit(...)
##   (with the turn timer on, a line along the bottom of the screen (TurnTimerBar) shrinks as the player up's time
##   runs out; the host sends "timeout" when it does, and that turn ends without a swap)
##   (in cursed mode the discard is labelled the cursed zone, and the reveal turns it over before the players' cards,
##   since it decides who is cursed)
##   (there is no passing; a player holding an amethyst may only swap with a player)
##   controller.events_received -> EventPlayer -> redraw / play the reveal
##
## PRIVACY. The screen decides what is drawn face up, and it only ever draws a card its viewer may see:
##   * a seated player (online, or against bots): their own card, face up in its place on the board at all times
##     (through other players' swaps and the reveal too). Others are backs;
##   * a shared device (hot-seat): the card of whoever is up turns face up by itself once the table is still (never
##     while a swap is crossing the table, so the player who just moved never sees the next player's card), and
##     turns back down the moment they swap;
##   * a spectator or a replay: every card (their copy of the game is a full one);
##   * after the reveal: everything, for everyone.
## It never reads another player's card out of the game while the cards are face down. (On the host the game
## object knows everything, since it runs the rules, so this discipline is the screen's.)
##
## The model is always at the end of a batch of events when the screen sees it, so the screen draws the new
## state and animates over it. The batch that ends a round is the staged one: the table is drawn face down, then
## the common zone, every player's card and the discard are turned over one at a time while the scores climb,
## and only then does the round summary (or the final result) come in.

## Time between cards being turned over, and how long the finished table stays on screen.
const REVEAL_STEP: float = 0.16
const SUMMARY_DELAY: float = 1.5
const FRAME_PADDING: float = 15.0
## The header row's height when there is no round visual over it.
const HEADER_HEIGHT: float = 34.0
## The biggest portrait along the strip (the strip shrinks it if the seats are narrow).
const ROSTER_ICON_SIZE: float = 84.0
## The narrowest gap between two seats of the strip (the seats are spaced like the board's slots above them).
const ROSTER_MIN_GAP: float = 6.0
## The page height the board leaves for the player strip and the gaps between the rows (the rows
## above it, the header and the status line, are measured).
const BOARD_RESERVE: float = 132.0

var controller: GameController
var game: GemMarketExchangeGame

@onready var background: TextureRect = %Background
@onready var page: Control = %Page
@onready var layout: VBoxContainer = %Layout
## The top row: the Menu button, beside the round visual (which GameScreenBase places over it). The status line is
## the row under it.
@onready var header: HBoxContainer = %Header
@onready var status_row: HBoxContainer = %StatusRow
@onready var round_label: Label = %RoundLabel
@onready var status_label: Label = %StatusLabel
@onready var menu_button: Button = %MenuButton
@onready var board: GemMarketBoard = %Board
@onready var roster: PlayerStrip = %Roster

## The card each player holds, on the board (by seat): the board's own player cards.
var card_views: Array[GemMarketCardView] = []

var _icons: Array = []
var _events := EventPlayer.new(_play_batch)
## Bumped whenever the state is replaced under us, so a reveal that is playing knows to stop.
var _generation: int = 0
## The scores as drawn: they lag the model while a reveal is playing.
var _shown_scores: Array[int] = []
var _summary_up: bool = false
var _revealing: bool = false
var _deal_requested: bool = false
## True while the deck gathers, shuffles and deals at the start of a round (the table is drawn by the animation).
var _dealing: bool = false
## The turn timer (option): the clock of the player up, and the line along the bottom of the screen that shows it.
## The shared TurnClock does the work (as in every game); these names are kept for the tests and the docs.
var clock: TurnClock
var turn_clock: GameTimer:
	get: return clock.timer if clock != null else null
var timer_bar: TurnTimerBar:
	get: return clock.bar if clock != null else null
## The turn (GemMarketExchangeGame.turn_serial) the clock is counting for, -1 when it isn't.
var _clock_serial: int:
	get: return clock.serial if clock != null else -1
## Online, moves can arrive faster than they are shown (the host's bots don't wait for anyone's screen): when more
## are waiting, each one is followed by this pause (seconds) so the table can be followed.
const BACKLOG_PAUSE := 0.55


func _ready() -> void:
	menu_button.pressed.connect(request_pause.emit)
	resized.connect(_resize_page)
	round_tracker_changed.connect(_resize_page)   # the header row is as tall as the round visual
	for label in [round_label, status_label]:
		label.add_theme_color_override("font_color", GemMarketStyle.INK)
		label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.85))
		label.add_theme_constant_override("outline_size", 4)
	board.resized.connect(_align_roster)
	# The turn timer: a new turn's time starts once the table is still (not while a swap crosses it, nor while
	# dealing or revealing). Gem Market says "Time's up" in its own status line, so the shared notice is off.
	clock = TurnClock.attach(self, func() -> bool: return not _events.is_busy() and not _dealing and not _revealing)
	clock.show_notices = false


## Tells the controller whether this screen is still showing something, so solo bots wait for it
## (GameController.screen_busy).
func _process(_delta: float) -> void:
	if controller != null:
		controller.screen_busy = _events.is_busy() or _dealing or _revealing or _summary_up


func _exit_tree() -> void:
	if controller != null:
		controller.screen_busy = false


func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as GemMarketExchangeGame
	clock.bind(controller)
	background.texture = controller.look.background()
	_resize_page()
	for seat in game.player_count:
		_icons.append(controller.look.icon(seat))
	roster.max_icon_size = ROSTER_ICON_SIZE
	roster.setup(_icons, game)   # the strip draws the seats in turn order (GemMarketExchangeGame.play_order)
	roster.seat_chosen.connect(_on_seat_chosen)
	board.setup_players(game.player_count)
	card_views = board.player_cards
	board.player_chosen.connect(_on_seat_chosen)
	board.common_chosen.connect(_on_common_chosen)
	board.discard_chosen.connect(_on_discard_chosen)
	_align_roster()
	_events.idle.connect(_refresh_input)
	controller.events_received.connect(func(events: Array) -> void: _events.enqueue_one(events))
	controller.state_replaced.connect(_on_state_replaced)
	_shown_scores = game.scores.duplicate()
	_sync_all()
	if game.phase == GemMarketExchangeGame.Phase.MATCH_OVER:   # opened on a finished match (a replay's end, a late spectator)
		_summary_later()
	_request_deal.call_deferred()


func _resize_page() -> void:
	if background == null or background.texture == null:
		return
	var bounds := FrameLayout.inner_rect(size, FRAME_PADDING)
	page.position = bounds.position
	page.size = bounds.size
	layout.position = Vector2.ZERO
	layout.size = bounds.size
	# The round visual stands across the top centre; the header row is as tall as it, so the status line is under it.
	header.custom_minimum_size.y = maxf(HEADER_HEIGHT, round_tracker_bottom() - bounds.position.y)
	# The board is as wide as the page and keeps its art's shape; the strip goes right under it.
	# (On a short, wide window it gets whatever height is left, and fits its art into that.)
	var top_rows := header.custom_minimum_size.y + (status_row.get_combined_minimum_size().y if status_row.visible else 0.0)
	var room := bounds.size.y - BOARD_RESERVE - top_rows
	board.custom_minimum_size.y = floorf(minf(bounds.size.x * GemMarketBoard.ART_SIZE.y / GemMarketBoard.ART_SIZE.x, room))
	_align_roster()


## Spaces the strip's seats like the board's player slots, so every player sits right under their card.
func _align_roster() -> void:
	if roster == null or board == null or card_views.is_empty():
		return
	var pitch := board.player_pitch()
	if pitch <= 0.0:
		return
	var width := clampf(floorf(pitch - ROSTER_MIN_GAP), PlayerStrip.MIN_SEAT_WIDTH, PlayerStrip.MAX_SEAT_WIDTH)
	var gap := maxi(0, roundi(pitch - width))
	var count := card_views.size()
	roster.add_theme_constant_override("separation", gap)
	roster.custom_minimum_size.x = width * count + gap * (count - 1)


# --- Dealing -----------------------------------------------------------------------------------

## The first deal (and each next one) is a command the host sends, with a fresh random `deal_seed` that
## stays on the host: guests are only ever sent the cards they may see.
func _request_deal() -> void:
	if game == null or _deal_requested or controller.is_spectator() or not controller.may_continue_summary():
		return
	if game.phase != GemMarketExchangeGame.Phase.READY:
		return
	_deal_requested = true
	controller.submit({"type": "next_round", "deal_seed": randi()})


# --- Input -------------------------------------------------------------------------------------

func _on_seat_chosen(seat: int) -> void:
	_try({"type": "swap", "zone": "player", "index": seat})


func _on_common_chosen(index: int) -> void:
	_try({"type": "swap", "zone": "common", "index": index})


func _on_discard_chosen() -> void:
	_try({"type": "swap", "zone": "discard", "index": 0})


## Sends `command` if it is this device's turn and the rules allow it; if they don't (a player holding an
## amethyst tried to swap with the common zone, say) the status line says why.
func _try(command: Dictionary) -> void:
	if not _my_turn():
		return
	var problem := game.validate(command, -1)
	if problem != "":
		status_label.text = problem
		return
	controller.submit(command)


## May this device act right now?
func _my_turn() -> bool:
	if game.phase != GemMarketExchangeGame.Phase.SWAPPING or _events.is_busy() or _summary_up or _revealing or controller.is_spectator():
		return false
	return controller.local_player_id == -1 or controller.local_player_id == game.current_player_id()


# --- What this screen may show -----------------------------------------------------------------

## True when every card may be drawn face up: after the reveal, or for a spectator or replay.
func _all_open() -> bool:
	return (game.is_revealed() and not _revealing) or controller.is_spectator()


## The card this viewer may see face up at `seat` right now, or UNKNOWN (drawn face down).
func _face_for(seat: int) -> int:
	if game.phase == GemMarketExchangeGame.Phase.READY:
		return GemMarketCards.UNKNOWN
	if _all_open():
		return game.card_of(seat)
	if controller.local_player_id >= 0:   # a seated player always sees their own card, even during the reveal
		return game.card_of(seat) if seat == controller.local_player_id else GemMarketCards.UNKNOWN
	if _revealing:
		return GemMarketCards.UNKNOWN
	# A shared device: only the player up, and only once the table is still. While a swap is being played the
	# model already says the next player is up, but the player who just moved is still looking at the screen.
	if game.phase == GemMarketExchangeGame.Phase.SWAPPING and seat == game.current_player_id() and not _events.is_busy():
		return game.card_of(seat)
	return GemMarketCards.UNKNOWN


# --- Drawing -----------------------------------------------------------------------------------

func _sync_all() -> void:
	round_label.text = "Round %d of %d" % [maxi(game.round_number, 1), game.total_rounds()]
	refresh_round_tracker()
	board.set_cursed(game.is_cursed_mode())
	_sync_table()
	_refresh_input()


func _sync_table() -> void:
	var dealt := game.phase != GemMarketExchangeGame.Phase.READY
	var open := _all_open()
	board.set_player_order(game.play_order())
	for seat in card_views.size():
		var panel := roster.seats[seat]
		panel.set_score(_shown_scores[seat])
	_sync_player_cards()
	if open and dealt and game.common.all(func(card: int) -> bool: return card != GemMarketCards.UNKNOWN):
		board.show_faces(game.common, game.discard)
	elif dealt:
		board.show_backs()
	else:
		board.show_empty()
	if not _dealing:   # the deck: every card before the first deal, then whatever a deal leaves over
		board.deck.set_count(game.cards_in_deck())


## Shared device: the player up gets their card turned over (an animation, rather than it just appearing).
func _turn_up_current_card() -> void:
	if controller.local_player_id != -1:
		return
	var seat := game.current_player_id()
	if seat < 0 or seat >= card_views.size():
		return
	var view := card_views[seat]
	var card := _face_for(seat)
	if card != GemMarketCards.UNKNOWN and not view.face_up and not view.is_empty() and not view.is_flipping():
		_flip_up_then_sync(view, card)   # not awaited: _sync_player_cards leaves a card that is turning over alone


## Turns `view` up to `card`, then redraws the players' cards in case anything changed while it turned.
func _flip_up_then_sync(view: GemMarketCardView, card: int) -> void:
	await view.flip_to(card)
	if is_instance_valid(view) and not _revealing and not _dealing and not _events.is_busy():
		_sync_player_cards()


## Every player's card on the board, face up only where this viewer may see it (a card being turned over is left alone).
func _sync_player_cards() -> void:
	var dealt := game.phase != GemMarketExchangeGame.Phase.READY
	for seat in card_views.size():
		var view := card_views[seat]
		if view.is_flipping():
			continue
		var card := _face_for(seat)
		if not dealt:
			view.show_empty()
		elif card != GemMarketCards.UNKNOWN:
			if not view.face_up or view.card != card:
				view.show_card(card)
		elif view.face_up or view.is_empty():
			view.show_back()


## What can be clicked now, which cards this viewer sees face up, and the status line. Runs after every redraw and
## whenever the event player goes idle (input is locked while it plays).
func _refresh_input() -> void:
	var mine := _my_turn()
	var swapping := game.phase == GemMarketExchangeGame.Phase.SWAPPING
	var current := game.current_player_id()
	roster.set_active_seat(current if swapping and not _events.is_busy() and not _revealing else -1)
	var pickable: Array[int] = []
	if mine:
		for seat in game.player_count:
			if seat != current:
				pickable.append(seat)
	roster.set_targetable_seats(pickable)
	board.set_clickable_players(pickable)
	var holding_bomb := mine and game.must_swap_with_player(current)
	board.set_market_clickable(mine and not holding_bomb)
	if not _revealing and not _events.is_busy():
		_turn_up_current_card()
		_sync_player_cards()
	status_label.text = _status_text(mine)


# --- Turn timer ----------------------------------------------------------------------------------------------------

## The clock itself is the shared TurnClock (see _ready): it starts when a new turn is ready to be played, hides
## between turns, and the host sends "timeout" when it runs out (GemMarketExchangeGame.turn_clock_serial()).


## Cursed mode, once the cursed zone is face up: which gem it cursed (e.g. " · cursed gem: emerald").
func _curse_note() -> String:
	if not game.is_cursed_mode() or game.discard == GemMarketCards.UNKNOWN or not game.is_revealed():
		return ""
	return " · cursed gem: %s" % GemMarketCards.kind_of(game.discard)


func _status_text(mine: bool) -> String:
	if _dealing:
		return "Shuffling the gems..."
	if _revealing:
		return "Revealing the cards..."
	match game.phase:
		GemMarketExchangeGame.Phase.READY:
			return "Shuffling the gems..."
		GemMarketExchangeGame.Phase.ROUND_OVER:
			return "Round %d revealed%s" % [game.round_number, _curse_note()]
		GemMarketExchangeGame.Phase.MATCH_OVER:
			return _results_title()
	if _events.is_busy():
		return ""
	var current := game.current_player_id()
	var choices := "swap with a player, a common card or the %s" % ("cursed zone" if game.is_cursed_mode() else "discard")
	if controller.local_player_id == -1:
		if game.must_swap_with_player(current):   # their card is face up for them, so this gives nothing away
			return "%s: an amethyst! Swap it with another player" % PlayerInfo.display_name(current)
		return "%s: %s" % [PlayerInfo.display_name(current), choices]
	if mine:
		if game.must_swap_with_player(current):
			return "Your turn: you hold an amethyst, so swap it with another player"
		return "Your turn: " + choices
	if controller.is_spectator():
		return "%s is deciding" % PlayerInfo.display_name(current)
	return "Waiting for %s" % PlayerInfo.display_name(current)


# --- Events ------------------------------------------------------------------------------------

func _play_batch(events: Array) -> void:
	var generation := _generation
	var reveal: Dictionary = {}
	var dealt := false
	var swaps: Array = []
	var timeouts: Array = []
	for event in events:
		match StringName(event["type"]):
			GemMarketExchangeGame.EV_TIMED_OUT:
				timeouts.append(event)
			GemMarketExchangeGame.EV_REVEALED:
				reveal = event
			GemMarketExchangeGame.EV_ROUND_STARTED:
				dealt = true
			GemMarketExchangeGame.EV_SWAPPED:
				swaps.append(event)
	if reveal.is_empty():
		await _play_plain(events, dealt, swaps, generation)
		if generation == _generation:
			await _play_timeouts(timeouts, generation)
	else:
		await _play_timeouts(timeouts, generation)
		if generation != _generation:
			return
		# The swap that ended the round still crosses the table before the reveal, and if it was the local
		# player's, their own card turns over to the one they got (it used to stay the old one until the reveal).
		var seat := controller.local_player_id
		var mine_view: GemMarketCardView = card_views[seat] if seat >= 0 and seat < card_views.size() else null
		var old_mine: int = mine_view.card if mine_view != null and mine_view.face_up else -1
		await _play_swaps(swaps, generation, old_mine)
		if generation != _generation:
			return
		await _play_reveal(reveal, generation)


func _play_plain(_events_played: Array, dealt: bool, swaps: Array, generation: int) -> void:
	var seat := controller.local_player_id
	var mine_view: GemMarketCardView = card_views[seat] if seat >= 0 and seat < card_views.size() else null
	var old_mine: int = mine_view.card if mine_view != null and mine_view.face_up else -1
	_shown_scores = game.scores.duplicate()
	if dealt:
		await _play_deal(generation)
		return
	_sync_all()
	await _play_swaps(swaps, generation, old_mine)
	if generation != _generation:
		return
	if _events.pending() > 0 and not swaps.is_empty():   # more moves waiting (online): a breath between them
		await Motion.pause(self, BACKLOG_PAUSE)


## Swaps crossing the table. If the local player's card changed (`old_mine` is what it showed before, -1 when it
## wasn't face up), it keeps showing the old one until the swap has landed, then turns over to the new one.
func _play_swaps(swaps: Array, generation: int, old_mine: int) -> void:
	var seat := controller.local_player_id
	var mine_view: GemMarketCardView = card_views[seat] if seat >= 0 and seat < card_views.size() else null
	var mine_changed := mine_view != null and old_mine != -1 \
			and game.card_of(seat) != old_mine and game.card_of(seat) != GemMarketCards.UNKNOWN
	if mine_changed:
		mine_view.show_card(old_mine)
	for event in swaps:
		await _fly_swap(event)
		if generation != _generation:
			return
	if mine_changed:
		await mine_view.flip_to(game.card_of(seat))


## Out of time: the status line says so for a moment and that player's card gives a little pop (it stays put).
func _play_timeouts(timeouts: Array, generation: int) -> void:
	for event in timeouts:
		var seat := int(event["player_id"])
		status_label.text = "Time's up! You don't swap this turn" if seat == controller.local_player_id \
				else "Time's up! %s doesn't swap this turn" % PlayerInfo.display_name(seat)
		if seat >= 0 and seat < card_views.size():
			card_views[seat].pop()
		await Motion.pause(self, 1.1)
		if generation != _generation:
			return


## A new round: last round's cards fly back into the deck, it shuffles, and it deals one card to each player (in
## the order they will play), then the three common-zone cards and the discard. Each card lands face down; then a
## seated player's own card turns over. Anything the deck has left over stays in it.
func _play_deal(generation: int) -> void:
	_dealing = true
	status_label.text = "Shuffling the gems..."
	round_label.text = "Round %d of %d" % [maxi(game.round_number, 1), game.total_rounds()]
	refresh_round_tracker()
	var stale := func() -> bool: return generation != _generation
	# Last round's cards, still on the table as they were, go back into the deck.
	var on_table: Array = []
	for view in board.common_slots + [board.discard] + card_views:
		if not (view as PlayingCard).is_empty():
			on_table.append(view)
	if not on_table.is_empty():
		await board.deck.collect(on_table, self, func(index: int) -> void: (on_table[index] as GemMarketCardView).show_empty())
		if stale.call():
			return
	board.deck.set_count(GemMarketCards.card_count())
	for seat in card_views.size():
		card_views[seat].show_empty()
		roster.seats[seat].set_score(_shown_scores[seat])
	board.show_empty()
	await board.deck.shuffle()
	if stale.call():
		return
	# Deal in the order the round is played: the snake's first lap, then the common zone, then the discard.
	board.set_player_order(game.play_order())
	roster.refresh_order()
	var targets: Array[GemMarketCardView] = []
	for seat in game.play_order():
		targets.append(card_views[seat])
	targets.append_array(board.common_slots)
	targets.append(board.discard)
	var rects: Array = targets.map(func(view: GemMarketCardView) -> Rect2: return view.card_global_rect())
	await board.deck.deal(rects, self, func(index: int) -> void:
		targets[index].show_back()
		targets[index].pop())
	if stale.call():
		return
	var seat := controller.local_player_id
	if seat >= 0 and seat < card_views.size() and game.card_of(seat) != GemMarketCards.UNKNOWN:
		await Motion.pause(self, 0.2)
		if stale.call():
			return
		await card_views[seat].flip_to(game.card_of(seat))
		if stale.call():
			return
	_dealing = false
	_sync_all()


## The two cards of a swap cross the table: the actor's card goes to the other place and the other card
## comes to the actor. Both are face down on the table (what a card is is never shown here), so the flying
## copies are card backs. The real cards are already drawn in their new state; they are hidden while the
## copies fly, and shown again as each copy lands.
func _fly_swap(event: Dictionary) -> void:
	var actor_view := card_views[int(event["player_id"])]
	var other_view: GemMarketCardView
	match String(event["zone"]):
		"player":
			other_view = card_views[int(event["index"])]
		"common":
			other_view = board.common_slots[int(event["index"])]
		_:
			other_view = board.discard
	var moves: Array = []
	for pair in [[actor_view, other_view], [other_view, actor_view]]:
		var ghost := (pair[0] as PlayingCard).make_ghost(self)
		ghost.show_back()   # face down on the table: what a card is is never shown in flight
		moves.append([ghost, (pair[1] as PlayingCard).card_global_rect()])
	actor_view.modulate.a = 0.0
	other_view.modulate.a = 0.0
	await PlayingCard.fly_ghosts(self, moves)
	if is_instance_valid(actor_view):
		actor_view.modulate.a = 1.0
	if is_instance_valid(other_view):
		other_view.modulate.a = 1.0


func _play_reveal(reveal: Dictionary, generation: int) -> void:
	var gains: Array[int] = game.last_gains
	_revealing = true
	_shown_scores = game.scores.duplicate()
	for seat in _shown_scores.size():
		_shown_scores[seat] -= gains[seat]
	# Everything still face down.
	roster.clear_marks()
	for seat in card_views.size():
		if seat != controller.local_player_id:   # a seated player's own card stays face up
			card_views[seat].show_back()
		roster.seats[seat].set_score(_shown_scores[seat])
	board.show_backs()
	_refresh_input()
	await Motion.pause(self, 0.6)
	var stale := func() -> bool: return generation != _generation
	if stale.call():
		return
	# The common zone first: it sets the multipliers. In cursed mode the cursed zone next: it says who is cursed.
	for slot in GemMarketTable.COMMON_SLOTS:
		await board.common_slots[slot].flip_to(game.common[slot])
		if stale.call():
			return
		await Motion.pause(self, REVEAL_STEP)
	if game.is_cursed_mode():
		await board.discard.flip_to(game.discard)
		if stale.call():
			return
		status_label.text = "Revealing the cards... cursed gem: %s" % GemMarketCards.kind_of(game.discard)
		await Motion.pause(self, REVEAL_STEP)
	await Motion.pause(self, 0.25)
	# Then every player's card, with what it earned.
	for seat in card_views.size():
		if stale.call():
			return
		var panel := roster.seats[seat]
		var view := card_views[seat]
		if view.face_up and view.card == game.card_of(seat):   # a seated player's own card: already face up
			view.pop()
		else:
			await view.flip_to(game.card_of(seat))
		_shown_scores[seat] += gains[seat]
		panel.set_score(_shown_scores[seat])
		panel.pop_score()
		await Motion.pause(self, REVEAL_STEP)
	if stale.call():
		return
	if not game.is_cursed_mode():
		await board.discard.flip_to(game.discard)
		if stale.call():
			return
	_revealing = false
	_shown_scores = game.scores.duplicate()
	_sync_all()
	await Motion.pause(self, SUMMARY_DELAY)
	if stale.call():
		return
	_show_summary()


func _on_state_replaced() -> void:
	_generation += 1
	_events.abandon()
	_summary_up = false
	_revealing = false
	_dealing = false
	_deal_requested = false
	clock.reset()   # a fresh state: the turn up gets a fresh clock
	_shown_scores = game.scores.duplicate()
	_sync_all()
	if game.phase == GemMarketExchangeGame.Phase.MATCH_OVER:
		_summary_later()
	_request_deal.call_deferred()


func _summary_later() -> void:
	var generation := _generation
	await Motion.pause(self, SUMMARY_DELAY)
	if generation == _generation:
		_show_summary()


# --- Round summary and results -----------------------------------------------------------------

func _show_summary() -> void:
	if game == null or _summary_up:
		return
	match game.phase:
		GemMarketExchangeGame.Phase.ROUND_OVER:
			_summary_up = true
			request_round_summary.emit(_summary_entries(), game.round_number)
		GemMarketExchangeGame.Phase.MATCH_OVER:
			_summary_up = true
			request_match_results.emit(_summary_entries(), _results_title())


func _results_title() -> String:
	var winners := game.winner_ids
	if winners.size() == 1:
		return "You win!" if winners[0] == controller.local_player_id else "%s wins!" % PlayerInfo.display_name(winners[0])
	if winners.size() <= 3:
		var names: Array = winners.map(func(seat: int) -> String: return PlayerInfo.display_name(seat))
		return "Tie: " + " and ".join(names)
	return "%d-way tie" % winners.size()


## Every player's icon, score and score before this round, in seat order.
func _summary_entries() -> Array:
	var entries: Array = []
	for seat in game.player_count:
		var score: int = game.scores[seat]
		entries.append({"icon": _icons[seat], "score": score, "previous_score": score - game.last_gains[seat], "rank_badges": true})
	return entries


## The round visual: 1 to 10 rounds (the "Rounds" option).
func round_track() -> Vector2i:
	if game == null:
		return Vector2i.ZERO
	return Vector2i(game.round_number, game.total_rounds())


## The player clicked through the summary: deal the next round (only the host does this online).
func round_summary_closed() -> void:
	_summary_up = false
	if game.phase == GemMarketExchangeGame.Phase.ROUND_OVER and controller.may_continue_summary() and not controller.is_spectator():
		controller.submit({"type": "next_round", "deal_seed": randi()})
