class_name TurnClock
extends Node
## The turn timer of a game screen, the same for every turn-based game (the option is
## SettingsSchema.add_turn_timer). One line sets it up:
##
##     clock = TurnClock.attach(self, func() -> bool: return not _busy)   # in _ready()
##     clock.bind(controller)                                             # in bind()
##     clock.reset()                                                      # when the state is replaced
##
## From then on it looks after itself, every frame:
##   * it asks the rules which decision is being waited for (GameLogic.turn_clock_serial()) and how long a decision
##     may take (GameLogic.turn_seconds());
##   * a new decision gets a fresh clock (GameTimer), drawn as a line along the bottom of the screen (TurnTimerBar),
##     but only once the screen is `settled` (the last move has finished playing), so nobody loses time to an
##     animation. The same decision keeps its clock through anything the screen plays meanwhile;
##   * when the time runs out, the device that keeps the clock (the host, or the shared device; never a guest, a
##     spectator or a replay) sends {"type": "timeout", "serial": n}. What a timeout does is the game's rule;
##   * when the rules answer with an EV_TIMED_OUT event, a short "Time's up" notice says who ran out and what
##     happened instead (`show_notices`; a game with a presentation of its own turns it off).
## The rules never see time pass, so every peer agrees: only the host's clock ends a decision.

## How long the "Time's up" notice stays up (seconds, at Motion's tempo).
const NOTICE_TIME := 2.2
const NOTICE_FADE := 0.25
## Where the notice sits: this far down the screen.
const NOTICE_HEIGHT := 0.18

## The clock of the decision being waited for.
var timer: GameTimer
## The line along the bottom of the screen that draws it.
var bar: TurnTimerBar
## The decision `timer` is counting for (GameLogic.turn_clock_serial()), -1 when it isn't counting.
var serial: int = -1
## Show the "Time's up" notice when a decision times out.
var show_notices: bool = true
## Optional: returns more fields for the timeout command (a shared device's Heavy 13 names the one player picking).
var extra: Callable
## The notice, over the middle of the screen (hidden when there is nothing to say).
var notice: PanelContainer
var notice_label: Label

var _controller: GameController
var _settled: Callable
var _notice_tween: Tween


## Adds a turn clock to `screen` (a full-screen game screen). `settled` returns true when the screen has finished
## playing the last move (no argument: always settled).
static func attach(screen: Control, settled: Callable = Callable()) -> TurnClock:
	var clock := TurnClock.new()
	clock.name = "TurnClock"
	clock._settled = settled
	screen.add_child(clock)
	clock.bar = TurnTimerBar.new()
	clock.bar.name = "TurnTimerBar"
	screen.add_child(clock.bar)
	clock._build_notice(screen)
	return clock


func _init() -> void:
	timer = GameTimer.new()
	timer.name = "Timer"
	add_child(timer)
	timer.expired.connect(_on_expired)


## The match this clock counts for. Its events bring the "Time's up" notices.
func bind(controller: GameController) -> void:
	if _controller != null and _controller.events_received.is_connected(_on_events):
		_controller.events_received.disconnect(_on_events)
	_controller = controller
	if _controller != null:
		_controller.events_received.connect(_on_events)
	reset()


## Forget the decision being counted: the state was replaced (a resync, a replay seek), so whatever is being waited
## for now gets a fresh clock.
func reset() -> void:
	timer.stop()
	serial = -1
	if bar != null:
		bar.track(null)


func _process(_delta: float) -> void:
	sync()


## Starts, keeps or stops the clock to match the rules (run every frame; callable any time).
func sync() -> void:
	var logic := _logic()
	var seconds := logic.turn_seconds() if logic != null else 0
	var now := logic.turn_clock_serial() if logic != null else -1
	if seconds <= 0 or now < 0 or _is_replay():
		if serial != -1 or timer.is_running():
			reset()
		return
	if now != serial:
		if not is_settled():   # the last move is still being played: the new decision's time starts once it has landed
			timer.stop()
			bar.track(null)
			return
		serial = now
		timer.start(seconds)
	bar.track(timer)


