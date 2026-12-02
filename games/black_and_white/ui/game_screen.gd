class_name BlackWhiteScreen
extends GameScreenBase
## Shows a Black and White match and turns clicks into commands. It works the
## same way as the Card Chess screen:
##
##   click -> controller.submit(command)
##   controller -> events_received(events) -> queued and played one by one
##
## WHO IS WATCHING. Tile numbers are secret, so the screen always knows whose
## eyes it is showing ("the viewer"):
##   * Online, that is simply the local player.
##   * A live spectator or a replay (controller.local_player_id == GameController.SPECTATOR_ID) sees
##     EVERYTHING: both hands, the number on each placed tile and both players' numbers in the
##     history. Its copy of the game is a full one (BlackWhiteGame.sees_everything), so there is
##     nothing to hide. Players are called "Player 1" and "Player 2", as in hot-seat.
##   * On one shared device (hot-seat) it is whoever is about to move; there is no
##     "pass the device" screen, the hand shown simply changes with the turn. Between
##     rounds (while the result is up) the viewer is SPECTATOR and nobody's numbers
##     are shown. (That is hot-seat's "nobody"; a real spectator is _watching().)
## Apart from a spectator, the screen only ever reads the viewer's private numbers (hands, history tiles).
##
## THREE PLAYERS. The rules work by SIDE of the table (0 and 1); `game.table` says which seat sits at each. So does
## this screen: local_player_id, _left_id, _view_id are sides, and names and animals are looked up through the table
## (_player_name, _icon_for). A seat that is waiting its turn (BENCHED) watches with only what is public. Between
## matches the overlay says who won and who plays next; the host's click starts the next match.
##
## SHUFFLE TILES. With the option, this screen decides where each of its own numbers lies among the layout's
## colours (`_arrangements`, by side, never sent anywhere), and a placement says which spot it came from.

const NO_TILE: int = BlackWhiteGame.NO_TILE
## Nobody's numbers are shown (hot-seat, between turns).
const SPECTATOR: int = -2
## local_player_id while this device's seat waits for the next match (three players).
const BENCHED: int = -3
const RESULT_DELAY: float = 0.8
## Seconds between the round being decided and the round summary sliding in.
const SUMMARY_DELAY: float = 1.0

## Everything is laid out inside the gold frame of the background (see FrameLayout).
const FRAME_PADDING: float = 28.0
const NAME_HEIGHT: float = 32.0
## Character sizes: the same as Card Chess in landscape.
const ICON_LANDSCAPE: float = 220.0
const ICON_PORTRAIT: float = 170.0
const ICON_MIN: float = 140.0
## The tiles of a hand sit almost touching, so they read as one bold row.
const TILE_GAP: float = 2.0
const TILE_GAP_SMALL: float = 2.0
## Every tile of a hand is on one line: 4 white, then 5 black.
const TILES_IN_ROW: float = 9.0
const PANEL_SPACING: float = 8.0
## The middle column (score, status, history, the two slots) in landscape: at least this wide, wider only when the
## slots need it. Kept narrow, with small side gaps, so the hands get as much width (bigger tiles) as possible.
const CENTER_WIDTH: float = 290.0
const SIDE_GAP: float = 18.0
## Space between the two slots (board_view.tscn).
const SLOT_SEPARATION: float = 20.0
const PORTRAIT_PANEL_GAP: float = 16.0

## What the big overlay is currently saying.
enum Cover { NONE, INTRO, MATCH, DUEL }

## Icon per player id (index 0 = Player 1, index 1 = Player 2).

var controller: GameController
var game: BlackWhiteGame
## Which SIDE of the table this device plays (-1 = both, hot-seat; SPECTATOR_ID; BENCHED while its seat waits).
var local_player_id: int = -1
## This device's seat (controller.local_player_id): what local_player_id is worked out from.
var _seat_id: int = -1
var selected_tile: int = NO_TILE
## Shuffle option: side -> the number at each position of that side's layout (-1 where one was played). Only for
## sides this device may know, and only on this device.
var _arrangements: Dictionary = {}
## Three players: who waits, who is on a streak (built in code under the score).
var ladder_label: Label

