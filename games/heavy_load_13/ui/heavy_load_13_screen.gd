class_name HeavyLoad13Screen
extends GameScreenBase
## Page composition, input handling and event playback. The page layout lives in
## game_screen.tscn: the left two thirds hold the three scales with the player list under them,
## the right third (the action bar) is the player whose turn it is, with their pick controls
## (while picking) or their cube and Pass (while placing) under their icon. The scales, roster
## panels and action bar are scene components that show what they are given and emit intent. Pattern as everywhere:
##   click -> component signal -> controller.submit(command); events -> redraw from the
##   rules' state. The screen never changes the rules itself.
##
## Secrets: while picking, only the viewing player's own pick may be shown. Online that is
## local_player_id; on one shared device a "pass the device" cover hides everything between
## players' picks. Once everyone has locked in, all picks are public. That decision is made here
## (`_pick_visible`); the components just draw what they are told.

## Seconds between the last cube being placed (and any collapse finishing) and the round summary (or, after
## the last round, the final results on the same summary screen) sliding in.
const SUMMARY_DELAY := 1.0

## A collapse plays out in beats: a short pause, the scale flushes red, a pause (COLLAPSE_BEAT) and then
## the taken cubes leave one after another (TAKEN_STAGGER apart), each flying to its owner's score.
const COLLAPSE_LEAD := 0.1
const COLLAPSE_BEAT := 0.35
const TAKEN_STAGGER := 0.08
## How tall a taken cube is when it reaches the score (it shrinks on the way).
const PENALTY_CUBE_HEIGHT := 20.0

const LOOT_PARTS: Array[String] = ["cube", "coin"]

## Emitted when every cube animation (placing, collapsing) has finished and the table is usable again.
signal cube_animations_finished

const PanelScene: PackedScene = preload("res://games/heavy_load_13/scenes/player_panel.tscn")
enum Cover { NONE, PASS }

## The header row's height when there is no round visual over it.
const HEADER_HEIGHT: float = 34.0

var controller: GameController
var game: HeavyLoad13Game
var local_player_id: int = -1

@onready var background: TextureRect = %Background
@onready var page: Control = %Page
@onready var layout: VBoxContainer = %Layout
## The top row: the Menu button, beside the round visual (which GameScreenBase places over it). The status line
## (round_label) floats just under the round visual (see _resize_page).
@onready var header: HBoxContainer = %Header
@onready var round_label: Label = %RoundLabel
@onready var menu_button: Button = %MenuButton
@onready var left_column: VBoxContainer = %LeftColumn
@onready var right_column: VBoxContainer = %RightColumn
@onready var roster_scroll: ScrollContainer = %RosterScroll
## The shared PlayerStrip, with Heavy 13's own seats (HeavyLoadPlayerPanel), always in turn order.
@onready var roster: PlayerStrip = %Roster
@onready var action_bar: HeavyLoadActionBar = %ActionBar
@onready var round_overlay: RoundOverlay = %RoundOverlay
@onready var fly_layer: Control = %FlyLayer
@onready var scale_views: Dictionary = {
	"red": %RedScale, "blue": %BlueScale, "green": %GreenScale,
}

var panels: Array[HeavyLoadPlayerPanel] = []

var _cover: Cover = Cover.NONE
var _cover_for: int = -1
var _hotseat_ready: int = -1
var _card: int = -1
var _coin: String = ""
var _awaiting: bool = false
var _flash: Array[String] = []
var _instant_roster: bool = false   # skip the fade animation (first draw, replaced state)
var _summary_up: bool = false   # the round summary (or the final results) is showing (or sliding in)
var _summary_timer: Timer
var _turn_seat: int = -1   # whose icon is in the turn column (or flying there); -1 for nobody
var _rank_kinds: Array = []   # per seat: the rank emblem from the last round summary (RankBadge.Kind)
var _flyers: Dictionary = {}   # seat -> FlyingIcon: an icon that is in the air
var _loot_seat: int = -1   # whose cube and coin are in the turn column (or flying there); -1 for nobody
var _loot_flyers: Dictionary = {}   # "seat_part" -> HeavyLoadFlyingLoot: a cube or coin in the air
var _anim_depth: int = 0   # how many placing / collapsing sequences are playing; the table is locked while > 0
var _anim_gen: int = 0   # bumped when the state is replaced: sequences from before it stop quietly
var _cube_flyers: Array[HeavyLoadFlyingLoot] = []   # cubes in the air between a seat, a scale and a score box
var _held_models: Dictionary = {}   # colour -> HeavyLoadScale: the stack as it was before a collapse, until it plays
var _pending_penalty: Dictionary = {}   # seat -> penalty points whose cubes are still on their way


## The turn timer (option): the shared clock, the line along the bottom and the "Time's up" notice.
var turn_clock: TurnClock


