class_name MiddleRaceScreen
extends GameScreenBase
## Page composition, input handling and playback sequencing. The page layout lives in
## game_screen.tscn; the track, roster panels and hands are scene components.

const Rules = preload("res://games/middle_race/logic/middle_race_game.gd")
const Roles = preload("res://games/middle_race/logic/roles.gd")
const PanelScene = preload("res://games/middle_race/scenes/player_panel.tscn")
const ART := "res://games/middle_race/assets"
## Space reserved on stage for the turn owner's panel. Ability-queue entries are full copies
## of a player's panel at the same size, so they size themselves.
const TURN_SLOT := Vector2(230, 244)
## Fixed page geometry. Nothing in the page may change height while a game is played, so the
## roster (every player's hand) is pinned to the bottom of the page and never moves, and each
## region above it has a constant height. Only the window size changes these.
const ROSTER_HEIGHT := 134.0
## Height the top section (header, track, turn area) leaves for the roster. Smaller than
## ROSTER_HEIGHT on purpose: the board keeps its original size and the turn area sits lower,
## over the empty band above the roster names.
const ROSTER_RESERVE := 104.0
const PAGE_GAP := 6.0
## Turn area: tall enough for a full-size panel plus the caption under a queue entry.
const STAGE_HEIGHT := 276.0
const BROWN := Color("#302015")
const GOLD := Color("#f5d397")
## Pull a chosen target toward the player choosing it. The chooser's panel (230 wide) is wider
## than its portrait (150), so this overlaps the empty margin and leaves the two portraits
## almost touching, without covering the portrait or cards.
const TARGET_PULL := -30
## Ability-queue entrance: a newly queued player rises this far (pixels) while fading in, with
## a short stagger between players who enter on the same redraw.
const QUEUE_RISE := 26.0
const QUEUE_RISE_TIME := 0.35
const QUEUE_STAGGER := 0.1
## Ability-queue shuffle: when an entry ahead of it leaves, the entries behind slide along to
## their new place over this long (seconds) instead of jumping.
const QUEUE_SLIDE_TIME := 0.35
## Entries in line overlap: each player sits this fraction of their portrait width behind the
## player ahead of them (0.5 = half hidden). The earlier in line, the further in front.
const QUEUE_OVERLAP := 0.5
## (This also applies to racers waiting in a Push line: see _push_line.)
## The exception: a full-size player who comes after a group ending in small target icons is not
## tucked behind them. It starts this many pixels past the last small icon's edge instead.
const QUEUE_GAP_AFTER_TARGET := 12.0
## Fade at the end of the ability queue: entries are fully visible up to QUEUE_FADE_INSET pixels
## inside the right edge of the game board, fade out over QUEUE_FADE_WIDTH pixels and are gone
## past that, so a long queue never runs out over the page border.
const QUEUE_FADE_INSET := 24.0
const QUEUE_FADE_WIDTH := 72.0
const QUEUE_FADE_SHADER := """
shader_type canvas_item;
uniform float fade_start = 100000.0;
uniform float fade_end = 100001.0;
varying float canvas_x;
void vertex() {
	canvas_x = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).x;
}
void fragment() {
	COLOR.a *= 1.0 - smoothstep(fade_start, fade_end, canvas_x);
}
"""
## Draw order inside the queue. Groups are spaced this far apart in z, so the entries inside a
## group (the push line) can never reach into the next group's range.
const QUEUE_GROUP_Z := 100
## Where a push line's first racer sits in z inside its group; each one waiting is one lower.
const QUEUE_PUSH_Z := 50
## Role select: a grid of squares, DRAFT_TOP_ROW on the top row and the rest below. Slots past
## the real roles would be placeholders for roles that are not designed yet (none at present:
## all 13 slots are roles).
const DRAFT_SLOTS := 13
const DRAFT_TOP_ROW := 6
const DRAFT_GAP := 14
const REACTION_LABELS := {
	"push": "Push each racer sharing your space, one at a time",
	"reset": "Choose whose cards to refill",
	"delete": "Choose a hand to inspect",
	"keep": "Choose the one card this racer keeps",
	"with": "Choose a racer to move with you",
	"mirror": "Choose a racer to move in the opposite direction",
	"one": "Move one space or skip",
	"offer": "Choose a card to give, then choose the racer who gets it",
	"copy": "Choose a racer whose ability you copy",
	"union": "Pull the racers one space ahead onto your space, or skip",
}

## Seconds between a round's last move finishing and the round summary sliding in.
const SUMMARY_DELAY := 1.0

@export var movement_duration: float = 0.55
@export var reading_pause: float = 1.25
@export var ability_intro: float = 0.3

var _player := EventPlayer.new(_play_update)
## True while a move is being shown (input is locked). The EventPlayer owns this.
var _busy: bool:
	get:
		return _player.is_busy()
var _presentation_actor: int = -1
## True when the step being shown is a plain card move (not an ability).
var _presentation_card: bool = false
## The racer the step being shown was used on (-1 if none). Shown beside the actor's queue entry
## for as long as the step plays, just as it was while the actor was choosing.
var _presentation_target: int = -1
var _presentation_text: String = ""

