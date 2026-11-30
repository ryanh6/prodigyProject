class_name EquationTowerScreen
extends GameScreenBase
## Page composition, input, clocks and event playback for Equation Tower. The layout lives in game_screen.tscn: the
## TARGET / FLOORS plaques stand one over the other on the left, the four stands in the middle, and the right column
## holds the clock (a TimerDial), the declarer (the portrait of whoever holds the lowest declaration, which fades in
## when they declare, like the turn column in Heavy 13 and Middle Race), what is happening, and the controls of
## whoever must act (the declare stepper, or the builder's move count, Flip and Give up). The players run along the bottom in the shared PlayerStrip, each with a Buzzer as their "hand" and their
## declaration this round as a line under it. Pattern as everywhere:
##     click -> component signal -> controller.submit(command); events -> EventPlayer -> animate -> redraw from the rules
##
## The stands are drawn from `_shown`, which follows the events one by one (the rules have already moved on to the end
## of the batch when the events arrive), so a move flies the blocks that were really there. When playback is idle
## everything is redrawn from the rules.
##
## Clocks. The rules can't see time pass, so the screen runs the clocks (GameTimer) and the HOST (seat 0, or the
## shared device) sends {"type": "timeout"} when one runs out; everyone else just shows theirs. The buzz-in window
## pauses while someone declares and carries on if their buzz is withdrawn (EquationTowerGame.window_serial says when
## it starts afresh).
##
## Who may do what on this device (`_may_act`): on a shared device everybody (every buzzer works; keys 1, 2, 3...),
## online and against bots only your own seat (your buzzer, also on Space); a spectator or a replay nothing.

## Seconds between a round ending and the round summary (or the final results) sliding in.
const SUMMARY_DELAY := 1.4
## Short holds while events play, so a buzz or a declaration can be seen before the next thing happens.
const BUZZ_BEAT := 0.35
const DECLARE_BEAT := 0.25
const RESULT_BEAT := 0.6
## The strip's largest portrait: the buzzer needs room under it.
const ROSTER_ICON := 72.0
## The declarer's portrait in the right column, and how long it takes to fade in (and out, when it changes hands).
const DECLARER_ICON := 88.0
const DECLARER_FADE_IN := 0.35
const DECLARER_FADE_OUT := 0.15
const DECLARER_LINE_SIZE := 18

const BUZZER_SCENE: PackedScene = preload("res://scenes/core/buzzer.tscn")
const PANEL_SCENE: PackedScene = preload("res://scenes/core/player_panel.tscn")

## Emitted when event playback has finished and the screen is redrawn (tests wait for it).
signal settled

var controller: GameController
var game: EquationTowerGame
var local_player_id: int = -1

@onready var background: TextureRect = %Background
@onready var page: Control = %Page
@onready var layout: VBoxContainer = %Layout
@onready var round_label: Label = %RoundLabel
@onready var menu_button: Button = %MenuButton
@onready var left_column: VBoxContainer = %LeftColumn
@onready var right_column: VBoxContainer = %RightColumn
@onready var target_panel: EquationTargetPanel = %TargetPanel
@onready var stands_row: HBoxContainer = %StandsRow
@onready var dial: TimerDial = %Dial
@onready var declarer_slot: CenterContainer = %DeclarerSlot
@onready var status_label: Label = %StatusLabel
@onready var declare_panel: EquationDeclarePanel = %DeclarePanel
@onready var solve_panel: EquationSolvePanel = %SolvePanel
@onready var roster_scroll: ScrollContainer = %RosterScroll
@onready var roster: PlayerStrip = %Roster
@onready var fly_layer: Control = %FlyLayer

var stand_views: Array[EquationStandView] = []
## The declarer's portrait in the right column (a copy of their roster panel: name, score, declaration).
var declarer_panel: PlayerPanel
## Whose portrait is there (or fading in); -1 for nobody.
var declarer_seat: int = -1
var _declarer_tween: Tween
## One buzzer per seat (indexed by seat), each under its player in the strip.
var buzzers: Array[Buzzer] = []
## The clocks: the buzz-in / undercut window, the 20 seconds to declare, and the (optional) building time.
var window_clock: GameTimer
var declare_clock: GameTimer
var solve_clock: GameTimer