var _view_id: int = SPECTATOR
var _left_id: int = 0
var _right_id: int = 1
var _player := EventPlayer.new(_play)
## True while an event is being shown (input is locked). The EventPlayer owns this.
var _busy: bool:
	get:
		return _player.is_busy()
var _cover: Cover = Cover.NONE
var _portrait: bool = false
var _layout_known: bool = false
var _summary_up: bool = false   # the round summary is showing (or sliding in)
var _summary_timer: Timer

@onready var background: TextureRect = %Background
@onready var margin: MarginContainer = %Margin
@onready var layout: BoxContainer = %Layout
@onready var left_panel: BlackWhitePlayerPanel = %LeftPanel
@onready var right_panel: BlackWhitePlayerPanel = %RightPanel
@onready var center: VBoxContainer = %Center
@onready var bottom_row: HBoxContainer = %BottomRow
@onready var score_label: Label = %ScoreLabel
@onready var status_label: Label = %StatusLabel
@onready var history: RoundHistory = %History
@onready var left_hand: TileHandView = left_panel.hand
@onready var right_hand: TileHandView = right_panel.hand
@onready var slots_box: BlackWhiteBoardView = %SlotsBox
@onready var my_slot: SlotView = slots_box.my_slot
@onready var opponent_slot: SlotView = slots_box.opponent_slot
@onready var left_badge: PlayerBadge = left_panel.badge
@onready var right_badge: PlayerBadge = right_panel.badge
@onready var round_overlay: RoundOverlay = %RoundOverlay
@onready var effects_layer: Control = %EffectsLayer
@onready var pause_button: Button = %PauseButton


## The turn timer (option): the shared clock, the line along the bottom and the "Time's up" notice.
var turn_clock: TurnClock
## The coin toss that decides round 1's order (when that option is on), over everything else.
var coin_toss: CoinTossOverlay


func _ready() -> void:
	left_hand.tile_chosen.connect(_on_my_tile_chosen)
	slots_box.placement_requested.connect(_on_my_slot_pressed)
	round_overlay.continue_requested.connect(_on_cover_continue)
	_summary_timer = Timer.new()
	_summary_timer.one_shot = true
	_summary_timer.timeout.connect(_show_summary)
	add_child(_summary_timer)
	pause_button.pressed.connect(request_pause.emit)
	resized.connect(_apply_layout)
	opponent_slot.disabled = true
	_apply_layout()
	ladder_label = Label.new()
	ladder_label.name = "LadderLabel"
	ladder_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ladder_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ladder_label.add_theme_font_size_override("font_size", 16)
	ladder_label.add_theme_color_override("font_color", Color(0.17, 0.1, 0.05))
	ladder_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.85))
	ladder_label.add_theme_constant_override("outline_size", 4)
	ladder_label.visible = false
	score_label.get_parent().add_child(ladder_label)
	score_label.get_parent().move_child(ladder_label, score_label.get_index() + 1)
	turn_clock = TurnClock.attach(self, func() -> bool: return not _busy)
	coin_toss = CoinTossOverlay.attach(self)   # last, so it covers the round intro too


# --- Hooking up to a match ----------------------------------------------------

func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as BlackWhiteGame
	turn_clock.bind(controller)
	_seat_id = controller.local_player_id
	background.texture = controller.look.background()
	_find_my_side()

	controller.events_received.connect(_on_events)
	_player.idle.connect(func() -> void: _sync_all())   # the table is redrawn from the model when the last animation ends
	controller.state_replaced.connect(_on_state_replaced)

	_assign_sides()
	_layout_known = false
	_apply_layout()
	_sync_all(true)


## Which side this device plays in the match being played (three players: maybe none, while its seat waits).
func _find_my_side() -> void:
	if _seat_id < 0:
		local_player_id = _seat_id   # -1 hot-seat, or a spectator
	else:
		var side := game.side_of(_seat_id)
		local_player_id = side if side >= 0 else BENCHED
	_view_id = local_player_id if local_player_id >= 0 else SPECTATOR


