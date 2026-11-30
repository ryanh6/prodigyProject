class_name MatchRecord
extends RefCounted
## Everything needed to replay one match: which game, its options, the seed, and every command the
## rules accepted, in order. The rules are deterministic (see GameLogic), so this is a complete
## recording: replaying the commands from the seed reproduces every event the players saw.
##
## A record only holds plain data, so it is small (a few KB for a typical match) and a game needs
## no code of its own to be recordable. Saved and listed by MatchHistory; written by MatchRecorder;
## played back by ReplayController.
##
## Hidden information: commands are the host's view of the match and may contain secrets (a
## Black and White tile number, a Heavy 13 pick). A record is therefore as private as the device
## that made it; ReplayController replays it with the same view a live spectator gets.

## Bumped when the stored layout changes incompatibly. A newer file is refused, an older one is read.
const FORMAT_VERSION: int = 1

## Unique per match, and the same on every device in the match. Sorts by start time.
var match_id: String = ""
var game_id: String = ""
## GameSettings.to_dict(): the host's final options for this match (player_count included).
var settings: Dictionary = {}
var match_seed: int = 0
var player_count: int = 2
## Was this an online match (versus hot-seat on one device)?
var online: bool = false
## Unix time (UTC, seconds) when the match began.
var started_at: int = 0
## Each accepted command: {"actor": player id (-1 = hot-seat), "command": Dictionary}.
var commands: Array = []
## True once the rules said the match was decided. False for a match that was abandoned.
var complete: bool = false


## A fresh, sortable id: start time then four random hex digits ("20261115-203015-4F2A").
static func make_id(unix_time: int = -1) -> String:
	var when := Time.get_datetime_dict_from_unix_time(Time.get_unix_time_from_system() if unix_time < 0 else unix_time)
	return "%04d%02d%02d-%02d%02d%02d-%04X" % [when["year"], when["month"], when["day"],
			when["hour"], when["minute"], when["second"], randi() & 0xFFFF]


## ids become file names, so only these characters are ever accepted.
static func is_valid_id(id: String) -> bool:
	if id.is_empty() or id.length() > 64:
		return false
	for character in id:
		var ok := (character >= "0" and character <= "9") or (character >= "A" and character <= "Z") \
				or (character >= "a" and character <= "z") or character == "-" or character == "_"
		if not ok:
			return false
	return true


func command_count() -> int:
	return commands.size()


## The small part MatchHistory lists without reading the commands.
func header() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"match_id": match_id,
		"game_id": game_id,
		"settings": settings,
		"match_seed": match_seed,
		"player_count": player_count,
		"online": online,
		"started_at": started_at,
		"complete": complete,
		"command_count": commands.size(),
	}


func to_dict() -> Dictionary:
	var data := header()
	data["commands"] = commands.duplicate(true)
	return data


## Returns false (and leaves the record unusable) when the data isn't a record this version can read.
func from_dict(data: Dictionary) -> bool:
	if int(data.get("version", 0)) < 1 or int(data.get("version", 0)) > FORMAT_VERSION:
		return false
	if not is_valid_id(String(data.get("match_id", ""))) or String(data.get("game_id", "")) == "":
		return false
	if not (data.get("settings") is Dictionary) or not (data.get("commands", []) is Array):
		return false
	match_id = String(data["match_id"])
	game_id = String(data["game_id"])
	settings = data["settings"]
	match_seed = int(data.get("match_seed", 0))
	player_count = int(data.get("player_count", 2))
	online = bool(data.get("online", false))
	started_at = int(data.get("started_at", 0))
	complete = bool(data.get("complete", false))
	commands = []
	for entry in data.get("commands", []):
		if not (entry is Dictionary) or not (entry.get("command") is Dictionary):
			return false
		commands.append({"actor": int(entry.get("actor", -1)), "command": entry["command"]})
	return true
