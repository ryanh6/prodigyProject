class_name CardChessScreen
extends GameScreenBase
## Shows a Card Chess match and turns clicks into commands.
##
## The loop:   click -> controller.submit(command)
##             controller -> events_received(events)
##             events are queued and played one by one (animations).
## While the queue plays the screen is "busy" and ignores input. When it
## drains, everything is re-synced from the model, so a missed or skipped
## animation can never leave the screen showing the wrong state.

const NO_CELL := CardChessGame.NO_CELL
## Pause between the last move and the "who won" overlay, so the final move is seen.
const RESULT_DELAY: float = 0.7
## Seconds between the last move and the round summary sliding in (the finished board stays visible).
const SUMMARY_DELAY: float = 1.0

## Everything is laid out inside the gold frame of the background (see FrameLayout).
const FRAME_PADDING: float = 28.0
## Height of the score + status text above the board.
const INFO_HEIGHT: float = 60.0
const SECTION_GAP: float = 6.0
const PANEL_HEIGHT_PORTRAIT: float = 340.0 + LiftButton.LIFT + LiftButton.POP_SCALE * CardChessPlayerPanel.CARD_COMPACT
const WAITING_CARD_SIZE := Vector2(111, 158)   # PlayingCard.size_for(158)
const WAITING_CARD_SIZE_PORTRAIT := Vector2(100, 142)

## Icon per player id (index 0 = Player 1, index 1 = Player 2).

var controller: GameController
var game: CardChessGame
## Which player this device plays. -1 = both (hot-seat).
var local_player_id: int = -1
var selected_cell: Vector2i = NO_CELL
var selected_card: int = -1

var _left_id: int = 0
var _right_id: int = 1
var _flipped: bool = false
var _player := EventPlayer.new(_play)
## True while an event is being shown (input is locked). The EventPlayer owns this.
var _busy: bool:
	get:
		return _player.is_busy()
var _portrait: bool = false
var _layout_known: bool = false
var _summary_up: bool = false   # the round summary is showing (or sliding in)
var _summary_timer: Timer

@onready var background: TextureRect = %Background
@onready var margin: MarginContainer = %Margin
@onready var layout: BoxContainer = %Layout
@onready var left_panel: CardChessPlayerPanel = %LeftPanel
@onready var right_panel: CardChessPlayerPanel = %RightPanel
@onready var center: VBoxContainer = %Center
@onready var header: Control = %Header
@onready var board_view: BoardView = %BoardView
@onready var bottom_bar: HBoxContainer = %BottomBar
@onready var bottom_row: HBoxContainer = %BottomRow
@onready var waiting_card_view: CardView = %WaitingCard
@onready var score_label: Label = %ScoreLabel
@onready var status_label: Label = %StatusLabel
@onready var pause_button: Button = %PauseButton
@onready var draft_screen: DraftScreen = %DraftScreen
@onready var round_overlay: RoundOverlay = %RoundOverlay
@onready var effects_layer: Control = %EffectsLayer


## The turn timer (option): the shared clock, the line along the bottom and the "Time's up" notice.
var turn_clock: TurnClock
## The coin toss that decides round 1's order (when that option is on), over everything else.
var coin_toss: CoinTossOverlay


func _ready() -> void:
	board_view.cell_pressed.connect(_on_cell_pressed)
	for panel in [left_panel, right_panel]:
		panel.hand.card_chosen.connect(_on_hand_card_chosen.bind(panel))
	draft_screen.draft_completed.connect(_on_draft_completed)
	round_overlay.continue_requested.connect(_on_result_continue)
	_summary_timer = Timer.new()
	_summary_timer.one_shot = true
	_summary_timer.timeout.connect(_show_summary)
	add_child(_summary_timer)
	pause_button.pressed.connect(request_pause.emit)
	resized.connect(_apply_layout)
	round_tracker_changed.connect(_apply_layout, CONNECT_DEFERRED)   # it takes room at the top
	waiting_card_view.disabled = true
	_apply_layout()
	turn_clock = TurnClock.attach(self, func() -> bool: return not _busy)
	coin_toss = CoinTossOverlay.attach(self)   # last, so it covers the draft too


# --- Hooking up to a match ----------------------------------------------------

