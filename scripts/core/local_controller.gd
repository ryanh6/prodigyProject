class_name LocalController
extends GameController
## Hot-seat play: commands are validated and executed right here.

var _recorder := MatchRecorder.new()


func start_match(settings: GameSettings) -> void:
	logic = descriptor.create_logic()
	set_bot_seats([])
	local_player_id = -1
	player_count = settings.player_count
	match_seed = roll_seed()   # the lobby's roll, so the animals it showed carry into the game
	look = MatchLook.new(match_seed)
	set_player_profiles([my_profile])   # this device's pick is seat 0's; the others keep "Player 2"...
	var events := logic.start_match(settings, match_seed)
	match_id = _recorder.begin(String(descriptor.id), settings, match_seed, false).match_id
	match_started.emit()
	events_received.emit(events)


func submit(command: Dictionary) -> void:
	var problem := logic.validate(command, -1)
	if problem != "":
		push_warning("Rejected command: %s" % problem)
		return
	var events := logic.execute(command)
	_recorder.command_accepted(-1, command, logic)
	events_received.emit(events)


## A match left half way is still worth keeping.
func shutdown() -> void:
	set_player_profiles([])
	_recorder.flush()