func _ready() -> void:
	menu_button.pressed.connect(request_pause.emit)
	action_bar.card_chosen.connect(_on_card_chosen)
	action_bar.coin_chosen.connect(_on_coin_chosen)
	action_bar.lock_requested.connect(_on_lock_pressed)
	for color in scale_views:
		scale_views[color].chosen.connect(_on_place_pressed)
	action_bar.pass_requested.connect(_on_pass_pressed)
	_summary_timer = Timer.new()
	_summary_timer.one_shot = true
	_summary_timer.timeout.connect(_show_summary)
	add_child(_summary_timer)
	round_overlay.continue_requested.connect(_on_overlay_continue)
	resized.connect(_resize_page)
	round_tracker_changed.connect(_resize_page)   # the header row is as tall as the round visual
	_resize_page()
	turn_clock = TurnClock.attach(self, func() -> bool: return not is_animating())
	# On a shared device the players pick one after another: a timeout is for the one picking now, not the ones
	# still waiting for the device.
	turn_clock.extra = func() -> Dictionary:
		if local_player_id == -1 and game != null and game.phase == HeavyLoad13Game.Phase.PICKING and _next_unlocked() >= 0:
			return {"player": _next_unlocked()}
		return {}


## Keeps the page inside the gold frame of the background; the containers do the rest.
func _resize_page() -> void:
	if background == null or background.texture == null:
		return
	var bounds := FrameLayout.inner_rect(size, 15)
	page.position = bounds.position
	page.size = bounds.size
	layout.position = Vector2.ZERO
	layout.size = bounds.size
	# The round visual stands across the top centre and the header row is as tall as it. The status line floats
	# just under it, across the same middle half: the scales stand low and the turn column is to the right of it,
	# so it needs no row of its own (the turn column could not give one up).
	header.custom_minimum_size.y = maxf(HEADER_HEIGHT, round_tracker_bottom() - bounds.position.y)
	var tracker := screen_round_tracker()
	var line_height := round_label.get_combined_minimum_size().y
	if tracker != null and tracker.visible:
		round_label.position = Vector2(tracker.position.x, round_tracker_bottom())
		round_label.size = Vector2(tracker.size.x, line_height)
	else:
		round_label.position = Vector2(bounds.position.x, bounds.position.y)
		round_label.size = Vector2(bounds.size.x, maxf(HEADER_HEIGHT, line_height))


func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as HeavyLoad13Game
	turn_clock.bind(controller)
	local_player_id = controller.local_player_id
	background.texture = controller.look.background()
	_resize_page()
	var icons: Array = []
	for seat in game.player_count:
		icons.append(controller.look.icon(seat))
	roster.setup(icons, game, PanelScene)   # follows HeavyLoad13Game.play_order
	panels.assign(roster.seats)
	for panel in panels:
		panel.show_player(panel.seat, _player_name(panel.seat), controller.look.icon(panel.seat))
	controller.events_received.connect(_on_events)
	controller.state_replaced.connect(_on_state_replaced)
	_instant_roster = true
	_refresh()
	_instant_roster = false


# --- Input --------------------------------------------------------------------------------

func _on_card_chosen(number: int) -> void:
	_card = number
	_refresh()


func _on_coin_chosen(kind: String) -> void:
	_coin = kind
	_refresh()


func _on_lock_pressed() -> void:
	var player := _picker_id()
	if player < 0 or _card < 0 or _coin == "":
		return
	var command := {"type": "pick", "player": player, "card": _card, "coin": _coin}
	_card = -1
	_coin = ""
	_hotseat_ready = -1
	_awaiting = local_player_id >= 0
	controller.submit(command)
	if _awaiting:
		_refresh()


func _on_place_pressed(color: String) -> void:
	var actor := game.current_actor()
	if actor >= 0 and _is_my_turn(actor) and not is_animating():
		controller.submit({"type": "place", "player": actor, "scale": color})


func _on_pass_pressed() -> void:
	var actor := game.current_actor()
	if actor >= 0 and not is_animating():
		controller.submit({"type": "pass", "player": actor})


func _on_overlay_continue() -> void:
	var finished := _cover
	_cover = Cover.NONE
	round_overlay.dismiss()
	if finished == Cover.PASS:
		_hotseat_ready = _cover_for
		_refresh()


# --- Events -------------------------------------------------------------------------------

func _on_events(events: Array) -> void:
	_awaiting = false
	for event in events:
		_log_event(event)
	# Every cube placed in these events flies in from the turn column; a collapse plays after it lands.
	# What each flight needs from the screen as it is now is taken before the redraw changes it.
	var plays := _plan_plays(events)
	for play in plays:
		_hold_play(play)
	_refresh()
	_flash.clear()   # the scales flash as part of the collapse, when the taken cubes are about to leave
	if plays.is_empty():
		_finish_events(events)
		return
	var generation := _anim_gen
	_anim_depth += 1
	for play in plays:
		await _play_place(play, generation)
		if generation != _anim_gen:
			return   # the state was replaced meanwhile: everything has been tidied already
	_end_animation()
	_finish_events(events)