## The left side is always the viewer (Player 1 when nobody is the viewer).
func _assign_sides() -> void:
	_left_id = _view_id if _view_id >= 0 else 0
	_right_id = 1 - _left_id
	left_panel.show_player(_left_id, _player_name(_left_id), _icon_for(_left_id))
	right_panel.show_player(_right_id, _player_name(_right_id), _icon_for(_right_id))


## A side's animal (its seat's).
func _icon_for(player_id: int) -> Texture2D:
	return controller.look.icon(game.table[player_id])


## A side's name: "You" for this device's side, otherwise its seat's name.
func _player_name(player_id: int) -> String:
	if _names_players():
		return PlayerInfo.display_name(game.table[player_id])
	return "You" if player_id == local_player_id else PlayerInfo.display_name(game.table[player_id])


## A seat's name ("You" for this device's seat when it is one player's device).
func _seat_name(seat: int) -> String:
	if seat == _seat_id and not _hot_seat() and not _watching():
		return "You"
	return PlayerInfo.display_name(seat)


func _hot_seat() -> bool:
	return local_player_id == -1


## A live spectator or a replay: sees every number, takes no turns.
func _watching() -> bool:
	return local_player_id == GameController.SPECTATOR_ID


## Players have no "You" or "Opponent" when the viewer is nobody in particular (or this device's seat is waiting).
func _names_players() -> bool:
	return _hot_seat() or _watching() or local_player_id == BENCHED


# --- Events -------------------------------------------------------------------

func _on_events(events: Array) -> void:
	_player.enqueue(events)


func _play(event: Dictionary) -> void:
	match StringName(event["type"]):
		BlackWhiteGame.EV_ROUND_STARTED:
			round_overlay.dismiss()
			_set_cover(Cover.NONE)
			selected_tile = NO_TILE
			if _hot_seat():
				_set_viewer(int(event["first_player_id"]))
			if int(event["round_number"]) == 1:
				if StringName(event.get("reason", &"")) == &"coin_toss":
					await _toss_coin(int(event["first_player_id"]))
				_show_intro()
		BlackWhiteGame.EV_TILE_PLACED:
			selected_tile = NO_TILE
			_note_placement(event)
			await _animate_placement(event)
		BlackWhiteGame.EV_TURN_CHANGED:
			if _hot_seat():
				_set_viewer(int(event["player_id"]))
		BlackWhiteGame.EV_ROUND_RESOLVED:
			if _hot_seat():
				_set_viewer(SPECTATOR)
			# When this round also ends the match, the match result is shown instead.
			if game.phase == BlackWhiteGame.Phase.ROUND_OVER:
				_summary_timer.start(SUMMARY_DELAY)   # let the finished table be seen, then the summary
		BlackWhiteGame.EV_DUEL_ENDED:
			if _hot_seat():
				_set_viewer(SPECTATOR)
			if game.phase == BlackWhiteGame.Phase.MATCH_DONE:   # not if that made a champion (the result follows)
				await Motion.pause(self, RESULT_DELAY)
				_show_duel_result()
		BlackWhiteGame.EV_DUEL_STARTED:
			_arrangements.clear()
			round_overlay.dismiss()
			_set_cover(Cover.NONE)
			_find_my_side()
			_assign_sides()
		BlackWhiteGame.EV_MATCH_ENDED:
			if _hot_seat():
				_set_viewer(SPECTATOR)
			await Motion.pause(self, RESULT_DELAY)
			_show_match_result()


## Called when the whole state was replaced (a resync after a mismatch).
func _on_state_replaced() -> void:
	turn_clock.reset()   # a fresh state: whoever is up gets a fresh clock
	_player.clear()
	_summary_timer.stop()
	selected_tile = NO_TILE
	_find_my_side()
	_assign_sides()
	match game.phase:
		BlackWhiteGame.Phase.ROUND_OVER:
			_show_summary()
		BlackWhiteGame.Phase.MATCH_OVER:
			_show_match_result()
		BlackWhiteGame.Phase.MATCH_DONE:
			_show_duel_result()
		_:
			if _cover == Cover.MATCH:
				round_overlay.dismiss()
				_set_cover(Cover.NONE)
	_sync_all(true)


## Whether a tile can be clicked depends on the overlay (nothing is clickable
## under one), so changing the overlay must refresh the tiles. Forgetting this
## once left every tile disabled after the round-1 intro in online games.
func _set_cover(value: Cover) -> void:
	_cover = value
	if game != null and is_node_ready():
		_sync_selection_visuals()