func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as CardChessGame
	turn_clock.bind(controller)
	local_player_id = controller.local_player_id
	background.texture = controller.look.background()

	controller.events_received.connect(_on_events)
	_player.idle.connect(func() -> void: _sync_all())   # the table is redrawn from the model when the last animation ends
	controller.state_replaced.connect(_on_state_replaced)

	_assign_sides()
	_layout_known = false   # the board size is known now, so size things again
	_apply_layout()
	_sync_all(true)


## The left panel is always "me" (Player 1 when playing hot-seat), and the board
## is flipped when I'm Player 2 so my pieces are on my side of the screen.
func _assign_sides() -> void:
	_left_id = local_player_id if local_player_id >= 0 else 0
	_right_id = 1 - _left_id
	_flipped = _left_id == 1

	left_panel.set_player(_left_id, _player_name(_left_id), _icon_for(_left_id))
	right_panel.set_player(_right_id, _player_name(_right_id), _icon_for(_right_id))


func _icon_for(player_id: int) -> Texture2D:
	return controller.look.icon(player_id)


func _player_name(player_id: int) -> String:
	if local_player_id == -1:
		return PlayerInfo.display_name(player_id)
	return "You" if player_id == local_player_id else PlayerInfo.display_name(player_id)


# --- Events -------------------------------------------------------------------

func _on_events(events: Array) -> void:
	_player.enqueue(events)


func _play(event: Dictionary) -> void:
	match event["type"]:
		CardChessGame.EV_ROUND_STARTED:
			round_overlay.dismiss()
			selected_cell = NO_CELL
			selected_card = -1
			board_view.configure(game.board.size, _flipped, game.board.throne_cells(), _portrait)
			board_view.sync_pieces(game.board)
			_apply_layout()
			if StringName(event.get("reason", &"")) == &"coin_toss":
				await _toss_coin(int(event["second_player_id"]))
			_begin_draft()
		CardChessGame.EV_DRAFT_COMPLETED:
			draft_screen.close()
		CardChessGame.EV_PIECE_MOVED:
			selected_cell = NO_CELL
			selected_card = -1
			await board_view.animate_move(event["piece_id"], event["to"])
		CardChessGame.EV_PIECE_CAPTURED:
			await board_view.animate_capture(event["piece_id"])
		CardChessGame.EV_CARDS_SWAPPED:
			await _animate_card_swap(event)
		CardChessGame.EV_TURN_CHANGED:
			selected_cell = NO_CELL
			selected_card = -1
		CardChessGame.EV_ROUND_ENDED:
			# When this round also ends the match, the match result is shown instead.
			if game.phase == CardChessGame.Phase.ROUND_OVER:
				_summary_timer.start(SUMMARY_DELAY)   # let the finished board be seen, then the summary
		CardChessGame.EV_MATCH_ENDED:
			await Motion.pause(self, RESULT_DELAY)
			_show_result()


## Called when the whole state was replaced (a resync after a mismatch).
func _on_state_replaced() -> void:
	turn_clock.reset()   # a fresh state: whoever is up gets a fresh clock
	_player.clear()
	_summary_timer.stop()
	selected_cell = NO_CELL
	selected_card = -1
	_assign_sides()
	board_view.configure(game.board.size, _flipped, game.board.throne_cells(), _portrait)
	if game.phase == CardChessGame.Phase.DRAFT:
		round_overlay.dismiss()
		_begin_draft()
	else:
		draft_screen.close(false)   # a resync is not a transition: no animation
		if game.phase == CardChessGame.Phase.MATCH_OVER:
			_show_result()
		else:
			round_overlay.dismiss()
			if game.phase == CardChessGame.Phase.ROUND_OVER:
				_show_summary()
	_sync_all(true)


# --- Drawing the current state --------------------------------------------------

## Re-draws everything from the model. Never animates.
func _sync_all(instant: bool = false) -> void:
	if game == null:
		return

	board_view.configure(game.board.size, _flipped, game.board.throne_cells(), _portrait)
	board_view.sync_pieces(game.board)
	_sync_selection_visuals()

	var playing := game.phase == CardChessGame.Phase.PLAYING
	for panel: CardChessPlayerPanel in [left_panel, right_panel]:
		# Outside of play (draft, round over) nobody is dimmed.
		if playing:
			panel.set_active(panel.player_id == game.current_player_id, not instant)
		else:
			panel.set_idle(not instant)

	var rounds := game.tracker.rounds_won
	score_label.text = "Score %d - %d" % [rounds[_left_id], rounds[_right_id]]
	status_label.text = _status_text()
	refresh_round_tracker()

	# Always in the layout: with no waiting card yet (the draft) it shows an
	# empty slot, like the hands, so nothing shifts when the cards arrive.
	waiting_card_view.modulate.a = 1.0
	waiting_card_view.set_card(game.waiting_card)
	waiting_card_view.set_selected(false)