## After the events (and the animation they started): a finished round brings the summary, and the
## finished match brings the final results (the same summary screen).
func _finish_events(events: Array) -> void:
	if _round_ended(events) and game.phase in [HeavyLoad13Game.Phase.ROUND_OVER, HeavyLoad13Game.Phase.MATCH_OVER]:
		_summary_timer.start(SUMMARY_DELAY)   # let the finished table be seen, then the summary


## True when these events finish a round (after the last round the phase is MATCH_OVER, not ROUND_OVER).
func _round_ended(events: Array) -> bool:
	for event in events:
		if StringName(event["type"]) == HeavyLoad13Game.EV_ROUND_ENDED:
			return true
	return false


func _show_summary() -> void:
	if game == null or _summary_up:
		return
	match game.phase:
		HeavyLoad13Game.Phase.ROUND_OVER:
			_summary_up = true
			request_round_summary.emit(_summary_entries(), game.round_number)
		HeavyLoad13Game.Phase.MATCH_OVER:
			_summary_up = true
			request_match_results.emit(_summary_entries(), _results_title())


## The title of the final results: who won (or who tied).
func _results_title() -> String:
	var winners: Array = game.winner_ids
	if winners.size() == 1:
		return "You win!" if winners[0] == local_player_id else "%s wins!" % PlayerInfo.display_name(winners[0])
	if winners.size() <= 3:
		var names: Array = winners.map(func(id): return PlayerInfo.display_name(id))
		return "Tie: " + " and ".join(names)
	return "%d-way tie" % winners.size()


## Every player's icon, score and score before this round, in seat order, for the round summary.
## The previous score is the current one plus the cubes the player took in the round just finished.
## "recency" / "previous_recency" say when each player last received penalty points (now, and before
## this round); the summary ranks tied scores by it, the most recent penalty ranking lower.
## "fewer_on_top" asks for 7 players as 3 on top and 4 below.
func _summary_entries() -> Array:
	var taken: Array = []
	taken.resize(game.player_count)
	taken.fill(0)
	if not game.history.is_empty():
		for play in game.history.back()["plays"]:
			taken[int(play["player"])] += int(play["taken"])
	var recency := game.penalty_stamps()
	var previous_recency := game.penalty_stamps(game.round_number - 1)
	var entries: Array = []
	for seat in game.player_count:
		var score: int = game.players[seat].score
		entries.append({
			"icon": controller.look.icon(seat), "score": score, "previous_score": score + taken[seat],
			"recency": recency[seat], "previous_recency": previous_recency[seat], "fewer_on_top": true,
			"rank_badges": true,
		})
	return entries


## The rank emblems from the summary: the roster wears them (GameScreenBase), and so do the turn portrait and any
## flying copy, which stand in for a roster seat whose portrait is lifted away.
func show_rank_badges(kinds: Array) -> void:
	super(kinds)
	_rank_kinds = kinds.duplicate()
	_refresh_turn_tags()


func _rank_of(seat: int) -> int:
	return int(_rank_kinds[seat]) if seat >= 0 and seat < _rank_kinds.size() else RankBadge.Kind.NONE


## The round visual: 14 rounds, in two sets of seven.
func round_track() -> Vector2i:
	if game == null:
		return Vector2i.ZERO
	return Vector2i(game.round_number, HeavyLoad13Game.TOTAL_ROUNDS)


## The player clicked through the summary: start the next round (only the host does this online).
func round_summary_closed() -> void:
	_summary_up = false
	# Online, only the host (Player 1) starts the next round; the others just follow it.
	if game.phase == HeavyLoad13Game.Phase.ROUND_OVER and controller.may_continue_summary():
		controller.submit({"type": "next_round"})


func _on_state_replaced() -> void:
	turn_clock.reset()   # a fresh state: whoever is up gets a fresh clock
	_awaiting = false
	_summary_timer.stop()
	_cancel_cube_animations()
	_instant_roster = true
	_refresh()
	_instant_roster = false
	if game.phase == HeavyLoad13Game.Phase.MATCH_OVER:   # joined (or resynced) after the end: show the results
		_summary_timer.start(SUMMARY_DELAY)