func _set_viewer(new_viewer: int) -> void:
	_view_id = new_viewer
	_assign_sides()


# --- Drawing the current state --------------------------------------------------

## Re-draws everything from the model. Never animates.
func _sync_all(instant: bool = false) -> void:
	if game == null:
		return

	_sync_selection_visuals()
	slots_box.show_placements(game, _left_id, _watching())

	var placing := game.phase == BlackWhiteGame.Phase.PLACING
	for panel: BlackWhitePlayerPanel in [left_panel, right_panel]:
		# Outside of a turn (result, match end) nobody is dimmed.
		if placing:
			panel.set_active(panel.seat == game.current_player_id, not instant)
		else:
			panel.set_idle(not instant)

	var parts := "Score %d - %d" % [game.players[_left_id].wins, game.players[_right_id].wins]
	if game.ties > 0:
		parts += "  (%d tie%s)" % [game.ties, "" if game.ties == 1 else "s"]
	score_label.text = parts
	ladder_label.visible = game.is_three_player()
	ladder_label.text = _ladder_text()
	status_label.text = _status_text()
	refresh_round_tracker()
	history.visible = game.settings.get_bool(&"show_round_history")
	history.show_history(game, _left_id, _view_id >= 0 or _watching(), _watching())


## The part that changes while a player is choosing: which tile is selected, and
## what each row shows.
func _sync_selection_visuals() -> void:
	if _watching():
		# Both hands face up, never clickable. The hand of whoever is to place is left bright.
		for entry in [[left_panel, _left_id], [right_panel, _right_id]]:
			var idle: bool = game.phase == BlackWhiteGame.Phase.PLACING and game.current_player_id != entry[1]
			entry[0].show_hand(game.players[entry[1]], true, false, NO_TILE, idle, _arrangement_for(entry[1]))
	else:
		var mine := _view_id >= 0
		left_panel.show_hand(game.players[_left_id], mine, _can_act(), selected_tile, true,
			_arrangement_for(_left_id) if mine else [])
		right_panel.show_hand(game.players[_right_id], false, false, NO_TILE)
	my_slot.set_pulsing(_can_act() and selected_tile != NO_TILE)


func _status_text() -> String:
	match game.phase:
		BlackWhiteGame.Phase.PLACING:
			return _turn_text()   # the round itself is on the round visual
		BlackWhiteGame.Phase.ROUND_OVER:
			return _round_result_text()
		BlackWhiteGame.Phase.MATCH_DONE:
			return _duel_title()
		BlackWhiteGame.Phase.MATCH_OVER:
			return _match_result_text()
	return ""


## Three players: "Waiting: Kit  ·  Sam has won 1 in a row".
func _ladder_text() -> String:
	if not game.is_three_player():
		return ""
	var parts: Array[String] = []
	if game.waiting_seat >= 0 and game.phase != BlackWhiteGame.Phase.MATCH_OVER:
		parts.append("Waiting: %s" % _seat_name(game.waiting_seat))
	if game.streak_seat >= 0 and game.streak > 0:
		var who := _seat_name(game.streak_seat)
		parts.append("%s %s won %d in a row" % [who, "have" if who == "You" else "has", game.streak])
	parts.append("Two wins in a row take the game")
	return "  ·  ".join(parts)


func _turn_text() -> String:
	var actor := game.current_player_id
	var first := 1 - game.second_player_id
	# The second player to place can see the colour of the first tile.
	var seen := ""
	if game.is_second_placer(actor) and game.players[first].placed_color != &"":
		seen = "%s placed a %s tile. " % [_player_name(first), String(game.players[first].placed_color)]

	if _names_players():
		return "%s%s's turn" % [seen, _player_name(actor)]
	if actor == local_player_id:
		return "%sYour turn: choose a tile" % seen
	return "Opponent is choosing a tile..."


func _round_result_text() -> String:
	if game.last_winner_id == -1:
		return "This round is a tie!"
	return _win_text("round")


