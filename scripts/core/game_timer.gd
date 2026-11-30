class_name GameTimer
extends Node
## THE game clock: a countdown any game can run for a phase ("5 minutes to buzz in", "20 seconds to answer"). Godot's
## own Timer node only fires once at the end; a game clock also has to be shown counting down, paused and resumed
## (while someone answers), restarted, and fast-forwarded in tests, and the project keeps SceneTree timers out of
## game code (tests/test_motion_presets.gd). Add one to a screen and draw it with a TimerDial:
##
##     var clock := GameTimer.new()
##     add_child(clock)
##     clock.expired.connect(_on_time_up)
##     clock.start(300)            # five minutes
##     clock.pause()  /  clock.resume()  /  clock.stop()
##     dial.track(clock)           # TimerDial draws it
##
## It counts real seconds, not animation time: `Motion.speed_scale` (fast animations, replays) does not touch it.
## `GameTimer.time_scale` does, for tests that don't want to wait five minutes.
##
## A clock is a screen's business, never the rules': the rules can't see time pass. A game whose phases end on a clock
## makes "the time ran out" a command that one peer (the host) sends when its clock expires, so every copy of the game
## and every replay agrees on when the phase ended (see EquationTowerGame's "timeout").

## The whole seconds left changed (also once when the clock starts). `seconds_left` is rounded up: 0 only at the end.
signal ticked(seconds_left: int)
## The clock reached zero. It stops by itself.
signal expired

## Multiplies the speed of every GameTimer. Tests set it high; 1.0 is real time.
static var time_scale: float = 1.0

## Seconds the clock was started with.
var duration: float = 0.0

var _left: float = 0.0
var _running: bool = false
var _paused: bool = false
var _last_whole: int = -1


## Starts (or restarts) the clock at `seconds`, running.
func start(seconds: float) -> void:
	duration = maxf(seconds, 0.0)
	_left = duration
	_running = true
	_paused = false
	_last_whole = -1
	_tick()
	if _left <= 0.0:
		_finish()


## Stops the clock; it keeps showing what was left.
func stop() -> void:
	_running = false
	_paused = false


## Holds the clock where it is (it is still running, just not counting).
func pause() -> void:
	if _running:
		_paused = true


func resume() -> void:
	_paused = false


## True from start() until it expires or is stopped (paused or not).
func is_running() -> bool:
	return _running


func is_paused() -> bool:
	return _running and _paused


## True while it is actually counting down.
func is_counting() -> bool:
	return _running and not _paused


func time_left() -> float:
	return _left


## Seconds left rounded up, as a clock shows them (59.2 -> 60).
func whole_seconds_left() -> int:
	return ceili(_left)


## 1.0 when just started, 0.0 at the end.
func fraction_left() -> float:
	return clampf(_left / duration, 0.0, 1.0) if duration > 0.0 else 0.0


## "4:59", "0:07": how a clock writes `seconds`.
static func format(seconds: float) -> String:
	var whole := maxi(ceili(seconds), 0)
	@warning_ignore("integer_division")
	return "%d:%02d" % [whole / 60, whole % 60]


func _process(delta: float) -> void:
	if not _running or _paused:
		return
	_left = maxf(_left - delta * time_scale, 0.0)
	_tick()
	if _left <= 0.0:
		_finish()


func _tick() -> void:
	var whole := whole_seconds_left()
	if whole != _last_whole:
		_last_whole = whole
		ticked.emit(whole)


func _finish() -> void:
	_running = false
	_paused = false
	expired.emit()