## Highlights and hand selection: the part that changes while the player is choosing.
func _sync_selection_visuals() -> void:
	var legal: Array[Vector2i] = []
	if selected_cell != NO_CELL and selected_card >= 0:
		legal = game.get_legal_moves(game.current_player_id, selected_cell, selected_card)
	board_view.set_highlights(selected_cell, legal)

	for panel in [left_panel, right_panel]:
		var picked := selected_card if panel.player_id == game.current_player_id else -1
		panel.hand.show_cards(game.players[panel.player_id].hand, _can_act_as(panel.player_id), picked)


func _status_text() -> String:
	var hot_seat := local_player_id == -1
	match game.phase:
		CardChessGame.Phase.DRAFT:
			if hot_seat:
				return "%s is choosing cards" % _player_name(game.second_player_id)
			if local_player_id == game.second_player_id:
				return "Choose the cards"
			return "Opponent is choosing cards"
		CardChessGame.Phase.PLAYING:
			if hot_seat:
				return "%s's turn" % _player_name(game.current_player_id)
			return "Your turn" if game.current_player_id == local_player_id else "Opponent's turn"
		CardChessGame.Phase.ROUND_OVER:
			return _win_text("round")
		CardChessGame.Phase.MATCH_OVER:
			return _win_text("match")
	return ""


func _win_text(what: String) -> String:
	var winner := _player_name(game.last_winner_id)
	if winner == "You":
		return "You win the %s!" % what
	return "%s wins the %s!" % [winner, what]


# --- Round summary / match result ---------------------------------------------------

## The round is over: ask Main to slide the round summary in. Only the match result still uses
## the overlay.
func _show_summary() -> void:
	if game == null or game.phase != CardChessGame.Phase.ROUND_OVER or _summary_up:
		return
	_summary_up = true
	request_round_summary.emit(_summary_entries(), game.tracker.round_number)


## The two players in the order they stand on this screen (left, right), with their round
## scores and the scores from before the round that just finished. The summary never re-orders
## a 1v1 game, so the icons stay where they are in the game.
func _summary_entries() -> Array:
	var entries: Array = []
	for player_id in [_left_id, _right_id]:
		var score: int = game.tracker.rounds_won[player_id]
		var won_now := 1 if game.last_winner_id == player_id else 0
		entries.append({"icon": _icon_for(player_id), "score": score, "previous_score": score - won_now})
	return entries


## The round visual: a best-of-N match lasts at most N rounds (every round has a winner).
func round_track() -> Vector2i:
	if game == null:
		return Vector2i.ZERO
	return Vector2i(game.tracker.round_number, game.settings.get_int(&"best_of"))


## The player clicked through the summary: start the next round (only the host does this online).
func round_summary_closed() -> void:
	_summary_up = false
	# Online, only the host (Player 1) starts the next round; the others just follow it.
	if game.phase == CardChessGame.Phase.ROUND_OVER and controller.may_continue_summary():
		controller.submit({"type": "next_round"})


func _show_result() -> void:
	var rounds := game.tracker.rounds_won
	round_overlay.show_message(
		_win_text("match"),
		"Score %d - %d" % [rounds[_left_id], rounds[_right_id]],
		"Click to return to the title screen")


func _on_result_continue() -> void:
	round_overlay.dismiss()
	if game.phase == CardChessGame.Phase.MATCH_OVER:
		request_leave.emit()


# --- Input ----------------------------------------------------------------------

func _can_act_as(player_id: int) -> bool:
	return not _busy \
		and not draft_screen.is_open() \
		and game.phase == CardChessGame.Phase.PLAYING \
		and player_id == game.current_player_id \
		and (local_player_id == -1 or local_player_id == player_id)