func _match_result_text() -> String:
	if game.match_winner_id == -1:
		return "It's a draw!"
	var winner := _seat_name(game.match_winner_id)   # a seat (with two players, the same as the side)
	if game.is_three_player():
		return "You win the game!" if winner == "You" else "%s wins the game!" % winner
	return "You win the match!" if winner == "You" else "%s wins the match!" % winner


func _win_text(what: String) -> String:
	var winner := _player_name(game.last_winner_id)
	return "You win the %s!" % what if winner == "You" else "%s wins the %s!" % [winner, what]


# --- Overlays: intro, match result -----------------------------------------

## The coin toss for round 1: the coin's faces are the two players' animals and it lands on whoever places first.
func _toss_coin(first: int) -> void:
	var who := _player_name(first)
	var result := "You place first!" if who == "You" else "%s places first!" % who
	await coin_toss.toss([_icon_for(0), _icon_for(1)], first, result)


## "Coin toss! Player 2 places first."
func _turn_order_text() -> String:
	var first := 1 - game.second_player_id
	var who := _player_name(first)
	var is_you := who == "You"
	var verb := "place" if is_you else "places"
	match game.turn_order_reason:
		&"coin_toss":
			return "Coin toss! %s %s first." % [who, verb]
		&"round_loser":
			return "%s won the last round, so %s %s first." % [who, "you" if is_you else "they", verb]
	if game.last_winner_id == -1 and game.round_number > 1:
		return "The last round was a tie, so the order stays the same.\n%s %s first." % [who, verb]
	return "%s %s first." % [who, verb]


func _show_intro() -> void:
	_set_cover(Cover.INTRO)
	round_overlay.show_message("Round %d of %d" % [game.round_number, BlackWhiteGame.TILE_COUNT],
		_turn_order_text(), "Click to start")


## The round is decided: ask Main to slide the round summary in. Only the intro and the match
## result still use the overlay.
func _show_summary() -> void:
	if game == null or game.phase != BlackWhiteGame.Phase.ROUND_OVER or _summary_up:
		return
	_summary_up = true
	request_round_summary.emit(_summary_entries(), game.round_number)


## The two players in the order they stand on this screen (left, right), with their round wins
## and the wins from before the round that just finished. The summary never re-orders a 1v1
## game, so the icons stay where they are in the game.
func _summary_entries() -> Array:
	var entries: Array = []
	for player_id in [_left_id, _right_id]:
		var score: int = game.players[player_id].wins
		var won_now := 1 if game.last_winner_id == player_id else 0
		entries.append({"icon": _icon_for(player_id), "score": score, "previous_score": score - won_now})
	return entries


## The round visual: up to nine rounds, one per tile (a majority can end the match sooner).
func round_track() -> Vector2i:
	if game == null:
		return Vector2i.ZERO
	return Vector2i(game.round_number, BlackWhiteGame.TILE_COUNT)


## The player clicked through the summary: start the next round (only the host does this online).
func round_summary_closed() -> void:
	_summary_up = false
	# Online, only the host (Player 1) starts the next round; the others just follow it.
	if game.phase == BlackWhiteGame.Phase.ROUND_OVER and controller.may_continue_summary():
		controller.submit({"type": "next_round"})


## The match is over. With a winner: the final round summary, then (a click) the winner screen, the winner alone in the centre with the gold wreath (a
## click there leaves). A draw has no one to crown, so it keeps the overlay over the table.
func _show_match_result() -> void:
	if _cover == Cover.MATCH:
		return   # already shown (a resync after the end)
	_set_cover(Cover.MATCH)
	if game.match_winner_id != -1:
		var seat: int = game.match_winner_id   # a seat (with two players, the same as the side)
		var detail_line: String
		if game.is_three_player():
			detail_line = "1st  ·  %d wins in a row" % game.streak
		else:
			detail_line = "1st  ·  %d - %d" % [game.players[seat].wins, game.players[1 - seat].wins]
		# The final round's summary first (the score before it, then the final one), then the winner alone.
		request_winner.emit({"icon": controller.look.icon(seat), "detail": detail_line}, seat, _match_result_text(),
			_summary_entries())
		return
	var detail := "Final score %d - %d" % [game.players[_left_id].wins, game.players[_right_id].wins]
	if game.is_three_player():
		detail = "Two matches in a row (%d matches played)." % game.matches.size()
	round_overlay.show_message(_match_result_text(), detail, "Click to return to the title screen")


