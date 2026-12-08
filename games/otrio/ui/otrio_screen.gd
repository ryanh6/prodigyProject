class_name OtrioScreen
extends GameScreenBase
## Page composition, input and event playback for Otrio. The layout lives in game_screen.tscn: the header (round or
## points to win, Menu), the board in the middle, what is happening on the left, and on the right the turn column:
## whoever is up, large (a PlayerPanel), and their rings as a picker (OtrioSupplyView). The players run along the bottom
## in the shared PlayerStrip, in the order they play this round (OtrioGame.play_order), each with the rings they have
## left as their hand. The shared TurnClock keeps the turn timer (the gold line along the bottom of the screen).
##
## Pattern as everywhere:
##     click -> component signal -> controller.submit(command); events -> EventPlayer -> animate -> redraw from the rules
##
## The rules have already moved on to the end of a batch when its events arrive, so while they play the board, the
## supplies, the scores and whose turn it is are drawn from `_shown_*`, moved along event by event: a ring flies from
## the turn column's picker to its slot and lands there, and a scored line is stroked across the board. When playback
## is idle everything is redrawn from the rules.
##
## Who may act on this device (`_may_act`): on a shared device everybody who isn't a bot; online and against bots only
## your own seat; a spectator or a replay nobody. To play: choose a ring size in the picker (or keys 1, 2, 3), then
## click a space with that slot free.

## Emitted when event playback has finished and the screen is redrawn (tests wait for it).
signal settled

## Seconds between a board ending (or the match) and the round summary (or the final results) sliding in.
const SUMMARY_DELAY := 1.2
## Holds while events play, so a point, a skipped turn or a full board can be read.
const SCORE_BEAT := 0.9
const SKIP_BEAT := 0.8
const END_BEAT := 0.6
## The rings leave the board this fast when it is cleared for the next round.
const CLEAR_TIME := 0.3
## The strip's largest portrait, and its rings (the large one's height) under it.
const ROSTER_ICON := 64.0
const ROSTER_RING := 24.0
const ROSTER_RING_TWO_COLOURS := 20.0
## The turn column: the portrait of whoever is up, and the picker's large ring.
const TURN_ICON := 96.0
const PICKER_RING := 66.0

const PANEL_SCENE: PackedScene = preload("res://scenes/core/player_panel.tscn")
const SUPPLY_SCENE: PackedScene = preload("res://games/otrio/scenes/supply_view.tscn")

var controller: GameController
var game: OtrioGame
var local_player_id: int = -1
var clock: TurnClock

@onready var background: TextureRect = %Background
@onready var page: Control = %Page
@onready var layout: VBoxContainer = %Layout
@onready var header: HBoxContainer = %Header
@onready var round_label: Label = %RoundLabel
@onready var menu_button: Button = %MenuButton
@onready var goal_label: Label = %GoalLabel
@onready var status_label: Label = %StatusLabel
@onready var board_view: OtrioBoardView = %BoardView
@onready var turn_slot: CenterContainer = %TurnSlot
@onready var picker: OtrioSupplyView = %Picker
@onready var pick_hint: Label = %PickHint
@onready var roster: PlayerStrip = %Roster
@onready var fly_layer: Control = %FlyLayer

## The portrait of whoever is up, in the turn column.
var turn_panel: PlayerPanel
## Each seat's rings in the strip: seat -> {colour: OtrioSupplyView}.
var hands: Array = []
## The ring size this device has chosen for its next ring (-1: none yet).
var selected_size: int = -1

var _events: EventPlayer
var _shown_cells: Array = []        # [cell][size] = colour, as drawn right now
var _shown_stock: Dictionary = {}   # colour -> [small, medium, large], as drawn right now
var _shown_scores: Array = []
var _shown_colour: int = -1          # whose colour is up, as far as playback has got
var _shown_round: int = 0
var _note: String = ""               # a passing message for the status line (a point, a skipped turn), "" for none
var _summary_up: bool = false
var _summary_waiting: bool = false
var _gen: int = 0                    # bumped when the state is replaced: playback from before it stops quietly


