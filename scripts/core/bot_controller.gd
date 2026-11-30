class_name BotController
extends GameController
## Solo play against bots: this device is Player 1 (seat 0) and every other seat is a bot. Like the
## host of an online room it owns the one true game, validates commands and runs them; unlike
## hot-seat it shows the screen what a single seated player may see (local_player_id is 0), so the
## secrets of the bots stay secret.

var _recorder := MatchRecorder.new()
var _driver: BotDriver


func start_match(settings: GameSettings) -> void:
	logic = descriptor.create_logic()
	local_player_id = 0
	player_count = settings.player_count
	match_seed = roll_seed()   # the lobby's roll, so the animals it showed carry into the game
	look = MatchLook.new(match_seed)
	var seats: Array[int] = []
	for seat in range(1, player_count):
		seats.append(seat)
	set_bot_seats(seats)
	set_player_profiles([my_profile])   # the player's own name and animal; the bots keep theirs
	var events := logic.start_match(settings, match_seed)
	match_id = _recorder.begin(String(descriptor.id), settings, match_seed, false).match_id
	match_started.emit()
	_deliver(events)

	var brain := BotBrain.for_descriptor(descriptor, str(settings.get_value(SettingsSchema.BOT_LEVEL_KEY)))
	if brain == null:
		push_error("%s has no bots." % descriptor.title)
		return
	_driver = BotDriver.new()
	_driver.hold = func() -> bool: return screen_busy   # bots wait for the screen to finish showing things
	add_child(_driver)
	_driver.start(logic, brain, bot_seats, _submit_bot)


func submit(command: Dictionary) -> void:
	_run_command(command, local_player_id)


func _submit_bot(seat: int, command: Dictionary) -> bool:
	return _run_command(command, seat)


func _run_command(command: Dictionary, actor_id: int) -> bool:
	var problem := logic.validate(command, actor_id)
	if problem != "":
		push_warning("Rejected command from player %d: %s" % [actor_id, problem])
		return false
	var events := logic.execute(command)
	_recorder.command_accepted(actor_id, command, logic)
	_deliver(events)
	if _driver != null:
		_driver.poll()
	return true


## The screen is told what seat 0 may know; the rules themselves keep the whole truth.
func _deliver(events: Array) -> void:
	if logic.uses_event_sync():
		events_received.emit(logic.events_for_player(events, local_player_id))
	else:
		events_received.emit(events)


func shutdown() -> void:
	if _driver != null:
		_driver.stop()
	set_bot_seats([])
	set_player_profiles([])
	_recorder.flush()