var _controller: GameController
var _race: Rules
## Round summary. Every racer's "score" there is their space on the track. The round that was
## last summarised, and where everybody stood when it began, tell when a round has just ended
## and what changed during it.
var _summary_round: int = 1
var _round_start_positions: Array[int] = []
var _summary_up: bool = false   # the round summary is showing (or sliding in)
var _summary_pending_round: int = 0   # the round whose summary the timer will show
var _summary_pending_entries: Array = []   # what that summary shows, captured when the round ended
var _summary_timer: Timer
@onready var _track: MiddleRaceTrackView = $Page/Layout/Track
@onready var _status: Label = $Page/Layout/Header/Status
@onready var _detail: Label = $Page/Layout/Detail
@onready var _roster: HBoxContainer = $Page/RosterScroll/Roster
@onready var _roster_scroll: ScrollContainer = $Page/RosterScroll
## Height the page's top section (header, track, turn area) may use, set by _resize_page.
var _layout_height: float = 0.0
@onready var _draft_row: VBoxContainer = $Page/Layout/DraftScroll/DraftRow
## The role squares of the current draft screen (real roles only): role -> square.
var _role_squares: Dictionary[int, MiddleRaceRoleSquare] = {}
var _panels: Dictionary[int, MiddleRacePlayerPanel] = {}
@onready var _action_panel: VBoxContainer = $Page/Layout/Stage/ActionPanel
@onready var _stage: HBoxContainer = $Page/Layout/Stage
@onready var _turn_slot: VBoxContainer = $Page/Layout/Stage/TurnSlot
@onready var _queue: HBoxContainer = $Page/Layout/Stage/QueueScroll/Queue
## The turn owner is the only seat whose real panel leaves the roster: seat -> slot marker.
var _stage_slots: Dictionary[int, Control] = {}
## Ability-queue entries are copies of the real panels: seat -> copy. The real panel stays in
## the roster (or the turn slot); copies are rebuilt from the same state on every redraw.
var _queue_panels: Dictionary[int, MiddleRacePlayerPanel] = {}
## Each ability owner's queue group (the owner's entry plus the entries of the players they
## chose), so a chosen target sits right beside the player choosing it: seat -> group.
var _queue_groups: Dictionary[int, HBoxContainer] = {}
## Scaled-down copies of players chosen as an ability's target: seat -> copy. Kept apart from
## _queue_panels so a player can appear both as an ability owner/turn owner and as a target.
var _target_panels: Dictionary[int, MiddleRacePlayerPanel] = {}
## When each queue entry's entrance begins ("ability:3", "target:5" -> seconds). The queue is
## rebuilt on every redraw, so a rebuilt entry resumes its entrance from this time instead of
## restarting or snapping to fully visible. Entries leave the dictionary when they leave the queue.
var _entry_begin: Dictionary[String, float] = {}
var _current_entries: Dictionary[String, bool] = {}
var _entering_count: int = 0
## The box of every entry currently in the queue, by the same keys as _entry_begin. The queue is
## rebuilt on every redraw, so before it is cleared each box's on-screen x is read from here.
var _entry_boxes: Dictionary[String, Control] = {}
## Where an entry that survived a redraw was on screen (global x) before the rebuild. It is
## compared with the entry's new layout position once the containers have sorted, and the entry
## slides across the difference. Includes any slide still in progress, so a redraw mid-slide
## carries on from where the entry visibly was.
var _slide_from: Dictionary[String, float] = {}
## False from a rebuild until the new layout has been measured: boxes are not at their real
## positions until then, so their x must not be recorded.
var _queue_settled: bool = true
## Fades the queue out past the right edge of the board. Shared by every node under the queue.
var _queue_fade: ShaderMaterial
var _hand_owner: int = -1
var _hand_selectable: bool = false
var _roster_slots: Dictionary[int, Control] = {}
var _placed_panels: Dictionary[int, bool] = {}
var _portraits_queued: bool = false
var _card_views: Dictionary[int, PlayingCard] = {}
var _card_faces: Dictionary[int, Texture2D] = {}
var _selected_card: int = -1
var _selection_context: String = ""
@onready var _buttons: HFlowContainer = $Page/Layout/Stage/ActionPanel/Buttons
## Commands that choose another player, keyed by the target's seat. Those players flash in
## their panel and are chosen by clicking them.
var _pick_commands: Dictionary[int, Dictionary] = {}
var _tokens: Array[Texture2D] = []

@onready var _layout: VBoxContainer = $Page/Layout
@onready var _page: Control = $Page
@onready var _background: TextureRect = $Background


## The turn timer (option): the shared clock, the line along the bottom and the "Time's up" notice.
var turn_clock: TurnClock


func _ready() -> void:
	for role in Roles.NAMES:
		_tokens.append(load("%s/tokens/%s.png" % [ART, role.to_lower()]) as Texture2D)
	_card_faces[0] = load(ART + "/cards/card_0.png") as Texture2D
	for number in range(1, 5):
		_card_faces[number] = load("%s/cards/card_%d.png" % [ART, number]) as Texture2D
	_track.tokens = _tokens
	$Page/Layout/Header/Pause.pressed.connect(request_pause.emit)
	for scroll in [$Page/Layout/DraftScroll, $Page/Layout/Stage/QueueScroll, $Page/RosterScroll]:
		scroll.get_h_scroll_bar().value_changed.connect(func(_value: float) -> void: _update_portraits())
	resized.connect(_resize_page)
	# Slot positions are only final once the containers have finished sorting, which can
	# take several passes on the first frame. Re-place the portraits after each sort.
	for container in [_layout, _roster, _stage, _turn_slot, _queue, _draft_row]:
		container.sort_children.connect(_queue_portrait_update)
	_queue.add_theme_constant_override("separation", _queue_separation())
	_setup_queue_fade()
	_resize_page()
	turn_clock = TurnClock.attach(self, func() -> bool: return not _busy)