# --- Three players: between matches ------------------------------------------

## "Sam wins the match!" / "The match is a draw".
func _duel_title() -> String:
	if game.last_match_winner < 0:
		return "The match is a draw"
	var winner := _player_name(game.last_match_winner)
	return "You win the match!" if winner == "You" else "%s wins the match!" % winner


## Who won, the streak, and who plays next; the host's click starts it (everyone else waits for it).
func _show_duel_result() -> void:
	_set_cover(Cover.DUEL)
	var detail: String
	if game.last_match_winner < 0:
		detail = "%s and %s play again." % [_player_name(0), _player_name(1)]
	else:
		var winner_seat: int = game.table[game.last_match_winner]
		var who := _seat_name(winner_seat)
		detail = "%s %s won %d in a row. Next: %s against %s." % [who, "have" if who == "You" else "has", game.streak,
			_seat_name(winner_seat), _seat_name(game.waiting_seat)]
	var hint := "Click to start the next match" if controller.may_continue_summary() \
		else "Waiting for %s to continue..." % PlayerInfo.display_name(0)
	round_overlay.show_message(_duel_title(), detail, hint)


func _on_cover_continue() -> void:
	var finished := _cover
	if finished == Cover.DUEL:
		# Only the host starts the next match; the overlay goes when it begins (EV_DUEL_STARTED).
		if controller.may_continue_summary() and game.phase == BlackWhiteGame.Phase.MATCH_DONE:
			controller.submit({"type": "next_match"})
		return
	_set_cover(Cover.NONE)
	round_overlay.dismiss()
	match finished:
		Cover.MATCH:
			request_leave.emit()


# --- Input ----------------------------------------------------------------------

func _can_act() -> bool:
	return not _busy \
		and _cover == Cover.NONE \
		and game.phase == BlackWhiteGame.Phase.PLACING \
		and _view_id >= 0 \
		and game.current_player_id == _view_id


func _on_my_tile_chosen(number: int) -> void:
	if not _can_act():
		return
	selected_tile = NO_TILE if number == selected_tile else number
	_sync_selection_visuals()


## Placing is final, so it takes two steps: pick a tile, then click your slot.
func _on_my_slot_pressed() -> void:
	if not _can_act() or selected_tile == NO_TILE:
		return
	var command := {"type": "place", "tile": selected_tile}
	if game.shuffles():
		command["position"] = _arrangement_for(_view_id).find(selected_tile)
	selected_tile = NO_TILE
	_sync_selection_visuals()
	controller.submit(command)


# --- Placement animation ------------------------------------------------------------

## The tile flies from the hand to the slot, turning face down on the way if it
## was showing its number.
func _animate_placement(event: Dictionary) -> void:
	var player := int(event["player_id"])
	var color := StringName(event["color"])
	var tile := int(event.get("tile", NO_TILE))
	var hand := left_hand if player == _left_id else right_hand
	var slot := my_slot if player == _left_id else opponent_slot

	var source := hand.source_tile(tile, color, int(event.get("position", -1)))
	if source == null or not source.is_visible_in_tree() or not slot.is_visible_in_tree():
		slot.show_tile(color, tile if _watching() else NO_TILE)
		return

	if tile >= 0 and source.is_face_up() and source.number != tile:
		source.show_number(tile)   # the spot everyone saw it leave from now shows it (see _note_placement)
	var ghost := source.make_ghost(effects_layer) as TileView
	source.modulate.a = 0.0

	var target := slot.tile_global_rect()
	var tween := GameTile.fly_ghosts(effects_layer, [[ghost, target]])
	# A spectator's tile keeps its number; everyone else's turns face down on the way (the flip's edge is half way).
	var shown_number := tile if _watching() else NO_TILE
	if shown_number < 0 and ghost.is_face_up():
		var flip_at := maxf(0.0, (Motion.TILE_MOVE_TIME - Motion.TILE_FLIP_TIME) * 0.5)
		tween.tween_callback(func() -> void: ghost.flip(ghost.show_colour.bind(color))).set_delay(flip_at)
	await tween.finished

	slot.show_tile(color, shown_number)


