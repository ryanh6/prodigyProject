class_name SettingsStore
extends RefCounted
## Saves every game's options on this device, one section per game, so each game
## keeps its own. A game that isn't installed any more keeps its section
## untouched, so settings survive a game being removed and added back.

const DEFAULT_PATH := "user://settings.cfg"
const SHELL_SECTION := "shell"

var path: String
var _config := ConfigFile.new()
var _cache: Dictionary = {}   # game id -> GameSettings


func _init(file_path: String = DEFAULT_PATH) -> void:
	path = file_path
	if FileAccess.file_exists(path):
		_config.load(path)   # a missing or damaged file just means "defaults"


## The settings for `descriptor`. The same object comes back every time, so
## editing it (the options screen) is all that's needed; call save() afterwards.
func settings_for(descriptor: GameDescriptor) -> GameSettings:
	if not _cache.has(descriptor.id):
		var saved := {}
		var section := String(descriptor.id)
		if _config.has_section(section):
			for key in _config.get_section_keys(section):
				saved[StringName(key)] = _config.get_value(section, key)
		_cache[descriptor.id] = GameSettings.create(descriptor.settings_schema(), saved)
	return _cache[descriptor.id]


func save() -> void:
	for game_id in _cache:
		var settings: GameSettings = _cache[game_id]
		for key in settings.values:
			_config.set_value(String(game_id), String(key), settings.values[key])
	_config.save(path)


func last_game() -> StringName:
	return StringName(_config.get_value(SHELL_SECTION, "last_game", ""))


func set_last_game(game_id: StringName) -> void:
	_config.set_value(SHELL_SECTION, "last_game", String(game_id))
	_config.save(path)
