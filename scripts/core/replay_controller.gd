class_name ReplayController
extends GameController
## Plays a saved match (a MatchRecord) back through the same screen that played it live. To the
## screen it is just another controller: it emits `events_received` for each command and
## `state_replaced` when the position jumps, so no game has any replay code of its own.
##
## The position is the number of commands applied (0 = the match just began). Stepping forward
## applies one command and emits its events, so the screen animates it exactly as the players saw
## it. Anything else (stepping back, seeking, restarting) restores a snapshot, replays silently up
## to the target and emits `state_replaced`, so the screen redraws from the model.
##
## Snapshots are taken every CHECKPOINT_EVERY commands as the replay moves forward, so going back
## re-runs at most that many commands, not the whole match.
##
## Secrets: the rules run with full knowledge (as the host's did), and `local_player_id` is
## SPECTATOR_ID, so a screen draws what a live spectator would see (every number in Black and White,
## every pick in Heavy 13).
##
##     var replay := ReplayController.new()
##     replay.open(MatchHistory.load_record(id))     # false if the record's game isn't installed
##     ... Main installs it like any controller; the ReplayBar drives it ...

## The position changed (by a step, a seek or while playing).
signal position_changed(position: int, total: int)
signal playing_changed(playing: bool)
## A recorded command was refused by the rules (a damaged file, or rules that changed since).
signal problem_found(reason: String)

const CHECKPOINT_EVERY: int = 20
## Seconds between commands while playing, at speed 1.
const STEP_SECONDS: float = 1.6
const SPEEDS: Array[float] = [0.5, 1.0, 2.0, 4.0]

var record: MatchRecord
## Commands applied so far.
var position: int = 0
var playing: bool = false
## The tempo applied to animations and to the pause between commands (see Motion.speed_scale).
var speed: float = 1.0
## Set when a command was refused; playback stops there.
var problem: String = ""

var _checkpoints: Dictionary = {}   # position -> logic.to_dict()
var _run: int = 0                   # bumped to stop a running autoplay loop
var _previous_scale: float = 1.0
var _tempo_taken: bool = false


## Loads `new_record` and starts it at position 0. Returns false if the record's game isn't
## installed (then nothing was started).
func open(new_record: MatchRecord) -> bool:
	var game := GameRegistry.find(StringName(new_record.game_id))
	if game == null:
		return false
	record = new_record
	descriptor = game
	local_player_id = SPECTATOR_ID
	player_count = record.player_count
	match_seed = record.match_seed
	match_id = record.match_id
	look = MatchLook.new(match_seed)
	set_player_profiles([])   # records don't keep the names and animals players picked
	logic = descriptor.create_logic()
	var settings := GameSettings.from_dict(descriptor.settings_schema(), record.settings)
	var events := logic.start_match(settings, match_seed)
	position = 0
	problem = ""
	_checkpoints = {0: logic.to_dict()}
	match_started.emit()
	events_received.emit(events)
	position_changed.emit(position, total())
	return true


func is_online() -> bool:
	return false


## Replays have nothing to wait for: the shell closes each round summary after a moment.
func auto_continue_summary() -> bool:
	return true


## A replay takes no input.
func submit(_command: Dictionary) -> void:
	pass


func total() -> int:
	return record.commands.size() if record != null else 0


func at_end() -> bool:
	return position >= total()


# --- Moving through the match ---------------------------------------------------------------

## Applies the next command and lets the screen animate it. Returns false at the end (or on a problem).
func step_forward() -> bool:
	if record == null or at_end() or problem != "":
		return false
	var events := _apply_next()
	if problem != "":
		return false
	events_received.emit(events)
	position_changed.emit(position, total())
	return true


## One command back: restores the state as it was and redraws.
func step_back() -> void:
	seek(position - 1)


## Jumps to `target` (0 .. total). The screen redraws from the model; no animation plays.
func seek(target: int) -> void:
	if record == null:
		return
	target = clampi(target, 0, total())
	if target == position:
		return
	var was_playing := playing
	_stop_loop()
	problem = ""
	if target < position:
		var start := _nearest_checkpoint(target)
		logic.from_dict((_checkpoints[start] as Dictionary).duplicate(true))
		position = start
	while position < target and problem == "":
		_apply_next()
	state_replaced.emit()
	position_changed.emit(position, total())
	if was_playing and problem == "" and not at_end():
		play()
	else:
		playing_changed.emit(false)


func restart() -> void:
	seek(0)


# --- Playing ------------------------------------------------------------------------------------

func play() -> void:
	if playing or record == null or problem != "":
		return
	if at_end():
		seek(0)
	playing = true
	playing_changed.emit(true)
	_run += 1
	_autoplay(_run)


func pause_playback() -> void:
	if not playing:
		return
	_stop_loop()
	playing_changed.emit(false)


func toggle_playing() -> void:
	if playing:
		pause_playback()
	else:
		play()


## Animations and the gap between commands run at `multiplier` times normal speed.
func set_speed(multiplier: float) -> void:
	speed = clampf(multiplier, 0.25, 8.0)
	_take_tempo()
	Motion.speed_scale = speed


func _autoplay(run: int) -> void:
	while playing and run == _run and not at_end():
		# The gap is measured at normal speed; Motion.pause shortens it with Motion.speed_scale.
		await Motion.pause(self, STEP_SECONDS)
		if run != _run or not playing:
			return
		if not step_forward():
			break
	if run == _run:
		playing = false
		playing_changed.emit(false)


func _stop_loop() -> void:
	_run += 1
	playing = false


func shutdown() -> void:
	_stop_loop()
	_give_back_tempo()


func _exit_tree() -> void:
	_give_back_tempo()


# --- Internals ---------------------------------------------------------------------------------------

## Applies commands[position] to the logic and returns its events. On a refusal sets `problem`.
func _apply_next() -> Array:
	var entry: Dictionary = record.commands[position]
	var command: Dictionary = (entry["command"] as Dictionary).duplicate(true)
	var refused := logic.validate(command, int(entry["actor"]))
	if refused != "":
		problem = "Command %d was refused: %s" % [position + 1, refused]
		problem_found.emit(problem)
		return []
	var events := logic.execute(command)
	position += 1
	if position % CHECKPOINT_EVERY == 0 and not _checkpoints.has(position):
		_checkpoints[position] = logic.to_dict()
	return events


func _nearest_checkpoint(target: int) -> int:
	var best := 0
	for key in _checkpoints:
		if int(key) <= target and int(key) > best:
			best = int(key)
	return best


func _take_tempo() -> void:
	if not _tempo_taken:
		_previous_scale = Motion.speed_scale
		_tempo_taken = true


func _give_back_tempo() -> void:
	if _tempo_taken:
		Motion.speed_scale = _previous_scale
		_tempo_taken = false
