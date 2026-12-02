class_name CutlineScreen
extends GameScreenBase
## Cutline's screen. Page layout lives in scenes/game_screen.tscn; this script wires the components
## together, handles input and plays events.
##
##   bidding:  stepper + "Place bid"            -> controller.submit({"type": "bid", ...})
##   ordering: click the players in order       -> controller.submit({"type": "set_order", ...})
##   placing:  click a card in your hand on the roster, then a group
##                                              -> controller.submit({"type": "place", ...})
##   controller.events_received -> EventPlayer -> redraw / play the count
##
## THE ROSTER. Each player's seat holds their portrait with the score in a big box on its corner, and their hand
## underneath (CutlineSeatHand). The seats are drawn in turn order (the order one lap of the round runs in) once
## it is known, so the player whose turn it is moves along the row; before that they are in seat order.
##
## PRIVACY. Placed cards are face down until the round is counted: the screen draws every card's back in its
## owner's colour and only ever draws a number on the back for the seat it is allowed to show (a seated
## player's own cards; on a shared device whoever is up; nobody's for a bid). It never reads another player's
## card or bid out of the game while they are secret. (On the host the game object knows everything, since it
## runs the rules, so this discipline is the screen's.) The same goes for the hands on the roster: only the
## seat allowed to peek has its numbers showing; every other hand is face-down cards, as many as that player
## still holds (worked out from the public counts, never from their hand). A spectator or a replay sees everything.
##
## The model has always moved on to the end of a batch of events before the screen sees it, so the screen
## draws the new state first and then animates over it. The one batch with real choreography is the one
## that finishes a round: the groups are drawn face down, then every card is turned over, then they are
## counted one card at a time while the scores climb, and only then does the round summary (or the final
## result) come in.

## The two text lines under a player's hand on the roster: what they are doing (while bidding, ordering and
## counting; nothing while cards are being placed), then their coins.
const SEAT_STATUS := 0
const SEAT_COINS := 1
## The roster portraits are smaller than the strip's default: the four groups and the hands leave little room.
const ROSTER_ICON := 60.0
## Cutline's exception to the shared score placement: two rows of cards tucked under the portrait would cover the
## bottom of the number, so the score sits this much higher on the portrait's corner.
const SCORE_RAISE := 12.0
const GroupScene: PackedScene = preload("res://games/cutline/scenes/group_view.tscn")

## Time between cards being counted, and how long the finished table is left on screen.
const COUNT_STEP: float = 0.26
const SUMMARY_DELAY: float = 1.3
const FRAME_PADDING: float = 15.0
## The header row's height when there is no round visual over it.
const HEADER_HEIGHT: float = 34.0

var controller: GameController
var game: CutlineGame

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
@onready var groups_box: VBoxContainer = %Groups
@onready var bid_panel: CutlineBidPanel = %BidPanel
@onready var order_panel: CutlineOrderPanel = %OrderPanel
@onready var roster: PlayerStrip = %Roster

var group_views: Array[CutlineGroupView] = []
## One hand per seat, under that seat's portrait on the roster.
var hands: Array[CutlineSeatHand] = []
## The hand of the player this device plays for (on a shared device, whoever is up): the one that can be played from.
var hand: CutlineSeatHand:
	get:
		return hands[_hand_seat()]

var _icons: Array = []
var _events := EventPlayer.new(_play_batch)
## Bumped whenever the state is replaced under us, so a count that is playing knows to stop.
var _generation: int = 0
## The scores as drawn: they lag the model while a count is playing.
var _shown_scores: Array[int] = []
var _summary_up: bool = false
var _last_hand_seat: int = 0
var _selection_turn: int = -1
## The seats the winner of the bid has picked so far, in order (the order is sent when it is complete).
var _pending_order: Array[int] = []
## Whose bid the stepper is for (so it starts from zero for the next bidder on a shared device).
var _bid_for: int = -1


## The turn timer (option): the shared clock, the line along the bottom and the "Time's up" notice.
var turn_clock: TurnClock


func _ready() -> void:
	menu_button.pressed.connect(request_pause.emit)
	resized.connect(_resize_page)
	round_tracker_changed.connect(_resize_page)   # the header row is as tall as the round visual
	bid_panel.bid_submitted.connect(_on_bid_submitted)
	order_panel.undo.connect(_on_order_undo)
	order_panel.cleared.connect(_on_order_cleared)
	order_panel.confirmed.connect(_on_order_confirmed)
	round_label.add_theme_color_override("font_color", CutlineStyle.INK)
	status_label.add_theme_color_override("font_color", CutlineStyle.INK)
	for label in [round_label, status_label]:
		label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.85))
		label.add_theme_constant_override("outline_size", 4)
	turn_clock = TurnClock.attach(self, func() -> bool: return not _events.is_busy())
	# On a shared device the players bid one after another: a timeout is for the one bidding now.
	turn_clock.extra = func() -> Dictionary:
		if controller != null and controller.local_player_id == -1 and game != null and game.next_bidder() >= 0:
			return {"player": game.next_bidder()}
		return {}