func bind(controller: GameController) -> void:
	_controller = controller
	turn_clock.bind(controller)
	_background.texture = controller.look.background()
	_race = Rules.new()
	_race.from_dict(controller.logic.to_dict())
	_track.race = _race
	_summary_timer = Timer.new()
	_summary_timer.one_shot = true
	_summary_timer.timeout.connect(_show_summary)
	add_child(_summary_timer)
	_reset_round_tracking()
	_resize_page()
	controller.events_received.connect(_on_events)
	_player.idle.connect(_refresh)   # everything shown: unlock input and redraw
	controller.state_replaced.connect(_replace_state)
	_refresh()


func _resize_page() -> void:
	var bounds := FrameLayout.inner_rect(size, _background.texture, 15)
	_page.position = bounds.position
	_page.size = bounds.size
	# The roster is pinned to the bottom edge; the rest of the page lays out above it.
	_roster_scroll.position = Vector2(0, bounds.size.y - ROSTER_HEIGHT)
	_roster_scroll.size = Vector2(bounds.size.x, ROSTER_HEIGHT)
	_layout_height = maxf(bounds.size.y - ROSTER_RESERVE - PAGE_GAP, 0.0)
	_layout.position = Vector2.ZERO
	_layout.size = Vector2(bounds.size.x, _layout_height)
	_fit_track()
	_track.refresh()
	_update_portraits.call_deferred()


## Sizes the track from the window alone. The header and the turn area have fixed heights, so
## the board is the same size in every game state: what is on stage (ability queue, targets,
## buttons) never changes it. Measuring the stage here would shrink the board whenever a
## panel happened to be taller for a moment.
func _fit_track() -> void:
	if _layout_height <= 0.0 or not _track.visible:
		return
	var separation: float = _layout.get_theme_constant("separation")
	var header := $Page/Layout/Header as Control
	var detail_height := 0.0
	var rows := 3  # header, track, turn area
	if _detail.visible:
		detail_height = _detail.get_combined_minimum_size().y
		rows += 1
	# The turn area is empty once the race is over, so the detail line takes its space.
	var stage_height: float = STAGE_HEIGHT - detail_height - (separation if _detail.visible else 0.0)
	_stage.custom_minimum_size.y = stage_height
	var free: float = _layout_height - header.get_combined_minimum_size().y - detail_height \
		- stage_height - separation * (rows - 1)
	var width := floorf(free / MiddleRaceTrackView.height_ratio()) - 1.0
	width = minf(_layout.size.x, width)
	if width >= _layout.size.x - 1.0:
		_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_track.custom_minimum_size.x = 0.0
	else:
		_track.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_track.custom_minimum_size.x = width


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", BROWN)
	return label


func _on_events(events: Array) -> void:
	var update: Dictionary = events[0].duplicate(true) if not events.is_empty() else {}
	if not update.has("state"):
		update["state"] = _controller.logic.to_dict()
	_player.enqueue_one(update)


func _replace_state() -> void:
	turn_clock.reset()   # a fresh state: whoever is up gets a fresh clock
	_player.abandon()   # whatever was being shown can no longer finish: stop it and drop the rest
	_summary_timer.stop()
	_presentation_actor = -1
	_presentation_card = false
	_presentation_target = -1
	_presentation_text = ""
	_track.snap()
	_race.from_dict(_controller.logic.to_dict())
	_reset_round_tracking()
	_refresh()


## Shows one update: each step of it (the actor's ability panel rises, the pieces move, a pause to
## read it), then the final state. The player calls this for each update in turn.
func _play_update(update: Dictionary) -> void:
	var generation := _player.generation
	for step in update.get("steps", []):
		var previous := _track.piece_boxes()
		_presentation_actor = step["actor"]
		_presentation_card = step.get("card", false)
		_presentation_target = step.get("target", -1)
		_presentation_text = step["description"]
		_race.from_dict(step["state"])
		_refresh()
		# Keep pieces at their old locations while the ability panel rises.
		_track.hold(previous)
		await Motion.pause(self, ability_intro)
		if generation != _player.generation:
			return
		await _track.animate_from(previous, movement_duration, step.get("moved", []))
		if generation != _player.generation:
			return
		await Motion.pause(self, reading_pause)
		if generation != _player.generation:
			return
	_race.from_dict(update["state"])
	_track.snap()
	_presentation_actor = -1
	_presentation_card = false
	_presentation_target = -1
	_presentation_text = ""
	_refresh()
	_check_round_end()


# --- Round summary ---------------------------------------------------------------------

func _positions() -> Array[int]:
	var result: Array[int] = []
	for racer in _race.racers:
		result.append(racer.position)
	return result


## Starts counting rounds from the state on screen (a new match, or a resync).
func _reset_round_tracking() -> void:
	_summary_round = _race.round_number
	_round_start_positions = _positions()