# --- Shuffle option: where this screen's numbers lie --------------------------------------

## The number at each position of `side`'s layout (-1: played), or [] without the shuffle option or when this
## device may not know that side's numbers. Kept from one redraw to the next; made afresh (at random) when it no
## longer fits the hand (a new match, a resync).
func _arrangement_for(side: int) -> Array:
	if game == null or not game.shuffles() or side < 0 or side > 1 or not game.knows_side(side):
		return []
	var player := game.players[side]
	var current: Array = _arrangements.get(side, [])
	if current.size() == player.gone.size():
		for position in current.size():
			if player.gone[position]:
				current[position] = -1   # played
	if not _arrangement_fits(current, player):
		current = _new_arrangement(player)
		_arrangements[side] = current
	return current


func _arrangement_fits(arrangement: Array, player: BlackWhitePlayer) -> bool:
	if arrangement.size() != player.layout.size():
		return false
	var seen := {}
	for position in arrangement.size():
		var number := int(arrangement[position])
		if player.gone[position]:
			continue
		if number < 0 or not player.hand.has(number) or seen.has(number) \
				or BlackWhiteGame.color_of(number) != player.layout[position]:
			return false
		seen[number] = true
	return seen.size() == player.hand.size()


## The player's numbers spread at random over the free positions of their colour.
func _new_arrangement(player: BlackWhitePlayer) -> Array:
	var arrangement: Array = []
	arrangement.resize(player.layout.size())
	arrangement.fill(-1)
	for color in [BlackWhiteGame.WHITE, BlackWhiteGame.BLACK]:
		var numbers: Array = player.hand.filter(func(n: int) -> bool: return BlackWhiteGame.color_of(n) == color)
		numbers.shuffle()
		for position in player.free_positions(color):
			if numbers.is_empty():
				break
			arrangement[position] = numbers.pop_back()
	return arrangement


## A tile was played from `position`: if this screen knows the number and had it somewhere else (a bot's or the
## timer's pick, another device's choice), swap so the tile leaves from the spot everyone saw.
func _note_placement(event: Dictionary) -> void:
	var side := int(event["player_id"])
	var tile := int(event.get("tile", NO_TILE))
	var position := int(event.get("position", -1))
	if tile < 0 or position < 0 or not _arrangements.has(side):
		return
	var arrangement: Array = _arrangements[side]
	if position >= arrangement.size():
		return
	var at := arrangement.find(tile)
	if at >= 0 and at != position:
		arrangement[at] = arrangement[position]
		arrangement[position] = tile


# --- Responsive layout ------------------------------------------------------------------
#
# Landscape:  [me + my tiles]  [score, status, history, the two slots]  [opponent + their tiles]
# Portrait:   score, status, history, the two slots on top; [me + tiles] [opponent + tiles] below.
# Each side is an icon with its tiles right underneath, as in Card Chess. The same nodes are
# used either way; only the panels' parent and the sizes change. Everything stays inside the
# gold frame of the background.

func _apply_layout() -> void:
	if size.x < 1.0 or background == null:
		return

	var portrait := size.y > size.x * 1.15
	var inner := FrameLayout.inner_rect(size, FRAME_PADDING)

	margin.add_theme_constant_override("margin_left", roundi(inner.position.x))
	margin.add_theme_constant_override("margin_top", roundi(inner.position.y))
	margin.add_theme_constant_override("margin_right", roundi(size.x - inner.end.x))
	margin.add_theme_constant_override("margin_bottom", roundi(size.y - inner.end.y))

	var mode_changed := not _layout_known or portrait != _portrait
	_layout_known = true
	_portrait = portrait
	if mode_changed:
		_arrange(portrait)

	_apply_sizes(inner)
	pause_button.position = Vector2(inner.end.x - pause_button.size.x, inner.position.y)

	if mode_changed and game != null and not _busy:
		_sync_all(true)