func _log_event(event: Dictionary) -> void:
	match StringName(event["type"]):
		HeavyLoad13Game.EV_ROUND_STARTED:
			_card = -1
			_coin = ""
			_hotseat_ready = -1
			var line := "Round %d. %s holds the starting token." % [int(event["round_number"]), _player_name(int(event["token"]))]
			if bool(event["new_set"]):
				line += " Everyone gets a fresh set of cards and coins!"
			_log(line)
		HeavyLoad13Game.EV_REVEALED:
			var names: Array = []
			for player in event["order"]:
				names.append(PlayerInfo.display_name(int(player)))
			_log("Revealed! Order: " + ", ".join(names))
		HeavyLoad13Game.EV_PASSED:
			_log("%s passes and will place later." % _player_name(int(event["player_id"])))
		HeavyLoad13Game.EV_PLACED:
			_log("%s puts a %d on %s (now %d)." % [_player_name(int(event["player_id"])), int(event["weight"]), String(event["scale"]).to_upper(), int(event["total"])])
		HeavyLoad13Game.EV_COLLAPSED:
			var count: int = event["taken"].size()
			_flash.append(String(event["scale"]))
			_log("%s hits %d+! %s takes %d cube%s: -%d." % [String(event["scale"]).to_upper(), HeavyLoad13Game.LIMIT, _player_name(int(event["player_id"])), count, "" if count == 1 else "s", count])
		HeavyLoad13Game.EV_ROUND_ENDED:
			_log("Round %d complete." % int(event["round_number"]))


func _log(line: String) -> void:
	pass   # no on-screen event text; the table itself shows what happened


# --- Drawing from the rules' state --------------------------------------------------------

func _player_name(player: int) -> String:
	var text := PlayerInfo.display_name(player)
	return text + " (you)" if local_player_id == player else text


func _next_unlocked() -> int:
	for seat in game.player_count:
		if not game.players[seat].locked:
			return seat
	return -1


## Whose pick row is on screen right now, or -1.
func _picker_id() -> int:
	if game.phase != HeavyLoad13Game.Phase.PICKING or _awaiting or _watching():
		return -1   # a spectator has no pick controls
	if local_player_id >= 0:
		return -1 if game.players[local_player_id].locked else local_player_id
	return _next_unlocked()


## A live spectator or a replay: sees every pick, takes no turns.
func _watching() -> bool:
	return local_player_id == GameController.SPECTATOR_ID


## May this copy of the game show player `player`'s pick? Never while picking, except your own
## (and a spectator sees them all).
func _pick_visible(player: int) -> bool:
	return game.phase != HeavyLoad13Game.Phase.PICKING \
		or _watching() \
		or (local_player_id == player and not game.players[player].pick.is_empty())


func _refresh() -> void:
	if game == null:
		return
	round_label.text = "Starting token: %s" % _player_name(game.token)   # the round is on the round visual
	refresh_round_tracker()
	_refresh_scales()
	_refresh_roster()
	_refresh_cover()
	_refresh_actions()


## Is it the local player's turn to place (always, on a shared device)?
func _is_my_turn(actor: int) -> bool:
	return actor >= 0 and (local_player_id == -1 or local_player_id == actor)


func _refresh_scales() -> void:
	var actor := game.current_actor()
	var usable: Array[String] = []
	if _is_my_turn(actor) and not is_animating():
		usable = game.legal_scales(actor)
	for color in HeavyLoad13Game.SCALES:
		var model: HeavyLoadScale = _held_models.get(color, game.scale_models[color])
		scale_views[color].show_scale(model, HeavyLoad13Game.LIMIT, usable.has(color))


func _refresh_roster() -> void:
	var actor := game.current_actor()
	roster.refresh_order(not _instant_roster)
	var placing := game.phase == HeavyLoad13Game.Phase.PLACING
	# Whose turn it is: the placer, or whoever's pick controls are up. Everyone else is dimmed
	# (like Middle Race). Nobody is dimmed when no one is on turn (between rounds, waiting).
	var on_turn := -1
	if placing:
		on_turn = actor
	elif game.phase == HeavyLoad13Game.Phase.PICKING:
		on_turn = _picker_id()
	for seat in game.player_count:
		var player := game.players[seat]
		var shown := _pick_visible(seat)
		var cube := HeavyLoadPlayerPanel.NO_CUBE
		var coin := player.coin() if shown else ""
		var status := ""
		var dim := false
		if shown and not player.pick.is_empty():
			cube = player.card()
		match game.phase:
			HeavyLoad13Game.Phase.PICKING:
				if player.locked:
					status = "Locked in"
					if not shown:
						cube = HeavyLoadPlayerPanel.HIDDEN_CUBE   # a face-down cube and a black chip: locked, but secret
						coin = HeavyLoadPlayerPanel.HIDDEN_COIN
				else:
					status = "Choosing..."
			HeavyLoad13Game.Phase.PLACING:
				if seat == actor:
					status = "Now"
				elif game.passed.has(seat):
					status = "Passed"
				elif game.queue.has(seat):
					status = "#%d" % (game.queue.find(seat) + 1)
				else:
					status = "Placed"
					cube = HeavyLoadPlayerPanel.NO_CUBE   # the cube is on its scale now
			_:
				status = "Played"
				dim = true
		panels[seat].show_status(_shown_score(seat), status, cube, coin, seat == game.token, seat == actor, dim)
	roster.set_active_seat(on_turn, not _instant_roster)