func _ready() -> void:
	menu_button.pressed.connect(request_pause.emit)
	board_view.cell_chosen.connect(_on_cell_chosen)
	picker.size_chosen.connect(_on_size_chosen)
	picker.ring_height = PICKER_RING
	picker.count_font_size = 16
	_events = EventPlayer.new(_play_event)
	_events.idle.connect(_on_idle)
	roster.max_icon_size = ROSTER_ICON
	turn_panel = PANEL_SCENE.instantiate() as PlayerPanel
	turn_slot.add_child(turn_panel)
	turn_panel.set_icon_size(TURN_ICON)
	turn_panel.set_line(0, "")   # keeps its height from the start, so nothing under it moves later
	turn_panel.line(0).add_theme_font_size_override("font_size", 18)
	resized.connect(_resize_page)
	round_tracker_changed.connect(_resize_page)   # the header row is as tall as the round visual
	# The turn timer: a turn's time starts once the last ring has landed.
	clock = TurnClock.attach(self, func() -> bool: return not _events.is_busy())
	_resize_page()


## Solo bots wait while the screen is still showing something (GameController.screen_busy).
func _process(_delta: float) -> void:
	if controller != null:
		controller.screen_busy = _events.is_busy() or _summary_up


func _exit_tree() -> void:
	if controller != null:
		controller.screen_busy = false


## Keeps the page inside the gold frame of the background; the containers do the rest.
func _resize_page() -> void:
	if page == null:
		return
	var bounds := FrameLayout.inner_rect(size, 15)
	page.position = bounds.position
	page.size = bounds.size
	layout.position = Vector2.ZERO
	layout.size = bounds.size
	header.custom_minimum_size.y = maxf(34.0, round_tracker_bottom() - bounds.position.y)


func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as OtrioGame
	local_player_id = controller.local_player_id
	clock.bind(controller)
	background.texture = controller.look.background()
	var icons: Array = []
	for seat in game.player_count:
		icons.append(controller.look.icon(seat))
	roster.setup(icons, game)   # the strip draws the seats in the order they play (OtrioGame.play_order)
	hands = []
	for panel in roster.seats:
		panel.show_player(panel.seat, _player_name(panel.seat), controller.look.icon(panel.seat))
		var hand := VBoxContainer.new()
		hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hand.add_theme_constant_override("separation", 0)
		var views := {}
		for colour in game.players[panel.seat].colours:
			var view := SUPPLY_SCENE.instantiate() as OtrioSupplyView
			view.ring_height = ROSTER_RING if game.player_count > 2 else ROSTER_RING_TWO_COLOURS
			view.count_font_size = 11
			hand.add_child(view)
			views[colour] = view
		panel.add_hand(hand)
		panel.set_score(0)
		hands.append(views)
	controller.events_received.connect(_events.enqueue)
	controller.state_replaced.connect(_on_state_replaced)
	_sync()
	if game.phase != OtrioGame.Phase.PLAYING:   # opened on a finished board or match (a replay, a late spectator)
		_schedule_summary()


func is_animating() -> bool:
	return _events != null and _events.is_busy()


# --- Who may act ----------------------------------------------------------------------------------------------------

func _player_name(seat: int) -> String:
	var text := PlayerInfo.display_name(seat)
	return text + " (you)" if seat == local_player_id and local_player_id >= 0 else text


## May this device act for `seat`? (Bots act through the controller, a spectator never.)
func _may_act(seat: int) -> bool:
	if seat < 0 or controller == null or controller.is_spectator() or controller.is_bot(seat) or controller is ReplayController:
		return false
	return local_player_id == -1 or local_player_id == seat


## Can this device put a ring down right now?
func _can_place() -> bool:
	return game != null and game.phase == OtrioGame.Phase.PLAYING and _may_act(game.current_player()) and not _events.is_busy()


# --- Input ----------------------------------------------------------------------------------------------------------

func _on_size_chosen(ring_size: int) -> void:
	if not _can_place() or not game.playable_sizes(game.current_colour()).has(ring_size):
		return
	selected_size = ring_size
	_refresh_controls()