var _events: EventPlayer
var _shown: Array = []          # the stands as drawn right now (bottom first)
var _shown_numbers: Array = []
var _shown_scores: Array = []
var _shown_moves: int = 0        # the builder's moves as far as playback has got
var _selection: Dictionary = {}  # {"stand", "index"}: the group the builder has picked up
var _window_serial_seen: int = -1
var _clock_serial_seen: int = -1
var _clock_serials: Dictionary = {}   # GameTimer -> the clock_serial it is counting for
var _declare_asked: int = -1     # the clock_serial the declare stepper was last set up for
var _summary_up: bool = false
var _summary_waiting: bool = false
var _gen: int = 0                # bumped when the state is replaced: playback from before it stops quietly


func _ready() -> void:
	for child in stands_row.get_children():
		var view := child as EquationStandView
		stand_views.append(view)
		view.block_chosen.connect(_on_block_chosen)
		view.stand_chosen.connect(_on_stand_chosen)
	menu_button.pressed.connect(request_pause.emit)
	declare_panel.declared.connect(_on_declared)
	solve_panel.flip_requested.connect(_on_flip_pressed)
	solve_panel.give_up_requested.connect(_on_give_up_pressed)
	window_clock = _make_clock()
	declare_clock = _make_clock()
	solve_clock = _make_clock()
	_events = EventPlayer.new(_play_event)
	_events.idle.connect(_on_idle)
	roster.max_icon_size = ROSTER_ICON
	declarer_panel = PANEL_SCENE.instantiate() as PlayerPanel
	declarer_slot.add_child(declarer_panel)
	declarer_panel.set_icon_size(DECLARER_ICON)
	declarer_panel.set_line(0, "")   # the line keeps its height from the start, so nothing under it moves later
	declarer_panel.line(0).add_theme_font_size_override("font_size", DECLARER_LINE_SIZE)
	declarer_panel.modulate.a = 0.0
	resized.connect(_resize_page)
	_resize_page()


func _make_clock() -> GameTimer:
	var clock := GameTimer.new()
	add_child(clock)
	clock.expired.connect(_on_clock_expired.bind(clock))
	return clock


## Keeps the page inside the gold frame of the background; the containers do the rest.
func _resize_page() -> void:
	if background == null or background.texture == null:
		return
	var bounds := FrameLayout.inner_rect(size, background.texture, 15)
	page.position = bounds.position
	page.size = bounds.size
	layout.position = Vector2.ZERO
	layout.size = bounds.size


func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as EquationTowerGame
	local_player_id = controller.local_player_id
	background.texture = controller.look.background()
	_resize_page()
	var icons: Array = []
	for seat in game.player_count:
		icons.append(controller.look.icon(seat))
	roster.setup(icons)
	buzzers.clear()
	for panel in roster.seats:
		panel.show_player(panel.seat, _player_name(panel.seat), controller.look.icon(panel.seat))
		var buzzer := BUZZER_SCENE.instantiate() as Buzzer
		panel.add_hand(buzzer)
		buzzer.buzzed.connect(_on_buzzer.bind(panel.seat))
		buzzers.append(buzzer)
		panel.set_score(0)
	_assign_hotkeys()
	controller.events_received.connect(_events.enqueue)
	controller.state_replaced.connect(_on_state_replaced)
	_sync()


## A shared keyboard: keys 1, 2, 3... hit the buzzers in seat order. Your own device: Space hits yours.
func _assign_hotkeys() -> void:
	for seat in buzzers.size():
		var key := KEY_NONE
		if local_player_id == -1 and seat < 9:
			key = (KEY_1 + seat) as Key
		elif local_player_id == seat:
			key = KEY_SPACE
		buzzers[seat].hotkey = key