## Lines the Limit / Cards text up beside the longest row of card slots.
func _align_groups() -> void:
	var most := 0
	for view in group_views:
		most = maxi(most, view.chip_count())
	for view in group_views:
		view.set_slot_columns(most)
		view.reserve_info_width()


func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as CutlineGame
	turn_clock.bind(controller)
	background.texture = controller.look.background()
	_resize_page()

	for seat in game.player_count:
		_icons.append(controller.look.icon(seat))
	for index in game.groups.size():
		var view := GroupScene.instantiate() as CutlineGroupView
		view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view.size_flags_vertical = Control.SIZE_EXPAND_FILL
		groups_box.add_child(view)
		view.setup(index, _icons)
		view.chosen.connect(_on_group_chosen)
		view.card_counted.connect(_on_card_counted)
		group_views.append(view)
	roster.max_icon_size = ROSTER_ICON
	roster.setup(_icons, game)   # the strip draws the seats in turn order (CutlineGame.play_order)
	roster.seat_chosen.connect(_on_seat_chosen)
	for seat in game.player_count:
		var seat_hand := CutlineSeatHand.new()
		seat_hand.set_owner_name(PlayerInfo.display_name(seat))
		seat_hand.set_owner_seat(seat)
		seat_hand.card_chosen.connect(func(_value: int) -> void: _refresh_input())
		roster.seats[seat].add_content(seat_hand)
		roster.seats[seat].set_hand_headroom(CutlineSeatHand.headroom())
		roster.seats[seat].set_score_raise(SCORE_RAISE)
		hands.append(seat_hand)

	_events.idle.connect(_refresh_input)
	controller.events_received.connect(func(events: Array) -> void: _events.enqueue_one(events))
	controller.state_replaced.connect(_on_state_replaced)
	_shown_scores = game.scores()
	_sync_all()
	if game.phase == CutlineGame.Phase.MATCH_OVER:   # opened on a finished match (a replay's end, a late spectator)
		_summary_later()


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


# --- Input -----------------------------------------------------------------------------------

func _on_group_chosen(index: int) -> void:
	if not _my_turn() or hand.selected_value == 0:
		return
	var card := hand.selected_value
	hand.clear_selection()
	controller.submit({"type": "place", "card": card, "group": index})


func _on_bid_submitted(amount: int) -> void:
	var bidder := _bidder_seat()
	if bidder >= 0 and not _events.is_busy():
		controller.submit({"type": "bid", "player": bidder, "amount": amount})


## The winner of the bid clicks the players in the order they should place.
func _on_seat_chosen(seat: int) -> void:
	if _orderer_seat() < 0 or _events.is_busy() or _pending_order.has(seat) or _pending_order.size() >= game.player_count:
		return
	_pending_order.append(seat)
	if _pending_order.size() == game.player_count - 1:   # only one left: there is no choice to make
		for other in game.player_count:
			if not _pending_order.has(other):
				_pending_order.append(other)
	_sync_all()


func _on_order_undo() -> void:
	if _pending_order.is_empty():
		return
	if _pending_order.size() == game.player_count:   # the last one was filled in for them: take back their last pick too
		_pending_order.pop_back()
	_pending_order.pop_back()
	_sync_all()


func _on_order_cleared() -> void:
	_pending_order.clear()
	_sync_all()


func _on_order_confirmed() -> void:
	if _orderer_seat() < 0 or _pending_order.size() != game.player_count or _events.is_busy():
		return
	var order := _pending_order.duplicate()
	_pending_order.clear()
	controller.submit({"type": "set_order", "order": order})


## The seat this device bids for right now: the local player (until they have bid); on a shared device the
## next player who hasn't. -1: nobody (a spectator, or this player's bid is in).
func _bidder_seat() -> int:
	if game.phase != CutlineGame.Phase.BIDDING or controller.is_spectator():
		return -1
	if controller.local_player_id >= 0:
		return -1 if game.players[controller.local_player_id].has_bid() else controller.local_player_id
	return game.next_bidder()