func _on_cell_chosen(cell: int) -> void:
	if not _can_place() or selected_size < 0:
		return
	var command := {"type": "place", "player": game.current_player(), "cell": cell, "size": selected_size}
	if game.validate(command, game.current_player() if local_player_id >= 0 else -1) != "":
		return
	board_view.clear_targets()
	controller.submit(command)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var ring_size := [KEY_1, KEY_2, KEY_3].find(key.keycode)
	if ring_size >= 0 and _can_place():
		_on_size_chosen(ring_size)
		get_viewport().set_input_as_handled()


# --- Events ---------------------------------------------------------------------------------------------------------

func _play_event(event: Dictionary) -> void:
	var generation := _gen
	match StringName(event["type"]):
		OtrioGame.EV_ROUND_STARTED:
			_note = ""
			var had_rings := _shown_cells.any(func(slots: Array) -> bool: return slots.any(func(c: int) -> bool: return c != OtrioBoard.EMPTY))
			if had_rings:
				await _clear_board(generation)
				if generation != _gen:
					return
			_shown_round = int(event["round_number"])
			_shown_cells = OtrioBoard.new().cells
			for colour in game.colour_order:
				_shown_stock[colour] = [OtrioPlayer.RINGS_PER_SIZE, OtrioPlayer.RINGS_PER_SIZE, OtrioPlayer.RINGS_PER_SIZE]
			board_view.show_board(_shown_cells)
			board_view.mark_last({})
			roster.refresh_order()   # who starts has moved on: the strip glides into this round's order
			_refresh_header()
			_refresh_hands()
		OtrioGame.EV_TURN_STARTED:
			_shown_colour = int(event["colour"])
			_refresh_controls()
		OtrioGame.EV_TURN_SKIPPED:
			_note = "%s has no ring that fits: skipped." % _colour_owner_text(int(event["colour"]))
			_refresh_status()
			await Motion.pause(self, SKIP_BEAT)
		OtrioGame.EV_PLACED:
			await _play_placed(event, generation)
		OtrioGame.EV_ROUND_ENDED:
			_shown_colour = -1
			_note = "The board is full!" if String(event["reason"]) == OtrioGame.REASON_FULL else "Nobody's rings fit any more."
			_refresh_controls()
			await Motion.pause(self, END_BEAT)
		OtrioGame.EV_MATCH_ENDED:
			_shown_colour = -1
			_note = ""
			_refresh_controls()
			await Motion.pause(self, END_BEAT)


## A ring flies from the picker (whose colour is up) to its slot, lands, and any lines it completes are stroked.
func _play_placed(event: Dictionary, generation: int) -> void:
	var colour := int(event["colour"])
	var cell := int(event["cell"])
	var ring_size := int(event["size"])
	var seat := int(event["player_id"])
	board_view.clear_targets()
	selected_size = -1
	var source: OtrioRing = picker.chip(ring_size) if picker.colour == colour and picker.visible else null
	if source == null and seat < hands.size() and (hands[seat] as Dictionary).has(colour):
		source = (hands[seat][colour] as OtrioSupplyView).chip(ring_size)
	var stock: Array = _shown_stock.get(colour, [0, 0, 0])
	stock[ring_size] = maxi(int(stock[ring_size]) - 1, 0)
	_shown_stock[colour] = stock
	_refresh_hands()
	if picker.colour == colour:
		picker.show_stock(colour, stock)
	if source != null and source.is_visible_in_tree():
		var ghost := source.make_ghost(fly_layer) as OtrioRing
		ghost.show_ring(colour, ring_size)
		ghost.enabled = true
		await GameChip.fly_ghosts(fly_layer, [[ghost, board_view.cell_view(cell).ring_rect(ring_size)]]).finished
		if generation != _gen:
			return
	_shown_cells[cell][ring_size] = colour
	board_view.cell_view(cell).show_slots(_shown_cells[cell])
	board_view.mark_last({"cell": cell, "size": ring_size})
	board_view.cell_view(cell).ring_view(ring_size).pop()
	var points := int(event["points"])
	if points > 0:
		_shown_scores[seat] = int(_shown_scores[seat]) + points
		board_view.show_lines(event["lines"], colour)
		roster.seats[seat].set_score(_shown_scores[seat])
		roster.seats[seat].pop_score()
		if turn_panel.seat == seat:
			turn_panel.set_score(_shown_scores[seat])
			turn_panel.pop_score()
		_note = "%s scores %s!" % [_player_name(seat), "a point" if points == 1 else "%d points" % points]
		_refresh_status()
		await Motion.pause(self, SCORE_BEAT)
	else:
		await Motion.pause(self, Motion.POP_UP_TIME + Motion.POP_DOWN_TIME)


