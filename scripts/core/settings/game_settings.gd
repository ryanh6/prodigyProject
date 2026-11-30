class_name GameSettings
extends RefCounted
## The chosen values of one game's options (see SettingsSchema). Games read
## them with get_bool / get_int / get_value. Values are always valid, because
## every write goes through the schema.

var schema: SettingsSchema
var values: Dictionary = {}

## How many people play this match. Always present, whatever the game.
var player_count: int:
	get:
		return int(values.get(SettingsSchema.PLAYERS_KEY, 2))


static func create(for_schema: SettingsSchema, saved: Dictionary = {}) -> GameSettings:
	var result := GameSettings.new()
	result.schema = for_schema
	result.values = for_schema.sanitize(saved)
	return result


## The turn timer (SettingsSchema.add_turn_timer): seconds per turn, or 0 when there is no timer (it is off, or
## this game doesn't offer one).
func turn_seconds() -> int:
	if not bool(values.get(SettingsSchema.TURN_TIMER_KEY, false)):
		return 0
	return maxi(int(values.get(SettingsSchema.TURN_SECONDS_KEY, 0)), 0)


func get_value(key: StringName) -> Variant:
	if not values.has(key):
		push_error("This game has no setting called '%s'." % key)
		return null
	return values[key]


func get_bool(key: StringName) -> bool:
	return bool(get_value(key))


func get_int(key: StringName) -> int:
	return int(get_value(key))


## Changes one option. Returns false if the key is unknown. An invalid value is
## replaced by something valid (the default for lists, clamped for numbers).
func set_value(key: StringName, value: Variant) -> bool:
	var def := schema.find(key)
	if def == null:
		push_error("This game has no setting called '%s'." % key)
		return false
	values[key] = def.sanitize(value)
	return true


func copy() -> GameSettings:
	return GameSettings.create(schema, values)


## A plain dictionary: what gets saved to disk and sent to online guests.
func to_dict() -> Dictionary:
	return values.duplicate()


static func from_dict(for_schema: SettingsSchema, data: Dictionary) -> GameSettings:
	return GameSettings.create(for_schema, data)


## Like from_dict, for restoring a game snapshot (GameLogic.from_dict). The
## snapshot remembers how many players the match had, even into a game object
## that hasn't been started yet and so doesn't know the framework's "players" option.
static func from_snapshot(for_schema: SettingsSchema, data: Dictionary) -> GameSettings:
	var use_schema := for_schema
	if not for_schema.has_key(SettingsSchema.PLAYERS_KEY) and data.has(SettingsSchema.PLAYERS_KEY):
		var count := int(data[SettingsSchema.PLAYERS_KEY])
		use_schema = SettingsSchema.new().add_players(count, count, count).append(for_schema)
	# Likewise the bot difficulty the framework adds to games with bots: without it a restored copy
	# would silently drop the option and no longer match the snapshot it came from.
	if not use_schema.has_key(SettingsSchema.BOT_LEVEL_KEY) and data.has(SettingsSchema.BOT_LEVEL_KEY):
		use_schema = SettingsSchema.new().add_bot_level().append(use_schema)
	return from_dict(use_schema, data)