# --- Who may act --------------------------------------------------------------------------------------------------

func _player_name(seat: int) -> String:
	var text := PlayerInfo.display_name(seat)
	return text + " (you)" if seat == local_player_id else text


## May this device act for `seat`? (Bots act through the controller, a spectator never.)
func _may_act(seat: int) -> bool:
	if seat < 0 or controller == null or controller.is_spectator() or controller.is_bot(seat):
		return false
	return local_player_id == -1 or local_player_id == seat


## Does this device keep the clock (send the timeouts)? The host's seat, or the shared device.
func _keeps_clock() -> bool:
	return controller != null and not controller.is_spectator() and (local_player_id == -1 or local_player_id == 0)


func _can_build() -> bool:
	return game.phase == EquationTowerGame.Phase.SOLVING and _may_act(game.solver) and not _events.is_busy()


func is_animating() -> bool:
	return _events != null and _events.is_busy()


# --- Input --------------------------------------------------------------------------------------------------------

func _on_buzzer(seat: int) -> void:
	if game.can_buzz(seat) and _may_act(seat):
		controller.submit({"type": "buzz", "player": seat})


func _on_declared(moves: int) -> void:
	var seat := game.declaring_player
	if game.phase == EquationTowerGame.Phase.DECLARING and _may_act(seat):
		controller.submit({"type": "declare", "player": seat, "moves": moves})


func _on_block_chosen(stand: int, index: int) -> void:
	if not _can_build():
		return
	if not _selection.is_empty() and int(_selection["stand"]) == stand and int(_selection["index"]) == index:
		_selection = {}
	else:
		_selection = {"stand": stand, "index": index}
	_refresh_controls()


func _on_stand_chosen(stand: int) -> void:
	if not _can_build() or _selection.is_empty():
		return
	var from := int(_selection["stand"])
	var index := int(_selection["index"])
	_selection = {}
	if stand == from:
		_refresh_controls()   # clicking the stand it came from puts the group back down
		return
	controller.submit({"type": "move", "player": game.solver, "stand": from, "index": index, "to": stand})
	_refresh_controls()


func _on_flip_pressed() -> void:
	if not _can_build() or _selection.is_empty():
		return
	var stand := int(_selection["stand"])
	var count := game.stands_model.height(stand) - int(_selection["index"])
	_selection = {}
	if count >= 2:
		controller.submit({"type": "flip", "player": game.solver, "stand": stand, "count": count})
	_refresh_controls()


func _on_give_up_pressed() -> void:
	if game.phase == EquationTowerGame.Phase.SOLVING and _may_act(game.solver):
		_selection = {}
		controller.submit({"type": "give_up", "player": game.solver})


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _selection.is_empty():
		_selection = {}
		_refresh_controls()
		get_viewport().set_input_as_handled()


# --- Clocks -------------------------------------------------------------------------------------------------------

## Starts, pauses, resumes or stops the clocks to match the rules' phase, and points the dial at the running one.
func _sync_clock() -> void:
	match game.phase:
		EquationTowerGame.Phase.OPEN, EquationTowerGame.Phase.BIDDING:
			declare_clock.stop()
			solve_clock.stop()
			if game.window_serial != _window_serial_seen:
				window_clock.start(game.clock_seconds())   # a new round or a new declaration: the full time again
			else:
				window_clock.resume()   # a withdrawn buzz: carry on where it stopped
			_window_serial_seen = game.window_serial
			_clock_serials[window_clock] = game.clock_serial
			dial.track(window_clock)
		EquationTowerGame.Phase.DECLARING:
			window_clock.pause()
			solve_clock.stop()
			if game.clock_serial != _clock_serial_seen:
				declare_clock.start(game.clock_seconds())
			_clock_serials[declare_clock] = game.clock_serial
			dial.track(declare_clock)
		EquationTowerGame.Phase.SOLVING:
			window_clock.stop()
			declare_clock.stop()
			if game.clock_seconds() > 0:
				if game.clock_serial != _clock_serial_seen:
					solve_clock.start(game.clock_seconds())
				_clock_serials[solve_clock] = game.clock_serial
				dial.track(solve_clock)
			else:
				solve_clock.stop()
				dial.track(null)
		_:
			window_clock.stop()
			declare_clock.stop()
			solve_clock.stop()
			dial.track(null)
	_clock_serial_seen = game.clock_serial