func _refresh_cover() -> void:
	# No "pass the device" cover: the next player's pick controls appear immediately.
	# Other players' picks stay hidden by _pick_visible while picking.
	if _cover == Cover.PASS:
		_cover = Cover.NONE
		round_overlay.dismiss()


func _refresh_actions() -> void:
	var picker := _picker_id()
	var actor := game.current_actor()
	var my_turn := _is_my_turn(actor)
	action_bar.show_rows(picker >= 0, my_turn, false)   # no Next round button: the summary carries on by itself
	action_bar.place_panel.pass_button.disabled = is_animating()
	var on_turn := -1   # whose icon heads the turn column
	match game.phase:
		HeavyLoad13Game.Phase.PICKING:
			on_turn = picker
			if picker >= 0:
				_forget_unavailable_choice(game.players[picker])
				action_bar.pick_panel.show_choices(game.players[picker], _card, _coin)
		HeavyLoad13Game.Phase.PLACING:
			on_turn = actor
			if my_turn:
				action_bar.place_panel.show_options(game, actor)
	_move_turn_icon(on_turn)
	_refresh_turn_tags()
	# While placing, the player's cube and coin come up to the turn column with them.
	var placed_phase := game.phase == HeavyLoad13Game.Phase.PLACING or game.phase == HeavyLoad13Game.Phase.ROUND_OVER
	action_bar.show_loot_slot(placed_phase)
	_move_turn_loot(actor if game.phase == HeavyLoad13Game.Phase.PLACING else -1)


## A choice made earlier may no longer be available (a new set was dealt, or the coin ran out).
func _forget_unavailable_choice(player: HeavyLoadPlayer) -> void:
	if _card >= 0 and not player.has_card(_card):
		_card = -1
	if _coin != "" and not player.has_coin(_coin):
		_coin = ""


# --- The icon on turn: roster <-> turn column ---------------------------------------------
# When a player's turn starts, their icon lifts out of the roster (taking its name, score box
# and token with it) and flies up to the turn column; when the turn ends it flies back. A stand-in
# FlyingIcon in FlyLayer does the flying (it owns the animation, and moves like every other character in
# the project, see Motion), following the live positions of both ends every frame, so it still lands
# in the right place when the roster reorders or the turn column's controls change.

## Called on every redraw with whoever is on turn (-1 for nobody); only does anything on a change.
func _move_turn_icon(on_turn: int) -> void:
	if on_turn == _turn_seat and not _instant_roster:
		return
	var previous := _turn_seat
	_turn_seat = on_turn
	if _instant_roster:   # first draw or replaced state: no flight, just put everything where it belongs
		for seat in _flyers.keys():
			_end_flight(int(seat))
		for panel in panels:
			panel.set_icon_lifted(panel.seat == on_turn)
		if on_turn >= 0:
			action_bar.show_turn(controller.look.icon(on_turn), _player_name(on_turn), _shown_score(on_turn), on_turn == game.token)
			action_bar.turn_tag.set_rank_badge(_rank_of(on_turn))
		else:
			action_bar.show_turn(null)
		return
	if previous >= 0:
		_start_flight(previous, false)
	if on_turn >= 0:
		_start_flight(on_turn, true)


## `to_turn` true flies the seat's icon from the roster to the turn column; false flies it home.
func _start_flight(seat: int, to_turn: bool) -> void:
	var flyer: FlyingIcon = _flyers.get(seat)
	if flyer == null or not flyer.in_the_air():   # (already in the air: carry on from where it is)
		_end_flight(seat)
		flyer = _make_flyer(seat)
	flyer.fly(_icon_spot.bind(seat, not to_turn), _icon_spot.bind(seat, to_turn),
		_take_off.bind(seat, to_turn), _land_flight.bind(seat, to_turn))


func _make_flyer(seat: int) -> FlyingIcon:
	var flyer := FlyingIcon.new()
	flyer.texture = controller.look.icon(seat)
	fly_layer.add_child(flyer)
	var tag := HeavyLoadIconTag.new()   # the name, score and token fly with the portrait
	flyer.add_child(tag)
	_update_tag(tag, seat)
	_flyers[seat] = flyer
	return flyer


## The flight's first step: the real icon steps out and the flying copy takes over.
func _take_off(seat: int, to_turn: bool) -> void:
	if to_turn:
		panels[seat].set_icon_lifted(true)
	else:
		action_bar.hide_turn()


func _land_flight(seat: int, to_turn: bool) -> void:
	_end_flight(seat)
	if to_turn:
		if _turn_seat == seat:
			action_bar.show_turn(controller.look.icon(seat), _player_name(seat), _shown_score(seat), seat == game.token)
			action_bar.turn_tag.set_rank_badge(_rank_of(seat))
	else:
		panels[seat].set_icon_lifted(false)


