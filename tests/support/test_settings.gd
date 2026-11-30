class_name TestSettings
extends RefCounted
## Test helper: the settings a game would get, with a few values overridden.
##   TestSettings.of(&"card_chess", {"coin_toss_first_round": false, "best_of": 1})


static func of(game_id: StringName, overrides: Dictionary = {}) -> GameSettings:
	var descriptor := GameRegistry.find(game_id)
	var settings := GameSettings.create(descriptor.settings_schema())
	for key in overrides:
		settings.set_value(StringName(key), overrides[key])
	return settings