## Called once the screen has caught up with an update. When the turn order has come round to a
## new round, the round that just finished gets its summary a moment later (never once the race
## is complete: the final result is already on the page then).
func _check_round_end() -> void:
	if _race.drafting:
		_round_start_positions = _positions()   # the race starts from wherever the draft left them
		_summary_round = _race.round_number
		return
	if _race.round_number <= _summary_round:
		return
	var finished_round := _summary_round
	_summary_round = _race.round_number
	if _race.complete or _summary_up:
		_round_start_positions = _positions()
		return
	_summary_pending_round = finished_round
	_summary_pending_entries = _summary_entries()
	_round_start_positions = _positions()   # the next round is measured from here
	_summary_timer.start(SUMMARY_DELAY)


func _show_summary() -> void:
	if _race == null or _race.complete or _summary_up or _summary_pending_round <= 0:
		return
	_summary_up = true
	request_round_summary.emit(_summary_pending_entries, _summary_pending_round)
	_summary_pending_round = 0


## Every racer's icon, their space now and their space when the round began, in seat order.
## Racers are ranked by space (furthest along first, ties to the lower seat); no score boxes are
## drawn ("show_score": false), the order says it all.
func _summary_entries() -> Array:
	var entries: Array = []
	for seat in _race.player_count:
		var score: int = _race.racers[seat].position
		var before: int = _round_start_positions[seat] if seat < _round_start_positions.size() else score
		entries.append({"icon": _controller.look.icon(seat), "score": score, "previous_score": before, "show_score": false})
	return entries


## The player clicked through the summary.
func round_summary_closed() -> void:
	_summary_up = false


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _refresh() -> void:
	_clear(_draft_row)
	_card_views = {}
	_clear(_buttons)
	_set_pick_commands({})
	_draft_row.get_parent().visible = _race.drafting
	_stage.visible = not _race.drafting
	_track.visible = not _race.drafting
	_detail.visible = _race.drafting or _race.complete
	_fit_track()
	_track.refresh()
	var actor := _race.action_player()
	var online := _controller.is_online()
	var viewer := _controller.local_player_id if online else actor
	var can_act := not online or viewer == actor
	_update_status(actor, viewer)
	var reaction := _race.pending_reaction_name()
	var context := "%d/%d/%s" % [actor, viewer, reaction]
	if context != _selection_context:
		_selected_card = -1
	_selection_context = context
	var hand_owner := actor
	if reaction == "keep":
		hand_owner = _race.reactions[0].target
	if not _race.racers[hand_owner].cards.has(_selected_card):
		_selected_card = -1
	_hand_owner = hand_owner
	_hand_selectable = can_act and not _busy and reaction in ["", "keep", "offer"] and not _silence_ability_ready()
	_draw_roster(hand_owner, _hand_selectable)
	_draw_stage()
	# While choosing among another player's cards, that player's roster panel flashes: their
	# hand in the player list is where the card is picked.
	for seat in _panels:
		_panels[seat].set_attention(reaction == "keep" and _hand_selectable and seat == hand_owner)
	if _race.drafting:
		_draw_draft(can_act)
		return
	if not _race.complete:
		_refresh_actions()


func _choose_card(number: int) -> void:
	if _busy:
		return
	_selected_card = -1 if _selected_card == number else number
	# A hand can hold a number twice, so selection goes through the hand, not one card.
	if _panels.has(_hand_owner):
		_panels[_hand_owner].hand.set_selected_number(_selected_card)
	for seat in _queue_panels:
		_queue_panels[seat].hand.set_selected_number(_selected_card if seat == _hand_owner else -1)
	for seat in _target_panels:
		_target_panels[seat].hand.set_selected_number(_selected_card if seat == _hand_owner else -1)
	_refresh_actions()


func _refresh_actions() -> void:
	_clear(_buttons)
	var picks: Dictionary[int, Dictionary] = {}
	_set_pick_commands(picks)
	if _busy:
		return
	var actor := _race.action_player()
	if _controller.is_online() and _controller.local_player_id != actor:
		return
	for command in _race.available_actions():
		if command.has("card") and command["card"] != _selected_card:
			continue
		if command["type"] == "move" or command.get("skip", false) or (command["type"] == "react" and not command.has("target")):
			_add_action(command)
		elif command.has("target") and not picks.has(command["target"]):
			picks[command["target"]] = command
	_set_pick_commands(picks)
	_update_portraits.call_deferred()


## Stores the target-choosing commands and lights up exactly those players.
func _set_pick_commands(picks: Dictionary[int, Dictionary]) -> void:
	_pick_commands = picks
	for seat in _panels:
		_panels[seat].set_pickable(_pick_commands.has(seat))


func _pick_player(seat: int) -> void:
	if _busy or not _pick_commands.has(seat):
		return
	_send(_pick_commands[seat])


func _update_status(actor: int, viewer: int) -> void:
	# The status is one line (it never wraps, which would move the page).
	if _race.complete:
		_status.text = "Race complete"
		_detail.text = "First and last lose. Every racer in between is safe."
		return
	if _race.drafting:
		_status.text = "Choose a role  •  %s" % _race.racer_name(actor)
		_detail.text = "Click an available piece to choose your role."
		return
	var prompt := "Choose a move card"
	var reaction_name := _race.pending_reaction_name()
	if not reaction_name.is_empty():
		prompt = REACTION_LABELS[reaction_name]
		if reaction_name == "keep":
			prompt = "Choose the one card %s keeps (click it in the player list below)" % _race.racer_name(_race.reactions[0].target)
	if _busy and not _presentation_text.is_empty():
		prompt = _presentation_text
	_status.text = "Round %d  •  %s  •  %s" % [_race.round_number, _race.racer_name(actor), prompt]
	var viewing: MiddleRaceRacer = _race.racers[viewer]
	var ability: String = Roles.RULES[viewing.role]
	if viewing.role == Roles.COPY:
		if viewing.copied >= 0:
			ability += " Copying %s: %s" % [Roles.NAMES[viewing.copied], Roles.RULES[viewing.copied]]
		else:
			ability += " Not copying anyone yet."
	if _race.is_silenced(viewer):
		ability = "Your ability is currently silenced."
	_detail.text = ability + " " + _race.last_action