## The seat this device sets the order for: the winner of the bid, if this device is theirs.
func _orderer_seat() -> int:
	if game.phase != CutlineGame.Phase.ORDERING or controller.is_spectator():
		return -1
	if controller.local_player_id == -1 or controller.local_player_id == game.bid_winner:
		return game.bid_winner
	return -1


## May this device place a card right now?
func _my_turn() -> bool:
	if game.phase != CutlineGame.Phase.DRAFTING or _events.is_busy() or _summary_up or controller.is_spectator():
		return false
	return controller.local_player_id == -1 or controller.local_player_id == game.current_player_id()


# --- Drawing ---------------------------------------------------------------------------------

## Draws everything from the model (the groups as the model holds them, counted or not).
func _sync_all() -> void:
	round_label.text = "Round %d of %d" % [game.round_number, game.rounds_total]
	refresh_round_tracker()
	if game.phase != CutlineGame.Phase.ORDERING:
		_pending_order.clear()
	var counted := game.phase == CutlineGame.Phase.ROUND_OVER or game.phase == CutlineGame.Phase.MATCH_OVER
	for index in group_views.size():
		group_views[index].show_group(game.groups[index], counted and game.groups[index].resolved, _peek_seat(), controller.is_spectator())
	_align_groups()
	_sync_roster()
	_refresh_input()


## The one seat whose face-down numbers may be drawn: this device's own player (a shared device: whoever is
## up); nobody for a spectator, who sees everything open instead.
func _peek_seat() -> int:
	if controller.is_spectator():
		return -1
	return _hand_seat()


## The seats left to right: in turn order (one lap of the round) once it is known, otherwise in seat order.
func _sync_roster() -> void:
	roster.refresh_order()
	var drafting := game.phase == CutlineGame.Phase.DRAFTING
	var picking := _orderer_seat() >= 0
	var calm := not _events.is_busy()
	roster.set_active_seat(game.current_player_id() if drafting and calm else -1)
	var pickable: Array[int] = []
	if picking and calm and _pending_order.size() < game.player_count:
		for seat in game.player_count:
			if not _pending_order.has(seat):
				pickable.append(seat)
	roster.set_targetable_seats(pickable)
	for seat in game.player_count:
		var panel := roster.seats[seat]
		panel.set_score(_shown_scores[seat])
		match game.phase:
			CutlineGame.Phase.BIDDING:
				panel.set_line(SEAT_STATUS, "bid is in" if game.players[seat].has_bid() else "bidding...", CutlineStyle.GOOD if game.players[seat].has_bid() else CutlineStyle.MUTED)
			CutlineGame.Phase.ORDERING:
				if seat == game.bid_winner:
					panel.set_line(SEAT_STATUS, "won the bid", CutlineStyle.GOOD)
				else:
					panel.set_line(SEAT_STATUS, "")
			CutlineGame.Phase.DRAFTING:
				panel.set_line(SEAT_STATUS, "")   # whose turn it is shows on the roster itself
			_:
				panel.set_line(SEAT_STATUS, "")   # what a round earned shows on the score itself
		if game.uses_bidding():   # without bidding there are no coins, so the seat has no second line
			panel.set_line(SEAT_COINS, _coins_text(seat), CutlineStyle.GOOD if seat == game.bid_winner and game.phase != CutlineGame.Phase.BIDDING else CutlineStyle.MUTED)


## "15 coins", with the bid once everybody's is public. Empty when the order isn't bid for.
func _coins_text(seat: int) -> String:
	if not game.uses_bidding():
		return ""
	var coins := game.players[seat].coins
	var text := "%d coin%s" % [coins, "" if coins == 1 else "s"]
	if game.phase == CutlineGame.Phase.ORDERING or game.phase == CutlineGame.Phase.DRAFTING:
		var bid := game.players[seat].bid
		if bid >= 0:
			text += "  (bid %d)" % bid
	return text


## What can be clicked now and what the status line says. Runs after every redraw and whenever the
## event player goes idle (input is locked while it plays).
func _refresh_input() -> void:
	var mine := _my_turn()
	var current := game.current_player_id()
	if current != _selection_turn:   # a different player's turn (shared device): nothing carries over
		_selection_turn = current
		_clear_selections()
	_sync_hands(mine)
	_refresh_bid_panel()
	_refresh_order_panel()
	for view in group_views:
		view.set_targetable(mine and hand.selected_value != 0)
	_sync_roster()
	_set_status(_status_text(mine))