## A clock ran out: the host says so (if the rules are still in the phase that clock was counting).
func _on_clock_expired(clock: GameTimer) -> void:
	if game == null or not _keeps_clock():
		return
	var serial := int(_clock_serials.get(clock, -1))
	if serial == game.clock_serial and game.clock_seconds() > 0:
		controller.submit({"type": "timeout", "serial": serial})


# --- Events -------------------------------------------------------------------------------------------------------

func _play_event(event: Dictionary) -> void:
	var generation := _gen
	match StringName(event["type"]):
		EquationTowerGame.EV_ROUND_STARTED:
			var dealt: bool = Array(event["stands"]) != _shown or int(event["round_number"]) == 1
			_selection = {}
			_shown = EquationTowerSolver.copy_stands(event["stands"])
			_shown_numbers = Array(event["numbers"]).duplicate()
			for view in stand_views:
				view.set_result(0)
			_show_declarer(-1, 0)
			_draw_stands()
			target_panel.show_target(int(event["target"]), int(event["height"]))
			target_panel.pop()
			_refresh_controls()
			_sync_clock()
			if dealt:
				for view in stand_views:
					view.drop_all()
				await Motion.pause(self, 0.5)
		EquationTowerGame.EV_BUZZED:
			buzzers[int(event["player_id"])].press()
			buzzers[int(event["player_id"])].set_lit(true)
			_sync_clock()
			await Motion.pause(self, BUZZ_BEAT)
		EquationTowerGame.EV_DECLARED:
			var seat := int(event["player_id"])
			roster.seats[seat].set_line(0, _moves_text(int(event["moves"])), EquationTowerStyle.GOOD)
			roster.seats[seat].pop_line(0)
			_show_declarer(seat, int(event["moves"]))
			await Motion.pause(self, DECLARE_BEAT)
		EquationTowerGame.EV_SOLVING_STARTED:
			_shown_moves = 0
		EquationTowerGame.EV_MOVED:
			_count_move()
			await _play_move(event, generation)
		EquationTowerGame.EV_FLIPPED:
			_count_move()
			await _play_flip(event, generation)
		EquationTowerGame.EV_ROUND_ENDED:
			var seat := int(event["player_id"])
			var outcome := String(event["outcome"])
			if outcome == EquationTowerGame.OUTCOME_SOLVED and int(event["stand"]) >= 0:
				stand_views[int(event["stand"])].set_result(1)
			elif outcome == EquationTowerGame.OUTCOME_FAILED:
				for view in stand_views:
					view.set_result(-1)
			if seat >= 0:
				_shown_scores[seat] = int(_shown_scores[seat]) + int(event["change"])
				roster.seats[seat].set_score(_shown_scores[seat])
				roster.seats[seat].pop_score()
				if seat == declarer_seat:
					declarer_panel.set_score(_shown_scores[seat])
					declarer_panel.pop_score()
			_sync_clock()
			await Motion.pause(self, RESULT_BEAT)


func _on_idle() -> void:
	_sync()
	settled.emit()
	if game.phase in [EquationTowerGame.Phase.ROUND_OVER, EquationTowerGame.Phase.MATCH_OVER]:
		_schedule_summary()