func _draw_roster(hand_owner: int, selectable: bool) -> void:
	# Left to right in play order (MiddleRaceGame.play_order), like every strip of players.
	var seats: Array[int] = _race.play_order()
	if seats.is_empty() or _race.drafting:
		seats.clear()
		for seat in _race.player_count:
			seats.append(seat)
	for index in seats.size():
		var seat := seats[index]
		if not _panels.has(seat):
			var panel := PanelScene.instantiate() as MiddleRacePlayerPanel
			panel.seat = seat
			var slot := Control.new()
			slot.custom_minimum_size = Vector2(MiddleRacePlayerPanel.ROSTER_WIDTH + 4.0, ROSTER_HEIGHT)
			slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_roster.add_child(slot)
			_roster_slots[seat] = slot
			add_child(panel)
			panel.card_chosen.connect(_choose_player_card)
			panel.player_chosen.connect(_pick_player)
			_panels[seat] = panel
		var panel := _panels[seat]
		_roster.move_child(_roster_slots[seat], index)
		_show_player(panel, seat, selectable)
		if seat == hand_owner:
			_card_views = panel.cards


## Fills a panel (the real one or a queue copy) from the current race state.
func _show_player(panel: MiddleRacePlayerPanel, seat: int, selectable: bool) -> void:
	var name := _race.racer_name(seat)   # the player's name; their role shows as the token on the portrait
	var rank := _race.finish_order.find(seat) + 1
	if rank > 0:
		name = "%d. %s" % [rank, name]
		if _race.complete and rank in [1, _race.player_count]:
			name += "\nLOST"
	var racer := _race.racers[seat]
	var owns_hand := seat == _hand_owner
	# No token until the player has drafted a role.
	var token: Texture2D = _tokens[racer.role] if racer.role >= 0 else null
	# Copy shows the token of the ability they are using, small on their portrait.
	var copied_token: Texture2D = null
	var copied_name := ""
	if racer.role == Roles.COPY and racer.copied >= 0:
		copied_token = _tokens[racer.copied]
		copied_name = Roles.NAMES[racer.copied]
	panel.show_racer(name, _controller.look.icon(seat), racer.cards, _card_faces,
		selectable and owns_hand and not _race.complete and not _race.drafting,
		_selected_card if owns_hand else -1, token, copied_token, copied_name)


## Exactly one seat is lit at a time: whoever is being shown acting during playback, otherwise
## whoever must act now. The turn owner is only lit while they hold the action themselves; once
## an ability in the queue has the action, the player who moved is faded.
func _is_active(seat: int) -> bool:
	if _race.complete:
		return true
	if _presentation_actor >= 0:
		return seat == _presentation_actor
	return seat == _race.action_player()


func _choose_player_card(_seat: int, number: int) -> void:
	_choose_card(number)


func _draw_stage() -> void:
	_current_entries = {}
	_entering_count = 0
	_remember_entry_positions()
	_clear(_turn_slot)
	_clear(_queue)
	_stage_slots.clear()
	_queue_panels.clear()
	_target_panels.clear()
	_queue_groups.clear()
	if _race.drafting or _race.complete:
		_forget_left_entries()
		_update_portraits.call_deferred()
		_apply_queue_slides.call_deferred()
		return
	# Cards another player must choose from are picked in the roster, so that hand is not
	# duplicated beside the chooser, and a turn owner whose hand it is returns to the roster too.
	var keep_reaction: MiddleRaceReaction = _race.reactions[0] if _race.pending_reaction_name() == "keep" else null
	var keep_target: int = keep_reaction.target if keep_reaction != null else -1
	_add_turn_slot(_race.turn_player, _race.turn_player != keep_target)
	# The turn owner can also have an ability pending (or playing): that gets its own copy in
	# the queue, while the real panel stays in the turn slot.
	if _presentation_actor >= 0 and not _presentation_card:
		_add_queue_entry(_presentation_actor, "Ability")
	# Silence's ability is not a reaction: it is available from the very start of their turn, so
	# it is queued then (with the chosen target beside it) rather than only once it is used.
	if _silence_ability_ready():
		_add_queue_entry(_race.turn_player, "Ability · Silence")
	var queued: Dictionary[int, Array] = {}
	for reaction in _race.reactions:
		if not queued.has(reaction.seat):
			queued[reaction.seat] = []
		queued[reaction.seat].append(reaction.name().capitalize())
	# Players who were chosen by an ability: target seat -> the seat choosing them. Push lines up
	# every racer it still has to push: place 0 is the one being pushed now, the rest wait.
	var targets: Dictionary[int, int] = {}
	var places: Dictionary[int, int] = {}
	for reaction in _race.reactions:
		if reaction == keep_reaction:
			continue
		var line: Array[int] = []
		if reaction.kind == MiddleRaceReaction.Kind.PUSH:
			line = _push_line(reaction)
			# While a push plays back, the racer just pushed has left the line (and the space), but
			# stays up front until their move has been shown; the racers still waiting stay behind.
			if _presentation_target >= 0 and not _presentation_card \
					and reaction.seat == _presentation_actor and not line.has(_presentation_target):
				line.push_front(_presentation_target)
		elif reaction.target >= 0:
			line.append(reaction.target)
		# Every chosen target gets its own panel, even if that player is already shown as the
		# turn owner or as an ability owner in the queue.
		for place in line.size():
			if not targets.has(line[place]):
				targets[line[place]] = reaction.seat
				if reaction.kind == MiddleRaceReaction.Kind.PUSH:
					places[line[place]] = place
	# The racer an ability step was used on stays beside the actor while that step plays (the
	# reaction that held them is already resolved, so the loop above no longer finds them).
	if _presentation_target >= 0 and not _presentation_card and _presentation_actor >= 0 \
			and not targets.has(_presentation_target):
		targets[_presentation_target] = _presentation_actor
	for seat in queued:
		_add_queue_entry(seat, "Ability · " + " → ".join(queued[seat]))
	for seat in targets:
		var place: int = places.get(seat, -1)
		_add_queue_entry(seat, "" if place > 0 else "Target", targets[seat], place)
	_forget_left_entries()
	_stack_queue()
	_share_queue_fade(_queue)
	_update_portraits.call_deferred()
	_apply_queue_slides.call_deferred()