func _arrange(portrait: bool) -> void:
	layout.vertical = portrait
	bottom_row.visible = portrait

	if portrait:
		_move_to(left_panel, bottom_row)
		_move_to(right_panel, bottom_row)
		bottom_row.move_child(left_panel, 0)
		bottom_row.move_child(right_panel, 1)
		layout.move_child(center, 0)
		layout.move_child(bottom_row, 1)
	else:
		_move_to(left_panel, layout)
		_move_to(right_panel, layout)
		layout.move_child(left_panel, 0)
		layout.move_child(center, 1)
		layout.move_child(right_panel, 2)
		layout.move_child(bottom_row, 3)


func _move_to(node: Control, new_parent: Node) -> void:
	if node.get_parent() != new_parent:
		node.reparent(new_parent, false)


## Height of the score, status and (if shown) history, for fitting things in portrait.
func _info_height() -> float:
	var shown := game == null or game.settings.get_bool(&"show_round_history")
	return 32.0 + 56.0 + (44.0 if shown else 0.0)


## Sizes everything so it fits inside the frame: tiles are as big as the width allows,
## and the characters take the height that is left (up to Card Chess's size).
func _apply_sizes(inner: Rect2) -> void:
	var tile_width: float
	var icon_size: float
	var slot_height: float
	var layout_gap: float
	var center_width: float
	var tile_gap := TILE_GAP

	if _portrait:
		var panel_width := (inner.size.x - PORTRAIT_PANEL_GAP) / 2.0
		tile_gap = TILE_GAP_SMALL
		tile_width = (panel_width - tile_gap * (TILES_IN_ROW - 1)) / TILES_IN_ROW
		var tile_height := tile_width / TileArt.ASPECT
		icon_size = ICON_PORTRAIT
		slot_height = 200.0
		var panel_height := icon_size + NAME_HEIGHT + PANEL_SPACING + tile_height + LiftButton.headroom_for(tile_height)
		var content := _info_height() + slot_height + 16.0 + panel_height
		layout_gap = clampf((inner.size.y - content) / 2.0, 12.0, 64.0)
		center_width = inner.size.x
	else:
		slot_height = clampf(inner.size.y * 0.23, 110.0, 200.0)   # the slots keep their size; the tiles shrank to fit one row
		center_width = maxf(CENTER_WIDTH, 2.0 * (slot_height * TileArt.ASPECT + 16.0) + SLOT_SEPARATION)
		layout_gap = SIDE_GAP
		var panel_width := (inner.size.x - center_width - 2.0 * layout_gap) / 2.0
		tile_width = (panel_width - tile_gap * (TILES_IN_ROW - 1)) / TILES_IN_ROW
		var tile_height := tile_width / TileArt.ASPECT
		var spare := inner.size.y - NAME_HEIGHT - PANEL_SPACING - tile_height - LiftButton.headroom_for(tile_height)
		if spare < ICON_MIN:    # a short window: smaller tiles, so the character still fits
			tile_height = (inner.size.y - NAME_HEIGHT - PANEL_SPACING - ICON_MIN) / (1.0 + LiftButton.POP_SCALE) - LiftButton.LIFT
			tile_width = tile_height * TileArt.ASPECT
			spare = ICON_MIN
		icon_size = clampf(spare - 8.0, ICON_MIN, ICON_LANDSCAPE)

	# Whole pixels, rounded down: the layout rounds minimum sizes up, which would
	# otherwise push the row of nine a few pixels past its space.
	tile_width = maxf(floorf(tile_width), 30.0)
	var tile_size := Vector2(tile_width, tile_width / TileArt.ASPECT)
	left_panel.set_tile_size(tile_size, tile_gap)
	right_panel.set_tile_size(tile_size, tile_gap)
	left_panel.set_icon_size(icon_size)
	right_panel.set_icon_size(icon_size)

	var slot_size := Vector2(slot_height * TileArt.ASPECT + 16.0, slot_height + 16.0)
	my_slot.custom_minimum_size = slot_size
	opponent_slot.custom_minimum_size = slot_size
	center.custom_minimum_size.x = center_width
	history.visible = game == null or game.settings.get_bool(&"show_round_history")

	layout.add_theme_constant_override("separation", roundi(layout_gap))
	bottom_row.add_theme_constant_override("separation", roundi(PORTRAIT_PANEL_GAP))