func _on_cell_pressed(cell: Vector2i) -> void:
	var player_id := game.current_player_id
	if not _can_act_as(player_id):
		return

	var is_legal_target := selected_cell != NO_CELL and selected_card >= 0 \
		and game.get_legal_moves(player_id, selected_cell, selected_card).has(cell)

	if is_legal_target:
		var command := {"type": "move", "from": selected_cell, "to": cell, "card_index": selected_card}
		selected_cell = NO_CELL
		selected_card = -1
		_sync_selection_visuals()
		controller.submit(command)
		return

	var piece := game.board.piece_at(cell)
	if piece != null and piece.owner_id == player_id:
		selected_cell = cell
		_sync_selection_visuals()


func _on_hand_card_chosen(index: int, panel: CardChessPlayerPanel) -> void:
	if not _can_act_as(panel.player_id):
		return
	selected_card = index
	_sync_selection_visuals()


# --- Draft ------------------------------------------------------------------------

func _begin_draft() -> void:
	var chooser := game.second_player_id
	var count := CardChessGame.HAND_SIZE
	var prompts: Array[String] = []
	var waiting_text: String

	if local_player_id == -1:
		prompts.append("%s: Choose %d Cards for Yourself" % [PlayerInfo.display_name(chooser), count])
		prompts.append("%s: Choose %d Cards for %s" % [PlayerInfo.display_name(chooser), count, PlayerInfo.display_name(1 - chooser)])
		waiting_text = ""
	else:
		prompts.append("Choose %d Cards for Yourself" % count)
		prompts.append("Choose %d Cards for Your Opponent" % count)
		waiting_text = "Waiting for your opponent to pick the cards..."

	var interactive := local_player_id == -1 or local_player_id == chooser
	draft_screen.begin(prompts, interactive, waiting_text, _turn_order_text())


## The coin toss for round 1: the coin's faces are the two players' animals and it lands on whoever moves first.
func _toss_coin(second: int) -> void:
	var first := 1 - second
	var who := _player_name(first)
	var result := "You go first!" if who == "You" else "%s goes first!" % who
	await coin_toss.toss([_icon_for(0), _icon_for(1)], first, result)


## "Coin toss! Player 2 goes second and picks the cards."
func _turn_order_text() -> String:
	var who := _player_name(game.second_player_id)
	var is_you := who == "You"
	var lead := ""
	match game.turn_order_reason:
		&"coin_toss":
			lead = "Coin toss! "
		&"round_loser":
			lead = "%s lost the last round. " % who
	return "%s%s %s second and %s the cards." \
		% [lead, who, "go" if is_you else "goes", "pick" if is_you else "picks"]


func _on_draft_completed(own_cards: Array, opponent_cards: Array) -> void:
	controller.submit({
		"type": "draft",
		"own_cards": _as_strings(own_cards),
		"opponent_cards": _as_strings(opponent_cards),
	})


## Commands travel over the network, so keep them to plain types.
func _as_strings(card_ids: Array) -> Array:
	var result: Array = []
	for card_id in card_ids:
		result.append(String(card_id))
	return result


# --- Card swap animation -------------------------------------------------------------

## The played card flies to the waiting spot while the waiting card flies into
## the hand. Flying copies ("ghosts") are used because the real cards sit
## inside containers that control their positions.
func _animate_card_swap(event: Dictionary) -> void:
	var panel := left_panel if left_panel.player_id == event["player_id"] else right_panel
	var slot := panel.hand.card_view(event["hand_index"])
	if slot == null or not slot.is_visible_in_tree() or not waiting_card_view.is_visible_in_tree() \
			or waiting_card_view.modulate.a < 0.5:
		return

	var used: StringName = event["used_card"]
	var incoming: StringName = event["incoming_card"]
	var ghost_out := slot.make_ghost(effects_layer)
	ghost_out.show_face(_card_art(used))
	var ghost_in := waiting_card_view.make_ghost(effects_layer)
	ghost_in.show_face(_card_art(incoming))
	slot.modulate.a = 0.0
	waiting_card_view.modulate.a = 0.0
	await PlayingCard.fly_ghosts(self, [
		[ghost_out, waiting_card_view.card_global_rect()],
		[ghost_in, slot.card_global_rect()],
	])

	slot.set_card(incoming)
	waiting_card_view.set_card(used)
	slot.modulate.a = 1.0
	waiting_card_view.modulate.a = 1.0