## The racers a Push still has to push, in order. The first is the one being decided now (it
## stays up front while its move is shown); the rest only wait while they still share the
## pusher's space, matching what the rules will skip.
func _push_line(reaction: MiddleRaceReaction) -> Array[int]:
	var line: Array[int] = []
	if reaction.target >= 0:
		line.append(reaction.target)
	var space: int = _race.racers[reaction.seat].position
	for victim in reaction.victims:
		if not line.has(victim) and _race.racers[victim].position == space:
			line.append(victim)
	return line


## True while Silence holds the action at the start of their turn with their ability unused.
## Not while a step is being played back (a card move leaves the ability unused but it can no
## longer be chosen) and not while a reaction holds the action.
func _silence_ability_ready() -> bool:
	if _presentation_actor >= 0 or _race.drafting or _race.complete or not _race.reactions.is_empty():
		return false
	for command in _race.available_actions():
		if command["type"] == "silence":
			return true
	return false


## Reserves the turn owner's spot; the real panel is moved over it by _update_portraits.
func _add_turn_slot(seat: int, promote: bool = true) -> void:
	var box := VBoxContainer.new()
	# Hug the inner edge of the turn area so the turn owner sits near the centre of the page.
	box.size_flags_horizontal = Control.SIZE_SHRINK_END
	_turn_slot.add_child(box)
	var marker := Control.new()
	marker.custom_minimum_size = TURN_SLOT
	box.add_child(marker)
	if promote:
		_stage_slots[seat] = marker


## Adds a copy of a player's panel to the ability queue. The roster keeps the real panel.
## A target (chooser >= 0) gets a scaled-down panel and is grouped right beside its chooser,
## with its portrait's bottom lined up with the full-size portraits.
## `waiting` is set for a racer in a push line: 0 is the one being pushed now, 1 and up wait behind
## it, half hidden. -1 (the default) is any other target.
func _add_queue_entry(seat: int, caption: String, chooser: int = -1, waiting: int = -1) -> void:
	var is_target := chooser >= 0
	if (_target_panels if is_target else _queue_panels).has(seat):
		return
	var group: HBoxContainer = _queue_groups.get(chooser) if is_target else null
	if group == null:
		group = HBoxContainer.new()
		group.add_theme_constant_override("separation", TARGET_PULL)
		_queue.add_child(group)
		if not is_target:
			_queue_groups[seat] = group
	var parent: Container = group
	if is_target:
		# Several targets of one chooser keep a normal gap between themselves.
		var row := group.get_node_or_null("Targets") as HBoxContainer
		if row == null:
			row = HBoxContainer.new()
			row.name = "Targets"
			group.add_child(row)
		parent = row
		if waiting >= 0:
			# A push line is its own row so its racers overlap without changing the normal gap
			# between a chooser's other targets.
			var line := row.get_node_or_null("PushLine") as HBoxContainer
			if line == null:
				line = HBoxContainer.new()
				line.name = "PushLine"
				line.add_theme_constant_override("separation",
					-int(roundf(MiddleRacePlayerPanel.TARGET_ICON * QUEUE_OVERLAP)))
				row.add_child(line)
			parent = line
	# The box sits in a plain Control (not directly in the container) so the entrance can offset
	# it: a container would reset the position of its children on every layout pass.
	var entry := Control.new()
	# Earlier in a push line draws in front of later ones. Relative to the group's own z.
	if waiting >= 0:
		entry.z_index = QUEUE_PUSH_Z - waiting
	parent.add_child(entry)
	var box := VBoxContainer.new()
	entry.add_child(box)
	var panel := PanelScene.instantiate() as MiddleRacePlayerPanel
	panel.seat = seat
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(panel)
	panel.card_chosen.connect(_choose_player_card)
	_show_player(panel, seat, _hand_selectable)
	# Queue entries never show their player's cards; the hand stays on the real panel.
	panel.set_hand_visible(false)
	panel.set_presentation(true, _is_active(seat), _race.is_silenced(seat), is_target)
	if is_target:
		# Entries are top-aligned and the whole target panel is smaller, so a spacer of the
		# difference (less the box's own gap) puts its portrait's bottom level with the
		# full-size portraits.
		var spacer := Control.new()
		spacer.custom_minimum_size.y = panel.icon_bottom_offset(false) - panel.icon_bottom_offset(true) \
			- box.get_theme_constant("separation")
		box.add_child(spacer)
		box.move_child(spacer, 0)
	# Portraits overlap in the queue, so an ability caption is stacked on short lines to stay
	# narrower than the gap between neighbouring portraits.
	if not is_target:
		caption = caption.replace(" · ", "\n").replace(" → ", "\n→ ")
	var label := _label(caption, 12 if is_target else 15)
	# The caption is already broken into short lines. A wrapping label has no width yet when the
	# entry is measured, so it would wrap every character onto its own line, report a huge height
	# and stretch the whole turn area (pushing the action buttons far down the screen).
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(label)
	if is_target:
		_target_panels[seat] = panel
	else:
		_queue_panels[seat] = panel
	# The entry takes exactly the room the box would have taken as a container child.
	entry.custom_minimum_size = box.get_combined_minimum_size()
	box.size = entry.custom_minimum_size
	var key := "%s:%d" % ["target" if is_target else "ability", seat]
	_current_entries[key] = true
	_entry_boxes[key] = box
	if not _entry_begin.has(key):
		_entry_begin[key] = _now() + _entering_count * QUEUE_STAGGER
		_entering_count += 1
	_play_queue_entrance(entry, box, _entry_begin[key])