## A block and everything on it fly from one stand to another, then drop onto it.
func _play_move(event: Dictionary, generation: int) -> void:
	var from := int(event["stand"])
	var to := int(event["to"])
	var index := int(event["index"])
	var from_view := stand_views[from]
	var to_view := stand_views[to]
	var ids: Array = (_shown[from] as Array).slice(index)
	var ghosts: Array = []
	for offset in ids.size():
		var source := from_view.block_view(index + offset)
		if source != null:
			ghosts.append(source.make_ghost(fly_layer))
	_shown[to].append_array(ids)
	_shown[from] = (_shown[from] as Array).slice(0, index)
	to_view.hold_blocks(ids)
	_draw_stand(from)
	_draw_stand(to)
	var moves: Array = []
	for offset in ghosts.size():
		moves.append([ghosts[offset], to_view.landing_rect(int(ids[offset]))])
	if not moves.is_empty():
		await GameBlock.fly_ghosts(fly_layer, moves).finished
		if generation != _gen:
			return
	to_view.land_blocks(ids)
	await Motion.pause(self, GameBlock.DROP_TIME)


## The top blocks of a stand turn over as one (the stand view animates it).
func _play_flip(event: Dictionary, generation: int) -> void:
	var stand := int(event["stand"])
	var count := int(event["count"])
	var stack: Array = _shown[stand]
	var top := stack.slice(stack.size() - count)
	top.reverse()
	_shown[stand] = stack.slice(0, stack.size() - count) + top
	await stand_views[stand].play_flip(_shown[stand], _labels(_shown[stand]), count)
	if generation != _gen:
		return
	_draw_stand(stand)


## A move starts playing: the count ticks up and the stands stop taking clicks until it has landed.
func _count_move() -> void:
	_shown_moves += 1
	_selection = {}
	for view in stand_views:
		view.interactive = false
		view.set_targetable(false)
		view.set_selected(-1)
	if solve_panel.visible:
		solve_panel.show_progress(_shown_moves, game.allowed_moves, _may_act(game.solver), 0, "")


func _on_state_replaced() -> void:
	_gen += 1
	_events.abandon()
	for ghost in fly_layer.get_children():
		ghost.queue_free()
	for view in stand_views:
		view.cancel_animation()
		view.release_all()
	_selection = {}
	_window_serial_seen = -1
	_clock_serial_seen = -1
	_show_declarer(-1, 0, false)
	_sync()
	if game.phase == EquationTowerGame.Phase.MATCH_OVER:
		_schedule_summary()


# --- Round summary and results ------------------------------------------------------------------------------------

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
		EquationTowerGame.Phase.ROUND_OVER:
			_summary_up = true
			request_round_summary.emit(_summary_entries(), game.round_number)
		EquationTowerGame.Phase.MATCH_OVER:
			_summary_up = true
			request_match_results.emit(_summary_entries(), _results_title())


## Every player's icon, score and score before the round, in seat order.
func _summary_entries() -> Array:
	var entries: Array = []
	for seat in game.player_count:
		var score: int = game.scores[seat]
		var change := int(game.result.get("change", 0)) if int(game.result.get("player", -1)) == seat else 0
		entries.append({"icon": controller.look.icon(seat), "score": score, "previous_score": score - change, "rank_badges": true})
	return entries


func _results_title() -> String:
	var winners: Array = game.winner_ids
	if winners.size() == 1:
		return "You win!" if winners[0] == local_player_id else "%s wins!" % PlayerInfo.display_name(winners[0])
	var names: Array = winners.map(func(id): return PlayerInfo.display_name(id))
	return "Tie: " + " and ".join(names)


## The player clicked through the summary: the next round starts (online only the host sends it).
func round_summary_closed() -> void:
	_summary_up = false
	if game.phase == EquationTowerGame.Phase.ROUND_OVER and controller.may_continue_summary():
		controller.submit({"type": "next_round"})


# --- Drawing from the rules' state --------------------------------------------------------------------------------