## Keeps the name, score and token in the turn column and on any flying icon current.
func _refresh_turn_tags() -> void:
	if _turn_seat >= 0:
		action_bar.update_turn_info(_player_name(_turn_seat), _shown_score(_turn_seat), _turn_seat == game.token)
		action_bar.turn_tag.set_rank_badge(_rank_of(_turn_seat))
	for seat in _flyers:
		var flyer: FlyingIcon = _flyers[seat]
		if is_instance_valid(flyer) and flyer.get_child_count() > 0:
			_update_tag(flyer.get_child(0) as HeavyLoadIconTag, int(seat))


func _update_tag(tag: HeavyLoadIconTag, seat: int) -> void:
	tag.set_info(_player_name(seat), _shown_score(seat), seat == game.token)
	tag.set_rank_badge(_rank_of(seat))


func _end_flight(seat: int) -> void:
	if _flyers.has(seat):
		var flyer: FlyingIcon = _flyers[seat]
		_flyers.erase(seat)
		if is_instance_valid(flyer):
			flyer.stop()
			flyer.queue_free()


## Where a seat's icon is drawn: in the turn column (`at_turn`) or in its roster panel.
func _icon_spot(seat: int, at_turn: bool) -> Rect2:
	return _drawn_square(action_bar.turn_icon if at_turn else panels[seat].badge.icon)


## The square a TextureRect's picture occupies on screen, ignoring any pop-scale it has right now.
func _drawn_square(rect_node: Control) -> Rect2:
	var center := rect_node.get_global_transform() * (rect_node.size / 2.0)
	var side := minf(rect_node.size.x, rect_node.size.y)
	return Rect2(center - Vector2(side, side) / 2.0, Vector2(side, side))


# --- The cube and coin on turn: roster <-> turn column ------------------------------------
# Same idea as the icon: while a player places, their cube and coin lift out of the roster and fly
# up to the row under their icon, and fly back when the turn ends. A cube that was placed on a scale
# does not fly back (it is on the scale now); it just leaves the turn column.

func _loot_key(seat: int, part: String) -> String:
	return "%d_%s" % [seat, part]


func _panel_loot(seat: int, part: String) -> Control:
	return panels[seat].cube_view if part == "cube" else panels[seat].coin_view


func _show_turn_loot(seat: int, part: String) -> void:
	if part == "cube":
		action_bar.show_turn_cube(game.players[seat].card())
	else:
		action_bar.show_turn_coin(game.players[seat].coin())


## Called on every redraw with whose cube and coin should be up (-1 for nobody); acts on a change.
func _move_turn_loot(seat: int) -> void:
	if seat == _loot_seat and not _instant_roster:
		return
	var previous := _loot_seat
	_loot_seat = seat
	if _instant_roster:
		for key in _loot_flyers.keys():
			_end_loot_flight(String(key))
		for panel in panels:
			for part in LOOT_PARTS:
				panel.set_loot_lifted(part, panel.seat == seat)
		for part in LOOT_PARTS:
			if seat >= 0:
				_show_turn_loot(seat, part)
			else:
				action_bar.hide_turn_loot(part)
		return
	if previous >= 0:
		_start_loot_flight(previous, false)
	if seat >= 0:
		_start_loot_flight(seat, true)


func _start_loot_flight(seat: int, to_turn: bool) -> void:
	for part in LOOT_PARTS:
		var key := _loot_key(seat, part)
		if not to_turn and not _panel_loot(seat, part).visible:
			_end_loot_flight(key)   # nothing to fly home to (the cube is on a scale)
			action_bar.hide_turn_loot(part)
			panels[seat].set_loot_lifted(part, false)
			continue
		var flyer: HeavyLoadFlyingLoot = _loot_flyers.get(key)
		if flyer == null or not flyer.in_the_air():
			_end_loot_flight(key)
			flyer = HeavyLoadFlyingLoot.new()
			fly_layer.add_child(flyer)
			if part == "cube":
				flyer.show_cube(game.players[seat].card())
			else:
				flyer.show_coin(game.players[seat].coin())
			_loot_flyers[key] = flyer
		flyer.fly(_loot_spot.bind(seat, part, not to_turn), _loot_spot.bind(seat, part, to_turn),
			_loot_take_off.bind(seat, part, to_turn), _loot_land.bind(seat, part, to_turn))


func _loot_take_off(seat: int, part: String, to_turn: bool) -> void:
	if to_turn:
		panels[seat].set_loot_lifted(part, true)
	else:
		action_bar.hide_turn_loot(part)


func _loot_land(seat: int, part: String, to_turn: bool) -> void:
	_end_loot_flight(_loot_key(seat, part))
	if to_turn:
		if _loot_seat == seat:
			_show_turn_loot(seat, part)
	else:
		panels[seat].set_loot_lifted(part, false)