## Gap between queue groups. Panels are wider than their portraits (TURN_SLOT.x vs STAGE_ICON),
## so the gap is negative: the next portrait starts QUEUE_OVERLAP of its width behind the end of
## the portrait ahead.
func _queue_separation() -> float:
	return -(TURN_SLOT.x - _icon_step())


func _icon_step() -> float:
	return MiddleRacePlayerPanel.STAGE_ICON * (1.0 - QUEUE_OVERLAP)


## Draws earlier entries in front of later ones and pads groups that end in target portraits so
## the next full-size player sits clear of the last small portrait (QUEUE_GAP_AFTER_TARGET).
func _stack_queue() -> void:
	var groups := _queue.get_children()
	var side_margin := (TURN_SLOT.x - MiddleRacePlayerPanel.STAGE_ICON) / 2.0
	for i in groups.size():
		var group := groups[i] as Control
		group.z_index = (groups.size() - i) * QUEUE_GROUP_Z
		var targets := group.get_node_or_null("Targets")
		if targets == null or i == groups.size() - 1:
			continue
		# A target panel is only as wide as its portrait, with no side margin like a full panel.
		# Pad the group's end so the next (full-size) portrait starts a normal gap past the last
		# target instead of hiding behind it.
		var pad := -_queue_separation() - side_margin \
			+ QUEUE_GAP_AFTER_TARGET - TARGET_PULL
		var spacer := Control.new()
		spacer.custom_minimum_size.x = maxf(pad, 0.0)
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		group.add_child(spacer)


## Notes where each queued entry is on screen right now, before the queue is rebuilt. Skipped
## while the previous rebuild has not been laid out yet (its boxes are not in place), in which
## case the earlier readings stay in force.
func _remember_entry_positions() -> void:
	if _queue_settled:
		_slide_from.clear()
		for key in _entry_boxes:
			var box := _entry_boxes[key]
			if is_instance_valid(box) and box.is_inside_tree():
				_slide_from[key] = box.global_position.x
	_entry_boxes.clear()
	_queue_settled = false


## Once the rebuilt queue has been laid out, slides every entry that was already queued from
## where it was to where it now belongs (a player moving up the queue). New entries are not
## here: they rise in instead.
func _apply_queue_slides() -> void:
	_queue_settled = true
	for key in _entry_boxes:
		if not _slide_from.has(key):
			continue
		var box := _entry_boxes[key]
		if not is_instance_valid(box) or not box.is_inside_tree():
			continue
		var offset: float = _slide_from[key] - box.global_position.x
		if absf(offset) < 1.0:
			continue
		_apply_slide(offset, box)
		var tween := Motion.tween(box).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_method(_apply_slide.bind(box), offset, 0.0, QUEUE_SLIDE_TIME)
	_slide_from.clear()


## `offset` is how far left (negative) or right (positive) of its real place the box is drawn.
## The tween eases out, so the entry decelerates into position. The entrance only touches y and
## opacity, so a rising and a sliding entry do not interfere.
func _apply_slide(offset: float, box: Control) -> void:
	box.position.x = offset


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Entries that are no longer in the queue lose their entrance time, so a player who is queued
## again later enters again.
func _forget_left_entries() -> void:
	for key in _entry_begin.keys():
		if not _current_entries.has(key):
			_entry_begin.erase(key)


## Rise and fade in a queued player, starting at `begin` (seconds). The box starts lowered and
## transparent; the entry's own size never changes, so nothing else on the stage moves. A redraw
## in the middle of the entrance rebuilds the entry, which picks up where the old one was.
func _play_queue_entrance(entry: Control, box: Control, begin: float) -> void:
	var now := _now()
	var progress := clampf((now - begin) / QUEUE_RISE_TIME, 0.0, 1.0)
	if progress >= 1.0:
		return
	_apply_entrance(progress, box)
	var tween := Motion.tween(entry)
	if begin > now:
		tween.tween_interval(begin - now)
	tween.tween_method(_apply_entrance.bind(box), progress, 1.0, QUEUE_RISE_TIME * (1.0 - progress))


