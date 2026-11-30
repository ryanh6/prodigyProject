class_name MatchRecorder
extends RefCounted
## Builds a MatchRecord while a match is played and saves it. A controller that runs the rules
## (LocalController, and the host's NetworkController) owns one:
##
##     recorder.begin(game_id, settings, seed, online, match_id)   when the match starts
##     recorder.command_accepted(actor_id, command, logic)         after logic.execute()
##     recorder.flush()                                            when the controller shuts down
##
## The match is saved as soon as it is decided, and (by flush) if it is abandoned part way. A match
## with no commands is not worth keeping and is never saved. Guests don't record: only the
## host has the whole match (a guest of a hidden-information game never sees the others' secrets).

var record: MatchRecord = null
var _dirty: bool = false
## Set by the last save; OK until something fails.
var last_error: Error = OK


func begin(game_id: String, settings: GameSettings, match_seed: int, online: bool, match_id: String = "") -> MatchRecord:
	record = MatchRecord.new()
	record.match_id = match_id if MatchRecord.is_valid_id(match_id) else MatchRecord.make_id()
	record.game_id = game_id
	record.settings = settings.to_dict()
	record.match_seed = match_seed
	record.player_count = settings.player_count
	record.online = online
	record.started_at = int(Time.get_unix_time_from_system())
	_dirty = false
	return record


## `command` was validated and executed by `logic` just now.
func command_accepted(actor_id: int, command: Dictionary, logic: GameLogic) -> void:
	if record == null:
		return
	record.commands.append({"actor": actor_id, "command": command.duplicate(true)})
	_dirty = true
	if not record.complete and logic.is_match_over():
		record.complete = true
		flush()


## Saves the record if it has changed since the last save.
func flush() -> void:
	if record == null or not _dirty or not MatchHistory.recording_enabled:
		return
	last_error = MatchHistory.save(record)
	if last_error != OK:
		push_warning("Couldn't save match %s (error %d)." % [record.match_id, last_error])
	else:
		_dirty = false