## Every seat's hand: numbers for the one seat that may see them (clickable on its turn), face-down cards for
## the rest, everything open for a spectator or a replay.
func _sync_hands(mine: bool) -> void:
	var open_seat := _open_hand_seat()
	for seat in game.player_count:
		var player := game.players[seat]
		if controller.is_spectator():
			hands[seat].show_open(player.hand, false)
		elif seat == open_seat:
			hands[seat].show_open(player.hand, mine)
		else:
			hands[seat].show_hidden(_cards_held(seat), PlayerInfo.color(seat))


## The seat whose numbers are drawn: a seated player's own seat (any time), or on a shared device whoever is up
## (only while cards are being placed, since the device changes hands between the other phases). -1: nobody's.
func _open_hand_seat() -> int:
	if controller.is_spectator():
		return -1
	if controller.local_player_id >= 0:
		return controller.local_player_id
	return _hand_seat() if game.phase == CutlineGame.Phase.DRAFTING else -1


## How many cards a seat still holds, from what is public (finished rounds and the count of placed cards),
## never from their hand.
func _cards_held(seat: int) -> int:
	var player := game.players[seat]
	return maxi(0, CutlinePlayer.SETS * CutlinePlayer.VALUES.size() - player.played.size() - player.placed.size())


func _clear_selections() -> void:
	for seat_hand in hands:
		seat_hand.clear_selection()


func _refresh_bid_panel() -> void:
	var show := game.phase == CutlineGame.Phase.BIDDING and not controller.is_spectator()
	bid_panel.visible = show
	if not show:
		_bid_for = -1
		return
	var bidder := _bidder_seat()
	if bidder < 0:
		bid_panel.show_waiting("Your bid is in")
		_bid_for = -1
		return
	if bidder != _bid_for:   # a new bidder starts again from zero
		_bid_for = bidder
		bid_panel.reset()
	var who := "Your bid" if controller.local_player_id == bidder else "%s's bid" % PlayerInfo.display_name(bidder)
	bid_panel.show_bidding(who, game.players[bidder].coins)


func _refresh_order_panel() -> void:
	var show := game.phase == CutlineGame.Phase.ORDERING and not controller.is_spectator()
	order_panel.visible = show
	if not show:
		return
	var orderer := _orderer_seat()
	var winner_name := PlayerInfo.display_name(game.bid_winner)
	if orderer >= 0:
		var who := "You won the bid" if controller.local_player_id == orderer else "%s won the bid" % winner_name
		order_panel.show_choosing("%s with %d coins: choose the placement order" % [who, game.bid_paid], _pending_order.size(), game.player_count)
	else:
		order_panel.show_waiting("%s won the bid with %d coins and is choosing the order" % [winner_name, game.bid_paid])


func _status_text(_mine: bool) -> String:
	match game.phase:
		CutlineGame.Phase.BIDDING:
			var bidder := _bidder_seat()
			if controller.is_spectator():
				return "Everyone is bidding for the order"
			if bidder < 0:
				return "Waiting for the other bids"
			if controller.local_player_id == -1:
				return "%s: place your bid for the placement order" % PlayerInfo.display_name(bidder)
			return "Place your bid for the placement order"
		CutlineGame.Phase.ORDERING:
			if _orderer_seat() >= 0:
				return "Choose the placement order: %d of %d" % [_pending_order.size(), game.player_count]
			return "%s is choosing the order" % PlayerInfo.display_name(game.bid_winner)
		CutlineGame.Phase.ROUND_OVER:
			return "Round %d counted" % game.round_number
		CutlineGame.Phase.MATCH_OVER:
			return _results_title()
	# Cards are being placed: whose turn it is shows on the roster, so the header has nothing to say.
	return ""


## The status line, in its own row under the round visual. With eight players the page is full, so the row is
## only there when it has something to say: not while cards are placed (whose turn it is shows on the roster),
## and not while the bid or order panel is open (the panel says the same).
func _set_status(text: String) -> void:
	status_label.text = text
	status_row.visible = text != "" and not (bid_panel.visible or order_panel.visible)


## Whose hand to show: this device's own player, or on a shared device whoever is up. (Never shown to a
## spectator: see _refresh_input.)
func _hand_seat() -> int:
	if controller.local_player_id >= 0:
		return controller.local_player_id
	var current := game.current_player_id()
	if current >= 0:
		_last_hand_seat = current
	return _last_hand_seat


# --- Events ----------------------------------------------------------------------------------