func _end_loot_flight(key: String) -> void:
	if _loot_flyers.has(key):
		var flyer: HeavyLoadFlyingLoot = _loot_flyers[key]
		_loot_flyers.erase(key)
		if is_instance_valid(flyer):
			flyer.stop()
			flyer.queue_free()


## Where a seat's cube or coin is drawn: in the turn column (`at_turn`) or in its roster panel.
func _loot_spot(seat: int, part: String, at_turn: bool) -> Rect2:
	var node: Control
	if at_turn:
		node = action_bar.turn_cube if part == "cube" else action_bar.turn_coin
	else:
		node = _panel_loot(seat, part)
	return Rect2(node.get_global_position(), node.size)


# --- Cubes in the air: placing and collapsing ---------------------------------------------
# A placed cube flies from the turn column to its scale and then drops onto it. If that tips the
# scale to 13 the stack is shown as it was (the scales' own state has already collapsed), the scale
# flushes red, and every taken cube flies to its new owner's score box; each one that arrives turns
# into a penalty point (the number ticks and pops). Meanwhile the table is locked.

## True while a cube is being placed or taken: scales and Pass ignore clicks.
func is_animating() -> bool:
	return _anim_depth > 0


## One entry per cube placed in `events`: {"placed", "start", "collapsed"}. `start` is where that
## player's cube is on screen now (empty when it is not up in the turn column); `collapsed` is the
## collapse event it caused, or {}.
func _plan_plays(events: Array) -> Array:
	var plays: Array = []
	for event in events:
		match StringName(event["type"]):
			HeavyLoad13Game.EV_PLACED:
				plays.append({"placed": event, "start": _cube_start_rect(int(event["player_id"])), "collapsed": {}})
			HeavyLoad13Game.EV_COLLAPSED:
				if not plays.is_empty() and String(plays.back()["placed"]["scale"]) == String(event["scale"]):
					plays.back()["collapsed"] = event
	return plays


## Before the redraw: the placed cube is kept out of sight until it lands, and a collapsing scale keeps
## showing its stack as it was (the placed cube on top) until the taken cubes have left.
func _hold_play(play: Dictionary) -> void:
	var placed: Dictionary = play["placed"]
	var color := String(placed["scale"])
	scale_views[color].hold_cube(int(placed["cube_id"]))
	var collapsed: Dictionary = play["collapsed"]
	if collapsed.is_empty():
		return
	var ghost := HeavyLoadScale.new(color)
	for cube in collapsed["taken"]:
		ghost.add({"id": int(cube["id"]), "weight": int(cube["weight"]), "owner": int(cube["owner"])})
	ghost.add({"id": int(placed["cube_id"]), "weight": int(placed["weight"]), "owner": int(placed["player_id"])})
	_held_models[color] = ghost
	var seat := int(collapsed["player_id"])
	_pending_penalty[seat] = int(_pending_penalty.get(seat, 0)) + collapsed["taken"].size()


## Where a player's cube is drawn in the turn column (or in the air on its way there); empty if nowhere.
func _cube_start_rect(seat: int) -> Rect2:
	var flyer: HeavyLoadFlyingLoot = _loot_flyers.get(_loot_key(seat, "cube"))
	if flyer != null and is_instance_valid(flyer) and flyer.in_the_air():
		return Rect2(flyer.global_position, flyer.size)
	if _loot_seat == seat and action_bar.turn_cube.modulate.a > 0.5:
		return Rect2(action_bar.turn_cube.get_global_position(), action_bar.turn_cube.size)
	return Rect2()


func _play_place(play: Dictionary, generation: int) -> void:
	var placed: Dictionary = play["placed"]
	var color := String(placed["scale"])
	var view: HeavyLoadScaleView = scale_views[color]
	var cube_id := int(placed["cube_id"])
	var start: Rect2 = play["start"]
	if start.has_area() and view.cube_rect(cube_id).has_area():
		var flyer := _new_cube_flyer(int(placed["weight"]))
		flyer.fly(func() -> Rect2: return start, view.landing_rect.bind(cube_id), Callable(), Callable(),
			Motion.TRAVEL_TIME, Motion.TRAVEL_TRANS, Motion.TRAVEL_EASE)
		await flyer.landed
		_free_flyer(flyer)
		if generation != _anim_gen:
			return
	view.land_cube(cube_id)   # it drops the last stretch onto the platform
	await _wait(HeavyLoadCube.DROP_TIME)
	if generation != _anim_gen:
		return
	var collapsed: Dictionary = play["collapsed"]
	if not collapsed.is_empty():
		await _play_collapse(play, generation)