## Everything from the rules (playback is idle).
func _sync() -> void:
	if game == null:
		return
	round_label.text = "Round %d   •   First to %d points" % [game.round_number, game.target_score()]
	_shown = game.stands
	_shown_numbers = game.numbers.duplicate()
	_shown_scores = game.scores.duplicate()
	_shown_moves = game.moves_used
	_draw_stands()
	target_panel.show_target(game.target, game.height)
	for seat in roster.seats.size():
		roster.seats[seat].set_score(_shown_scores[seat])
	_refresh_controls()
	_sync_clock()


func _labels(ids: Array) -> Array:
	return ids.map(func(id) -> String: return EquationTowerSolver.label(int(id), _shown_numbers))


func _draw_stands() -> void:
	for stand in stand_views.size():
		_draw_stand(stand)


func _draw_stand(stand: int) -> void:
	var ids: Array = _shown[stand] if stand < _shown.size() else []
	var total := ""
	if game.settings.get_bool(&"show_totals"):
		var value := EquationTowerSolver.value_of(ids, _shown_numbers)
		total = str(value) if value != EquationTowerSolver.INVALID else ""
	var view := stand_views[stand]
	view.show_stand(ids, _labels(ids), total)
	view.set_goal_height(game.height)
	var finished := game.phase in [EquationTowerGame.Phase.ROUND_OVER, EquationTowerGame.Phase.MATCH_OVER]
	if finished and String(game.result.get("outcome", "")) == EquationTowerGame.OUTCOME_SOLVED and int(game.result["stand"]) == stand:
		view.set_result(1)


func _moves_text(moves: int) -> String:
	return "%d move%s" % [moves, "" if moves == 1 else "s"]


## Buzzers, lines, whose turn it is, the status text, the declare / build controls and the stands' clickability.
func _refresh_controls() -> void:
	var phase := game.phase
	var holder := -1   # who has the floor: buzzed in, holds the lowest number, or builds
	match phase:
		EquationTowerGame.Phase.DECLARING:
			holder = game.declaring_player
		EquationTowerGame.Phase.BIDDING:
			holder = game.best_player()
		EquationTowerGame.Phase.SOLVING, EquationTowerGame.Phase.ROUND_OVER, EquationTowerGame.Phase.MATCH_OVER:
			holder = game.solver
	# Each player's declaration this round, under their buzzer: the lowest in green, beaten ones faded.
	var latest := {}
	for entry in game.declarations:
		latest[int(entry["player"])] = int(entry["moves"])
	for seat in roster.seats.size():
		var panel: PlayerPanel = roster.seats[seat]
		if latest.has(seat):
			panel.set_line(0, _moves_text(latest[seat]), EquationTowerStyle.GOOD if seat == game.best_player() else EquationTowerStyle.MUTED)
		else:
			panel.set_line(0, "")
		buzzers[seat].set_enabled(game.can_buzz(seat) and _may_act(seat))
		buzzers[seat].set_lit(seat == holder)
	roster.set_active_seat(holder if phase != EquationTowerGame.Phase.OPEN else -1)
	var declarer := game.solver if game.solver >= 0 else game.best_player()
	_show_declarer(declarer, int(latest.get(declarer, game.allowed_moves)))
	status_label.text = _status_text()
	# The declare stepper, for whoever buzzed in (if this device speaks for them).
	var declaring := phase == EquationTowerGame.Phase.DECLARING and _may_act(game.declaring_player)
	declare_panel.visible = declaring
	if declaring and _declare_asked != game.clock_serial:
		_declare_asked = game.clock_serial
		var high := game.max_declaration()
		declare_panel.ask(_player_name(game.declaring_player), 0, high, high if not game.declarations.is_empty() else mini(5, high))
	# The builder's controls (everyone sees the count).
	var building := phase == EquationTowerGame.Phase.SOLVING
	solve_panel.visible = building
	var can_build := _can_build()
	if not can_build:
		_selection = {}
	if building:
		var flip_count := 0
		if not _selection.is_empty():
			flip_count = game.stands_model.height(int(_selection["stand"])) - int(_selection["index"])
		var hint := ""
		if can_build:
			hint = "Pick up a block: everything above it comes too." if _selection.is_empty() \
				else "Click another stand to move them there, or flip them."
		else:
			hint = "%s is building." % _player_name(game.solver)
		solve_panel.show_progress(_shown_moves, game.allowed_moves, _may_act(game.solver), flip_count, hint)
	for stand in stand_views.size():
		var view := stand_views[stand]
		view.interactive = can_build
		view.set_targetable(can_build and not _selection.is_empty() and int(_selection["stand"]) != stand)
		view.set_selected(int(_selection["index"]) if not _selection.is_empty() and int(_selection["stand"]) == stand else -1)