func _apply_entrance(progress: float, box: Control) -> void:
	var eased := 1.0 - pow(1.0 - progress, 3.0)
	box.position.y = QUEUE_RISE * (1.0 - eased)
	box.modulate.a = eased


func _setup_queue_fade() -> void:
	var shader := Shader.new()
	shader.code = QUEUE_FADE_SHADER
	_queue_fade = ShaderMaterial.new()
	_queue_fade.shader = shader
	$Page/Layout/Stage/QueueScroll.material = _queue_fade
	_share_queue_fade(_queue)
	_queue.use_parent_material = true


## A material only reaches a node that asks for its parent's, all the way down, so every node
## the queue builds is pointed at the scroll's fade.
func _share_queue_fade(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasItem:
			(child as CanvasItem).use_parent_material = true
		_share_queue_fade(child)


## Anything past the board's right edge fades out. Measured in canvas coordinates, like the
## shader's own positions, so it holds at any window size.
func _update_queue_fade() -> void:
	if _queue_fade == null or _track == null:
		return
	var edge := _track.get_global_rect().end.x - QUEUE_FADE_INSET
	_queue_fade.set_shader_parameter("fade_start", edge)
	_queue_fade.set_shader_parameter("fade_end", edge + QUEUE_FADE_WIDTH)


func _queue_portrait_update() -> void:
	if _portraits_queued:
		return
	_portraits_queued = true
	_update_portraits.call_deferred()


func _update_portraits() -> void:
	_portraits_queued = false
	_update_queue_fade()
	if _race == null:
		return
	for seat in _panels:
		var panel := _panels[seat]
		var large := _stage_slots.has(seat)
		var was_large := panel.promoted
		var old_icon_size := panel.icon_size
		var marker := _stage_slots[seat] if large else _roster_slots[seat]
		panel.set_presentation(large, _is_active(seat), _race.is_silenced(seat))
		var target: Vector2 = marker.global_position - global_position
		var roster_width := MiddleRacePlayerPanel.ROSTER_WIDTH
		if not large:
			# A hand wider than the roster column (e.g. five cards) makes the panel grow to its
			# minimum width; centre that real width on the slot so it spreads evenly to both
			# sides instead of pushing into the neighbour on the right.
			roster_width = maxf(roster_width, panel.get_combined_minimum_size().x)
			target.x += (marker.size.x - roster_width) / 2.0
		panel.size = TURN_SLOT if large else Vector2(roster_width, ROSTER_HEIGHT - 2.0)
		if not _placed_panels.has(seat):
			# First placement: snap into the slot instead of gliding in from the origin.
			_placed_panels[seat] = true
			panel.snap_to(target)
			continue
		if old_icon_size != panel.icon_size:
			panel.scale = Vector2.ONE * old_icon_size / panel.icon_size
		panel.glide_to(target)


func _action_text(command: Dictionary) -> String:
	match command["type"]:
		"move":
			return "%d  %s" % [command["card"], "→" if command["direction"] > 0 else "←"]
		"gravity":
			return "Pull %s · discard %d" % [_race.racer_name(command["target"]), command["card"]]
		"silence":
			if command.get("skip", false):
				return "Skip"
			return "Silence %s" % _race.racer_name(command["target"])
	if command.get("skip", false):
		return "Skip"
	if command.get("use", false):
		return "Pull them in"
	if command.has("target"):
		return _race.racer_name(command["target"])
	if command.has("direction"):
		return "Forward" if command["direction"] > 0 else "Back"
	if command.has("card"):
		return "Keep %d" % command["card"]
	return "Skip"


## Lays out the role-select squares: every role, with the ones already drafted greyed out.
func _draw_draft(can_act: bool) -> void:
	var open: Dictionary[int, Dictionary] = {}
	for command in _race.available_actions():
		if command["type"] == "draft":
			open[command["role"]] = command
	_role_squares.clear()
	var rows: Array[HBoxContainer] = []
	for index in 2:
		var grid_row := HBoxContainer.new()
		grid_row.alignment = BoxContainer.ALIGNMENT_CENTER
		grid_row.add_theme_constant_override("separation", DRAFT_GAP)
		grid_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_draft_row.add_child(grid_row)
		rows.append(grid_row)
	for slot in DRAFT_SLOTS:
		var square := MiddleRaceRoleSquare.new()
		rows[0 if slot < DRAFT_TOP_ROW else 1].add_child(square)
		if slot >= Roles.NAMES.size():
			square.setup_placeholder()
			continue
		var is_open := open.has(slot)
		square.setup(slot, Roles.NAMES[slot], _tokens[slot], not is_open, can_act)
		if is_open:
			square.pressed.connect(_send.bind(open[slot]))
		_role_squares[slot] = square


func _add_action(command: Dictionary) -> void:
	var button := Button.new()
	button.text = _action_text(command)
	button.custom_minimum_size = Vector2(76, 36)
	button.add_theme_color_override("font_color", GOLD)
	button.pressed.connect(_send.bind(command))
	_buttons.add_child(button)


func _send(command: Dictionary) -> void:
	if not _busy:
		_controller.submit(command)