func _play_batch(events: Array) -> void:
	var generation := _generation
	var round_end := false
	for event in events:
		if StringName(event["type"]) == CutlineGame.EV_ROUND_RESOLVED:
			round_end = true
	if not round_end:
		_shown_scores = game.scores()
		_sync_all()
		for event in events:
			match StringName(event["type"]):
				CutlineGame.EV_CARD_PLACED:
					await _fly_placed_card(event)
					if generation != _generation:
						return
				CutlineGame.EV_BIDS_REVEALED:
					for panel in roster.seats:
						panel.pop_line(SEAT_COINS)
		return

	# The batch that finishes a round. Draw the groups face down, turn the cards over, then count them.
	var gains: Array[int] = game.last_gains
	_shown_scores = game.scores()
	for seat in _shown_scores.size():
		_shown_scores[seat] -= gains[seat]
	round_label.text = "Round %d of %d" % [game.round_number, game.rounds_total]
	refresh_round_tracker()
	for index in group_views.size():
		group_views[index].show_group(game.groups[index], false)   # face down: nobody's numbers
		group_views[index].set_targetable(false)
	_align_groups()
	roster.clear_marks()
	for seat in roster.seats.size():
		roster.seats[seat].set_score(_shown_scores[seat])
		roster.seats[seat].set_line(SEAT_STATUS, "")
	_sync_hands(false)   # nothing can be played while the round is counted
	_set_status("Turning the cards over...")
	await Motion.pause(self, 0.7)
	var stale := func() -> bool: return generation != _generation
	for view in group_views:
		if stale.call():
			return
		_set_status("Counting group %s..." % CutlineGroup.NAMES[view.index])
		await view.reveal(game.groups[view.index], COUNT_STEP, stale)
	if stale.call():
		return
	_shown_scores = game.scores()
	_sync_all()
	await Motion.pause(self, SUMMARY_DELAY)
	if stale.call():
		return
	_show_summary()


## A card was just placed: it travels face down from its owner's hand to its slot in the group (the shared card
## flight, Motion.CARD_MOVE_TIME) and settles there without a pop. The table is already drawn in its new state, so the chip
## is hidden while its copy is in the air.
func _fly_placed_card(event: Dictionary) -> void:
	var view := group_views[int(event["group"])]
	var chip := view.chip_for(int(event["order"]))
	if chip == null:
		return
	var seat := int(event["player_id"])
	var from := hands[seat].slot_played_from(int(event["card"])) if seat >= 0 and seat < hands.size() else null
	if from != null and from.is_visible_in_tree() and chip.is_visible_in_tree():
		var ghost := from.make_ghost(self)
		ghost.show_back(CutlineCards.back(seat))
		chip.modulate.a = 0.0
		await PlayingCard.fly_ghosts(self, [[ghost, chip.card_global_rect()]])
		if not is_instance_valid(chip):
			return
		chip.modulate.a = 1.0


## A card was counted: its owner's score climbs by what it earned.
func _on_card_counted(entry: Dictionary) -> void:
	var points := int(entry["points"])
	if points <= 0:
		return
	var seat := int(entry["seat"])
	_shown_scores[seat] += points
	roster.seats[seat].set_score(_shown_scores[seat])
	roster.seats[seat].pop_score()


func _on_state_replaced() -> void:
	turn_clock.reset()   # a fresh state: whoever is up gets a fresh clock
	_generation += 1
	_events.abandon()
	_summary_up = false
	_shown_scores = game.scores()
	_selection_turn = -1
	_pending_order.clear()
	_bid_for = -1
	_clear_selections()
	_sync_all()
	if game.phase == CutlineGame.Phase.MATCH_OVER:
		_summary_later()


func _summary_later() -> void:
	var generation := _generation
	await Motion.pause(self, SUMMARY_DELAY)
	if generation == _generation:
		_show_summary()


# --- Round summary and results ---------------------------------------------------------------

func _show_summary() -> void:
	if game == null or _summary_up:
		return
	match game.phase:
		CutlineGame.Phase.ROUND_OVER:
			_summary_up = true
			request_round_summary.emit(_summary_entries(), game.round_number)
		CutlineGame.Phase.MATCH_OVER:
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
		var score: int = game.players[seat].score
		entries.append({"icon": _icons[seat], "score": score, "previous_score": score - game.last_gains[seat], "rank_badges": true})
	return entries


## The round visual: 2 to 4 rounds (the "Rounds" option).
func round_track() -> Vector2i:
	if game == null:
		return Vector2i.ZERO
	return Vector2i(game.round_number, game.rounds_total)


## The player clicked through the summary: start the next round (only the host does this online).
func round_summary_closed() -> void:
	_summary_up = false
	if game.phase == CutlineGame.Phase.ROUND_OVER and controller.may_continue_summary():
		controller.submit({"type": "next_round"})
