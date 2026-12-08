class_name SettingsSchema
extends RefCounted
## The list of options one game offers. A game describes them once (in its
## GameLogic.settings_schema()) and the framework does the rest: the options
## screen is generated from it, values are saved per game, validated, and sent
## to online guests.
##
##   static func settings_schema() -> SettingsSchema:
##       return SettingsSchema.new() \
##           .add_best_of() \
##           .add_choice(&"board_size", "Board size", [5, 7, 9], 5, "Board size", "%d x %d")
##
## Keys the shared presets use (so the framework and MatchTracker can rely on them):
##   best_of, coin_toss_first_round, loser_goes_second, player_count

const PLAYERS_KEY := &"player_count"
## How clever the bots are: "easy", "medium" or "hard". The framework adds it to every game that has bots.
const BOT_LEVEL_KEY := &"bot_level"
const BEST_OF_CHOICES: Array[int] = [1, 3, 5, 7, 9]

var entries: Array[SettingDef] = []
var _section: String = ""


## The option added last belongs to the option `key`: the options screen shows it only while `key` is on (a BOOL
## option), or, with `value`, only while `key` has that value (a CHOICE option: `.only_when(&"match_mode", "rounds")`).
func only_when(key: StringName, value: Variant = true) -> SettingsSchema:
	if not entries.is_empty():
		entries[-1].shown_when = key
		entries[-1].shown_value = value
	return self


## Everything added after this appears under the heading `title`.
func section(title: String) -> SettingsSchema:
	_section = title
	return self


func add_bool(key: StringName, label: String, default: bool, tooltip: String = "") -> SettingsSchema:
	var def := _new_def(key, label, SettingDef.Kind.BOOL, default, tooltip)
	return _add(def)


## `values` are the possible values (or {"value", "label"} dictionaries when the
## label should differ). `label_format` turns a plain value into its label, e.g. "Best of %d".
func add_choice(key: StringName, label: String, values: Array, default: Variant, tooltip: String = "", label_format: String = "%s") -> SettingsSchema:
	var def := _new_def(key, label, SettingDef.Kind.CHOICE, default, tooltip)
	for value in values:
		if value is Dictionary:
			def.choices.append({"value": value["value"], "label": str(value["label"])})
		else:
			def.choices.append({"value": value, "label": label_format % [value, value] if label_format.count("%") > 1 else label_format % value})
	if def.choice_index(default) == -1:
		push_error("Setting '%s': default %s isn't one of the choices." % [key, str(default)])
	return _add(def)


func add_int(key: StringName, label: String, min_value: int, max_value: int, default: int, tooltip: String = "", step: int = 1) -> SettingsSchema:
	var def := _new_def(key, label, SettingDef.Kind.INT, default, tooltip)
	def.min_value = min_value
	def.max_value = max_value
	def.step = maxi(step, 1)
	return _add(def)


# --- Presets: options that many games share -----------------------------------------

## A clock on every turn: "Turn timer" (off by default) and, under it while it is on, "Time per turn" (one minute
## by default). A game reads it with `GameSettings.turn_seconds()` (0 = no timer) and ends a turn whose time runs out
## with a host "timeout" command (see GameTimer, TurnTimerBar).
const TURN_TIMER_KEY := &"turn_timer"
const TURN_SECONDS_KEY := &"turn_seconds"
const TURN_SECONDS_CHOICES: Array[int] = [10, 15, 20, 30, 45, 60, 90, 120, 180, 300]

func add_turn_timer(default_seconds: int = 60) -> SettingsSchema:
	var choices: Array = []
	for seconds in TURN_SECONDS_CHOICES:
		choices.append({"value": seconds, "label": _seconds_label(seconds)})
	add_bool(TURN_TIMER_KEY, "Turn timer", false, "Give every turn a time limit. When it runs out the turn is over.")
	return add_choice(TURN_SECONDS_KEY, "Time per turn", choices, default_seconds, "How long a player has for each turn.") \
			.only_when(TURN_TIMER_KEY)


@warning_ignore("integer_division")
static func _seconds_label(seconds: int) -> String:
	if seconds < 60:
		return "%d seconds" % seconds
	if seconds % 60 == 0:
		return "1 minute" if seconds == 60 else "%d minutes" % (seconds / 60)
	return "%d min %d s" % [seconds / 60, seconds % 60]


## Games played as a series of rounds. MatchTracker reads this.
func add_best_of(default: int = 3) -> SettingsSchema:
	return add_choice(&"best_of", "Match length", BEST_OF_CHOICES, default, "How many rounds make up the match.", "Best of %d")


## Who goes first in round 1, and who goes second afterwards (two-player games).
func add_turn_order() -> SettingsSchema:
	var previous := _section
	section("Turn order")
	add_bool(&"coin_toss_first_round", "Coin toss decides round 1", true,
		"Round 1: a coin toss decides who goes first. When off, Player 2 goes second.")
	add_bool(&"loser_goes_second", "Loser of a round goes second", true,
		"After each round, the loser goes second. When off, the second player never changes.")
	_section = previous
	return self


## The framework adds this to every game's schema (see GameDescriptor.settings_schema()).
func add_players(min_players: int, max_players: int, default: int) -> SettingsSchema:
	var values: Array = []
	for count in range(min_players, max_players + 1):
		values.append(count)
	var previous := _section
	_section = ""
	add_choice(PLAYERS_KEY, "Players", values, clampi(default, min_players, max_players), "How many people play.", "%d players")
	entries[-1].hidden = min_players == max_players
	_section = previous
	return self


## The framework adds this to every game that has bots (see GameDescriptor.bot_path).
func add_bot_level(default: String = "medium") -> SettingsSchema:
	var previous := _section
	_section = "Bots"
	var values: Array = []
	for index in BotBrain.LEVEL_NAMES.size():
		values.append({"value": BotBrain.LEVEL_NAMES[index], "label": BotBrain.LEVEL_LABELS[index]})
	add_choice(BOT_LEVEL_KEY, "Bot difficulty", values, default, "How well bots play, in solo games and in rooms with bots.")
	_section = previous
	return self


# --- Queries ----------------------------------------------------------------------------

func append(other: SettingsSchema) -> SettingsSchema:
	for def in other.entries:
		if find(def.key) != null:
			push_error("Setting '%s' is defined twice." % def.key)
			continue
		entries.append(def)
	return self


func find(key: StringName) -> SettingDef:
	for def in entries:
		if def.key == key:
			return def
	return null


func has_key(key: StringName) -> bool:
	return find(key) != null


func defaults() -> Dictionary:
	var result := {}
	for def in entries:
		result[def.key] = def.default
	return result


## `values` with unknown keys dropped, invalid values replaced by the default
## and missing keys filled in.
func sanitize(values: Dictionary) -> Dictionary:
	var result := {}
	for def in entries:
		result[def.key] = def.sanitize(values[def.key]) if values.has(def.key) else def.default
	return result


func _new_def(key: StringName, label: String, kind: SettingDef.Kind, default: Variant, tooltip: String) -> SettingDef:
	var def := SettingDef.new()
	def.key = key
	def.label = label
	def.kind = kind
	def.default = default
	def.tooltip = tooltip
	def.section = _section
	return def


func _add(def: SettingDef) -> SettingsSchema:
	if find(def.key) != null:
		push_error("Setting '%s' is defined twice." % def.key)
		return self
	entries.append(def)
	return self
