class_name SettingDef
extends RefCounted
## One option a game offers (a toggle, a list of choices, or a number). Games
## don't build these by hand: they use SettingsSchema's add_* helpers.

enum Kind { BOOL, CHOICE, INT }

var key: StringName = &""
var label: String = ""
var kind: Kind = Kind.BOOL
var default: Variant = null
var tooltip: String = ""
## Heading shown above the first option of each group in the options screen.
var section: String = ""
## Hidden options still exist (and are saved and sent to online guests), they
## just aren't shown. The framework uses this for "players" in fixed-size games.
var hidden: bool = false
## The key of a BOOL option this one belongs to: the options screen shows this row only while that option is on
## (the "Time per turn" under "Turn timer", say). Empty: always shown. The value is kept (and saved) either way;
## a game reads it only when the option it belongs to is on.
var shown_when: StringName = &""
## The value `shown_when` must have for this row to show: `true` for a toggle (the usual case), or one of a CHOICE
## option's values ("Points to win" only while "Win by" is "First to a score").
var shown_value: Variant = true


## Should the options screen show this row, given the settings it is showing? (Always, unless it belongs to another
## option: then only while that option has `shown_value`.)
func is_shown_in(settings: GameSettings) -> bool:
	if shown_when == &"":
		return true
	if not settings.schema.has_key(shown_when):
		return false
	var value: Variant = settings.get_value(shown_when)
	return typeof(value) == typeof(shown_value) and value == shown_value
## CHOICE: Array of {"value": Variant, "label": String}.
var choices: Array = []
## INT: inclusive range.
var min_value: int = 0
var max_value: int = 0
var step: int = 1


## Returns `value` if it is acceptable for this option, otherwise the default.
## Saved files and network messages are never trusted to be valid.
func sanitize(value: Variant) -> Variant:
	match kind:
		Kind.BOOL:
			return bool(value) if typeof(value) == TYPE_BOOL else default
		Kind.INT:
			if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
				return default
			var number := int(value)
			number = clampi(number, min_value, max_value)
			if step > 1:
				number = min_value + int(round(float(number - min_value) / step)) * step
				number = clampi(number, min_value, max_value)
			return number
		Kind.CHOICE:
			for choice in choices:
				if typeof(choice["value"]) == typeof(value) and choice["value"] == value:
					return value
				# 3 and 3.0 are the same choice (numbers can round-trip as floats).
				if _is_number(choice["value"]) and _is_number(value) and is_equal_approx(float(choice["value"]), float(value)):
					return choice["value"]
			return default
	return default


func choice_index(value: Variant) -> int:
	for index in choices.size():
		if choices[index]["value"] == value:
			return index
	return -1


static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