func _play_collapse(play: Dictionary, generation: int) -> void:
	var collapsed: Dictionary = play["collapsed"]
	var color := String(collapsed["scale"])
	var view: HeavyLoadScaleView = scale_views[color]
	var seat := int(collapsed["player_id"])
	await _wait(COLLAPSE_LEAD)
	if generation != _anim_gen:
		return
	view.flash()
	await _wait(COLLAPSE_BEAT)
	if generation != _anim_gen:
		return
	var state := {"in_the_air": 0}
	var leaving: Array = collapsed["taken"].duplicate()
	leaving.reverse()   # the top of the stack goes first, so the rest never hangs in mid-air
	for cube in leaving:
		var cube_id := int(cube["id"])
		var from := view.cube_rect(cube_id)
		if not from.has_area():
			_penalty_landed(seat)   # nothing to fly (not on screen): the point just lands
			continue
		view.hold_cube(cube_id)   # the cube leaves the scale
		var flyer := _new_cube_flyer(int(cube["weight"]), PlayerInfo.color(int(cube["owner"])))
		state["in_the_air"] += 1
		flyer.fly(func() -> Rect2: return from, _penalty_rect.bind(seat), Callable(),
			_taken_cube_landed.bind(flyer, seat, state), Motion.TRAVEL_TIME, Motion.TRAVEL_TRANS, Motion.TRAVEL_EASE)
		await _wait(TAKEN_STAGGER)
		if generation != _anim_gen:
			return
	while state["in_the_air"] > 0:
		await get_tree().process_frame
		if generation != _anim_gen:
			return
	# Only the cube that tipped the scale is left on it: it settles onto the platform at the bottom.
	view.release_all()
	_held_models.erase(color)
	_refresh_scales()
	view.land_cube(int(collapsed["kept_id"]))
	await _wait(HeavyLoadCube.DROP_TIME)


func _taken_cube_landed(flyer: HeavyLoadFlyingLoot, seat: int, state: Dictionary) -> void:
	_free_flyer(flyer)
	state["in_the_air"] -= 1
	_penalty_landed(seat)


## One taken cube reached its owner: it becomes a penalty point (the number moves and pops).
func _penalty_landed(seat: int) -> void:
	_pending_penalty[seat] = maxi(int(_pending_penalty.get(seat, 0)) - 1, 0)
	panels[seat].set_score(_shown_score(seat))
	_refresh_turn_tags()
	panels[seat].pop_score()
	if seat == _turn_seat:
		action_bar.turn_tag.pop_score()
	var flyer: FlyingIcon = _flyers.get(seat)
	if flyer != null and is_instance_valid(flyer) and flyer.get_child_count() > 0:
		(flyer.get_child(0) as HeavyLoadIconTag).pop_score()


## The score a seat shows right now: its real score, but not yet counting the penalty points whose
## cubes are still on their way.
func _shown_score(seat: int) -> int:
	return game.players[seat].score + int(_pending_penalty.get(seat, 0))


## Where a taken cube ends up: a small cube on the seat's score (ScoreStyle), wherever its portrait is now.
func _penalty_rect(seat: int) -> Rect2:
	var icon := _icon_rect_now(seat)
	var cube_size := HeavyLoadCube.size_for_height(PENALTY_CUBE_HEIGHT)
	return Rect2(icon.position + icon.size * ScoreStyle.number_centre() - cube_size / 2.0, cube_size)


## The square a seat's portrait is drawn in now: in the air, in the turn column or in its roster seat.
func _icon_rect_now(seat: int) -> Rect2:
	var flyer: FlyingIcon = _flyers.get(seat)
	if flyer != null and is_instance_valid(flyer) and flyer.in_the_air():
		return Rect2(flyer.global_position, flyer.size)
	if seat == _turn_seat:
		return _drawn_square(action_bar.turn_icon)
	return _drawn_square(panels[seat].badge.icon)


func _new_cube_flyer(weight: int, tint: Color = Color.TRANSPARENT) -> HeavyLoadFlyingLoot:
	var flyer := HeavyLoadFlyingLoot.new()
	fly_layer.add_child(flyer)
	flyer.show_cube(weight, tint)
	_cube_flyers.append(flyer)
	return flyer


func _free_flyer(flyer: HeavyLoadFlyingLoot) -> void:
	_cube_flyers.erase(flyer)
	if is_instance_valid(flyer):
		flyer.stop()
		flyer.queue_free()


## A pause that dies with this screen (unlike a SceneTree timer, nothing resumes after it is gone).
func _wait(seconds: float) -> void:
	await Motion.pause(self, seconds)


func _end_animation() -> void:
	_anim_depth = maxi(_anim_depth - 1, 0)
	if _anim_depth == 0:
		_refresh()   # the scales and Pass work again (and a finished match shows its result)
		cube_animations_finished.emit()


## The state was replaced (a resync): drop every flight and held stack, as if nothing was playing.
func _cancel_cube_animations() -> void:
	_anim_gen += 1
	_anim_depth = 0
	for flyer in _cube_flyers.duplicate():
		_free_flyer(flyer)
	_held_models.clear()
	_pending_penalty.clear()
	for view in scale_views.values():
		view.release_all()