## True when the screen has finished playing the last move.
func is_settled() -> bool:
	return not _settled.is_valid() or bool(_settled.call())


## Does this device keep the clock (send the timeouts)? The host's seat, or the shared device (hot-seat, solo
## against bots); never a guest, a spectator or a replay.
func keeps_clock() -> bool:
	return _controller != null and not _controller.is_spectator() and not _is_replay() \
			and (_controller.local_player_id == -1 or _controller.local_player_id == 0)


func _on_expired() -> void:
	var logic := _logic()
	if logic == null or not keeps_clock() or logic.turn_seconds() <= 0:
		return
	if serial >= 0 and serial == logic.turn_clock_serial():
		var command := {"type": GameLogic.TIMEOUT, "serial": serial}
		if extra.is_valid():
			command.merge(extra.call())
		_controller.submit(command)


func _logic() -> GameLogic:
	return _controller.logic if _controller != null else null


func _is_replay() -> bool:
	return _controller is ReplayController


# --- The "Time's up" notice ------------------------------------------------------------------------------------------

func _on_events(events: Array) -> void:
	if not show_notices:
		return
	for event in events:
		if event is Dictionary and StringName(event.get("type", "")) == GameLogic.EV_TIMED_OUT:
			show_notice(notice_text(event))


## What the notice says for an EV_TIMED_OUT event: "Time's up for Player 3! <note>" ("Time's up! <note>" when it
## is this device's own player).
func notice_text(event: Dictionary) -> String:
	var seats: Array = event.get("player_ids", [])
	if seats.is_empty() and event.has("player_id"):
		seats = [event["player_id"]]
	var names: Array[String] = []
	var mine := false
	for seat in seats:
		if _controller != null and int(seat) == _controller.local_player_id and _controller.local_player_id >= 0:
			mine = true
		names.append(PlayerInfo.display_name(int(seat)))
	var who := "Time's up!"
	if not mine and names.size() == 1:
		who = "Time's up for %s!" % names[0]
	elif not mine and names.size() > 1:
		who = "Time's up for %s and %s!" % [", ".join(names.slice(0, names.size() - 1)), names[-1]]
	var note := String(event.get("note", ""))
	return who if note == "" else "%s %s" % [who, note]


func show_notice(text: String) -> void:
	if notice == null:
		return
	notice_label.text = text
	notice.visible = true
	_place_notice()
	notice.modulate.a = 1.0
	Motion.stop(_notice_tween)
	_notice_tween = Motion.tween(notice)
	_notice_tween.tween_interval(NOTICE_TIME)
	_notice_tween.tween_property(notice, "modulate:a", 0.0, NOTICE_FADE)
	_notice_tween.tween_callback(func() -> void: notice.visible = false)


func _build_notice(screen: Control) -> void:
	notice = PanelContainer.new()
	notice.name = "TimesUpNotice"
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice.z_index = 95
	notice.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.9)
	style.border_color = TurnTimerBar.COLOR_LOW
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	notice.add_theme_stylebox_override("panel", style)
	notice_label = Label.new()
	notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice_label.add_theme_color_override("font_color", Color.WHITE)
	notice_label.add_theme_font_size_override("font_size", 22)
	notice.add_child(notice_label)
	screen.add_child(notice)
	screen.resized.connect(_place_notice)


## Centred across the screen, a fifth of the way down (placed by hand: the screen may have no size yet when the
## notice is built, and the text changes its width).
func _place_notice() -> void:
	var screen := notice.get_parent() as Control
	if screen == null:
		return
	notice.size = notice.get_combined_minimum_size()
	notice.position = Vector2((screen.size.x - notice.size.x) * 0.5, screen.size.y * NOTICE_HEIGHT)