## The rings fade off the board before the next round's empty board.
func _clear_board(generation: int) -> void:
	var fade := Motion.tween(self)
	for view in board_view.cells:
		for ring in view.rings:
			if ring.visible:
				fade.parallel().tween_property(ring, "modulate:a", 0.0, CLEAR_TIME)
	fade.tween_interval(0.0)
	await fade.finished
	if generation != _gen:
		return
	for view in board_view.cells:
		for ring in view.rings:
			ring.modulate.a = 1.0


func _on_idle() -> void:
	_sync()
	settled.emit()
	if game.phase != OtrioGame.Phase.PLAYING:
		_schedule_summary()


func _on_state_replaced() -> void:
	_gen += 1
	_events.abandon()
	for ghost in fly_layer.get_children():
		ghost.queue_free()
	for view in board_view.cells:
		for ring in view.rings:
			ring.modulate.a = 1.0
	clock.reset()   # a fresh state: whoever is up gets a fresh clock
	_summary_up = false
	_note = ""
	selected_size = -1
	_sync()
	if game.phase != OtrioGame.Phase.PLAYING:
		_schedule_summary()


# --- Round summary and results --------------------------------------------------------------------------------------

func _schedule_summary() -> void:
	if _summary_up or _summary_waiting:
		return
	_summary_waiting = true
	var generation := _gen
	await Motion.pause(self, SUMMARY_DELAY)
	_summary_waiting = false
	if generation != _gen or _summary_up or game == null:
		return
	match game.phase:
		OtrioGame.Phase.ROUND_OVER:
			_summary_up = true
			request_round_summary.emit(_summary_entries(), game.round_number)
		OtrioGame.Phase.MATCH_OVER:
			_summary_up = true
			request_match_results.emit(_summary_entries(), _results_title())


## Every player's icon, score and score before this board, in seat order.
func _summary_entries() -> Array:
	var entries: Array = []
	for player in game.players:
		entries.append({"icon": controller.look.icon(player.seat), "score": player.score,
			"previous_score": player.score - player.round_gain, "rank_badges": true})
	return entries


func _results_title() -> String:
	var winners: Array = game.winner_ids
	if winners.size() == 1:
		return "You win!" if winners[0] == local_player_id else "%s wins!" % PlayerInfo.display_name(winners[0])
	var names: Array = winners.map(func(seat: int) -> String: return PlayerInfo.display_name(seat))
	return "Tie: " + " and ".join(names)


## The round visual: only for a fixed number of boards (first to a score has no last round).
func round_track() -> Vector2i:
	if game == null or game.plays_to_points():
		return Vector2i.ZERO
	return Vector2i(game.round_number, game.total_rounds())


## The player clicked through the summary: the next board starts (online only the host sends it).
func round_summary_closed() -> void:
	_summary_up = false
	if game.phase == OtrioGame.Phase.ROUND_OVER and controller.may_continue_summary() and not controller.is_spectator():
		controller.submit({"type": "next_round"})


# --- Drawing from the rules' state ----------------------------------------------------------------------------------

## Everything from the rules (playback is idle).
func _sync() -> void:
	if game == null:
		return
	_shown_cells = game.board.cells.duplicate(true)
	_shown_stock = {}
	for colour in game.colour_order:
		_shown_stock[colour] = [game.rings_left(colour, 0), game.rings_left(colour, 1), game.rings_left(colour, 2)]
	_shown_scores = game.scores.duplicate()
	_shown_colour = game.current_colour()
	_shown_round = game.round_number
	board_view.show_board(_shown_cells)
	board_view.mark_last(game.last_move)
	for seat in roster.seats.size():
		roster.seats[seat].set_score(_shown_scores[seat])
	_refresh_header()
	_refresh_hands()
	_refresh_controls()