# --- The declarer in the right column -----------------------------------------------------------------------------

## Puts `seat`'s portrait (with their name, score and `moves`) in the right column; -1 empties it. A new player fades
## in (the one there before fades out first); the same player just has their name, score and declaration refreshed.
## `animate` false puts it there at once (a replaced state).
func _show_declarer(seat: int, moves: int, animate: bool = true) -> void:
	if seat == declarer_seat:
		if seat >= 0:
			_fill_declarer(seat, moves)
		return
	declarer_seat = seat
	Motion.stop(_declarer_tween)
	if not animate:
		if seat >= 0:
			_fill_declarer(seat, moves)
		declarer_panel.modulate.a = 1.0 if seat >= 0 else 0.0
		return
	_declarer_tween = Motion.tween(self)
	if declarer_panel.modulate.a > 0.0:
		_declarer_tween.tween_property(declarer_panel, "modulate:a", 0.0, DECLARER_FADE_OUT * declarer_panel.modulate.a)
	if seat >= 0:
		_declarer_tween.tween_callback(_fill_declarer.bind(seat, moves))
		_declarer_tween.tween_property(declarer_panel, "modulate:a", 1.0, DECLARER_FADE_IN) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	else:
		_declarer_tween.tween_interval(0.0)


func _fill_declarer(seat: int, moves: int) -> void:
	if seat != declarer_seat:
		return   # a later change won while this was waiting to fade in
	declarer_panel.show_player(seat, _player_name(seat), controller.look.icon(seat))
	declarer_panel.set_score(int(_shown_scores[seat]) if seat < _shown_scores.size() else game.scores[seat])
	declarer_panel.set_rank_badge(roster.seats[seat].rank_badge(), false)
	declarer_panel.set_line(0, _moves_text(moves), EquationTowerStyle.GOOD)


func _status_text() -> String:
	match game.phase:
		EquationTowerGame.Phase.OPEN:
			var keys := "\nBuzzers: keys 1-%d" % mini(game.player_count, 9) if local_player_id == -1 \
				else ("\nBuzzer: Space" if local_player_id >= 0 else "")
			return "Can you build it? Buzz in!%s" % keys
		EquationTowerGame.Phase.DECLARING:
			var who := _player_name(game.declaring_player)
			return "%s buzzed in!" % who if _may_act(game.declaring_player) else "%s buzzed in and is choosing a number..." % who
		EquationTowerGame.Phase.BIDDING:
			var lowest := game.best()
			return "%s says %s.\nCan anyone do it in fewer?" % [_player_name(int(lowest["player"])), _moves_text(int(lowest["moves"]))]
		EquationTowerGame.Phase.SOLVING:
			var steal := "\nAn undercut: worth 2 points, or -2." if game.stolen else ""
			return "%s builds it in %s.%s" % [_player_name(game.solver), _moves_text(game.allowed_moves), steal]
	var result := game.result
	match String(result.get("outcome", "")):
		EquationTowerGame.OUTCOME_SOLVED:
			return "%s built it!  +%d" % [_player_name(int(result["player"])), int(result["change"])]
		EquationTowerGame.OUTCOME_FAILED:
			return "%s didn't build it.  %d" % [_player_name(int(result["player"])), int(result["change"])]
		EquationTowerGame.OUTCOME_NO_BUZZ:
			return "Nobody buzzed in. No points this round."
	return ""