func _card_art(card_id: StringName) -> Texture2D:
	var card := CardLibrary.get_card(card_id)
	return card.icon if card != null else null


# --- Responsive layout ------------------------------------------------------------------
#
# Landscape:  [me] [ score / board / waiting card ] [opponent], grouped in the middle.
# Portrait:   score / board on top, then [me] [waiting card] [opponent] along the bottom.
# Both use the same nodes; only their parents, order and sizes change. Everything is
# kept inside the gold frame of the background artwork.

func _apply_layout() -> void:
	if size.x < 1.0 or background == null:
		return

	var portrait := size.y > size.x * 1.15
	var inner := _inner_rect()
	# The round visual (placed by GameScreenBase) stands across the top centre, where the score and status
	# would be: the rest of the page starts under it.
	var content := inner
	var below_tracker := round_tracker_bottom()
	if below_tracker > inner.position.y:
		content = Rect2(inner.position.x, below_tracker, inner.size.x, inner.end.y - below_tracker)

	margin.add_theme_constant_override("margin_left", roundi(content.position.x))
	margin.add_theme_constant_override("margin_top", roundi(content.position.y))
	margin.add_theme_constant_override("margin_right", roundi(size.x - content.end.x))
	margin.add_theme_constant_override("margin_bottom", roundi(size.y - content.end.y))

	var mode_changed := not _layout_known or portrait != _portrait
	_layout_known = true
	_portrait = portrait
	if mode_changed:
		_arrange(portrait)

	_apply_sizes(content)
	pause_button.position = Vector2(inner.end.x - pause_button.size.x, inner.position.y)

	if mode_changed and game != null and not _busy:
		_sync_all(true)


func _inner_rect() -> Rect2:
	return FrameLayout.inner_rect(size, FRAME_PADDING)


func _arrange(portrait: bool) -> void:
	layout.vertical = portrait
	bottom_row.visible = portrait
	left_panel.set_compact(portrait)
	right_panel.set_compact(portrait)

	if portrait:
		_move_to(left_panel, bottom_row)
		_move_to(waiting_card_view, bottom_row)
		_move_to(right_panel, bottom_row)
		bottom_row.move_child(left_panel, 0)
		bottom_row.move_child(waiting_card_view, 1)
		bottom_row.move_child(right_panel, 2)
		layout.move_child(center, 0)
		layout.move_child(bottom_row, 1)
	else:
		_move_to(left_panel, layout)
		_move_to(right_panel, layout)
		_move_to(waiting_card_view, bottom_bar)
		layout.move_child(left_panel, 0)
		layout.move_child(center, 1)
		layout.move_child(right_panel, 2)
		layout.move_child(bottom_row, 3)


func _move_to(node: Control, new_parent: Node) -> void:
	if node.get_parent() != new_parent:
		node.reparent(new_parent, false)


## Picks the board's size so that everything fits inside the frame, including the
## head-room the tall pieces need above the top row. In landscape the score text
## shares that head-room (the heads rise at the board's left/right edges, and the
## text sits between them); in portrait the top row spans the width, so the text
## gets its own band above.
func _apply_sizes(inner: Rect2) -> void:
	var cells: int = game.board.size if game != null else Board.VALID_SIZES[0]
	var overhang_ratio := board_view.piece_overhang(1.0, cells)   # head-room per pixel of board
	var card_size := WAITING_CARD_SIZE_PORTRAIT if _portrait else WAITING_CARD_SIZE
	var gaps := SECTION_GAP * 2.0

	var side: float
	var header_height: float
	if _portrait:
		side = (inner.size.y - INFO_HEIGHT - PANEL_HEIGHT_PORTRAIT - gaps) / (1.0 + overhang_ratio)
		side = minf(side, inner.size.x)
		header_height = INFO_HEIGHT + side * overhang_ratio
	else:
		var available := inner.size.y - card_size.y - gaps
		side = available / (1.0 + overhang_ratio)
		if side * overhang_ratio < INFO_HEIGHT:
			side = available - INFO_HEIGHT
		side = minf(side, inner.size.x * 0.42)
		header_height = maxf(side * overhang_ratio, INFO_HEIGHT)
	side = maxf(side, 200.0)

	board_view.custom_minimum_size = Vector2(side, side)
	header.custom_minimum_size.y = header_height
	waiting_card_view.set_card_height(card_size.y)