func _refresh_header() -> void:
	refresh_round_tracker()
	if game.plays_to_points():
		round_label.text = "Round %d" % maxi(_shown_round, 1)
		goal_label.text = "First to %d points" % game.target_score()
	else:
		round_label.text = ""   # the round visual shows it
		goal_label.text = "Round %d of %d\nMost points wins" % [maxi(_shown_round, 1), game.total_rounds()]


func _refresh_hands() -> void:
	for seat in hands.size():
		for colour in hands[seat]:
			(hands[seat][colour] as OtrioSupplyView).show_stock(colour, _shown_stock.get(colour, [0, 0, 0]))


## Whose turn it is (strip, turn column), the picker, the board's targets and the status lines.
func _refresh_controls() -> void:
	var colour := _shown_colour
	var seat := game.owner_of(colour) if colour >= 0 else -1
	roster.set_active_seat(seat)
	_show_turn(seat, colour)
	var placing := _can_place() and colour == game.current_colour()
	var sizes: Array[int] = game.playable_sizes(colour) if placing else ([] as Array[int])
	if placing and not sizes.has(selected_size):
		selected_size = sizes[sizes.size() - 1] if not sizes.is_empty() else -1   # the largest that still fits
	if not placing:
		selected_size = -1
	picker.set_choosable(sizes)
	picker.set_selected(selected_size)
	if placing and selected_size >= 0:
		var cells: Array = []
		for cell in OtrioBoard.CELLS:
			if game.board.is_free(cell, selected_size):
				cells.append(cell)
		board_view.set_targets(selected_size, cells, colour)
	else:
		board_view.clear_targets()
	if placing:
		pick_hint.text = "Pick a size (keys 1, 2, 3), then a space for your %s ring." % OtrioStyle.size_name(selected_size) \
			if selected_size >= 0 else ""
	elif seat >= 0:
		pick_hint.text = ""
	else:
		pick_hint.text = ""
	_refresh_status()


## The turn column: whoever is up, their name and colour, and their rings in the picker. Nobody between boards.
func _show_turn(seat: int, colour: int) -> void:
	turn_panel.visible = seat >= 0
	picker.visible = seat >= 0
	if seat < 0:
		return
	turn_panel.show_player(seat, _player_name(seat), controller.look.icon(seat))
	turn_panel.set_score(int(_shown_scores[seat]) if seat < _shown_scores.size() else game.scores[seat])
	turn_panel.set_rank_badge(roster.seats[seat].rank_badge(), false)
	turn_panel.set_line(0, "%s rings" % OtrioStyle.ring_name(colour), OtrioStyle.ring_color(colour).darkened(0.25))
	picker.show_stock(colour, _shown_stock.get(colour, [0, 0, 0]))


func _refresh_status() -> void:
	var lines: Array[String] = []
	if _note != "":
		lines.append(_note)
	var colour := _shown_colour
	if colour >= 0:
		var seat := game.owner_of(colour)
		var ring := OtrioStyle.ring_name(colour)
		if controller.is_bot(seat) or not _may_act(seat):
			lines.append("%s (%s) is thinking..." % [_player_name(seat), ring])
		elif local_player_id == -1:
			lines.append("%s's turn (%s)." % [PlayerInfo.display_name(seat), ring])
		else:
			lines.append("Your turn (%s)." % ring)
	elif game.phase == OtrioGame.Phase.MATCH_OVER:
		lines.append(_results_title())
	status_label.text = "\n".join(lines)


## "Player 2's blue" (two players) or "Player 3" (one colour each).
func _colour_owner_text(colour: int) -> String:
	var seat := game.owner_of(colour)
	if game.player_count == 2:
		return "%s's %s" % [PlayerInfo.display_name(seat), OtrioStyle.ring_name(colour).to_lower()]
	return "%s (%s)" % [PlayerInfo.display_name(seat), OtrioStyle.ring_name(colour)]
