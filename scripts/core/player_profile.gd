class_name PlayerProfile
extends RefCounted
## The name and animal a player picks in a game's lobby (LobbyScreen's "Edit" under their portrait). This
## device's own pick is saved (SAVE_PATH), so it is there again in the next lobby.
##
## A pick is optional: an empty name means "Player 3" (the seat's default) and an icon of -1 means the animal
## rolled from the match seed (MatchLook). Nobody in a lobby may take a name or an animal someone else there is
## showing (`problem`); online the host checks every pick (NetworkController.set_profile), so two guests can't
## grab the same animal at the same moment.
##
## On the wire, and in the controllers, a profile is a plain Dictionary {"name": String, "icon": int}; a lobby's
## profiles are an Array of them in seat order, with {} for a seat that has no pick (bots).
## GameController.set_player_profiles hands them to the match: names to PlayerInfo, animals to MatchLook.

const SAVE_PATH := "user://player_profile.cfg"
## The animal order before PlayerInfo.ICON_PATHS was rearranged: older saves hold an index into this list, newer ones
## the animal's name ("animal"), so a saved pick stays the same animal whatever the order is.
const OLD_ICON_ORDER: Array[String] = ["lion", "wolf", "ram", "panther", "fox", "deer", "elephant", "otter", "rhino",
	"bear", "boar", "bat", "hare", "hippo", "koala", "lynx", "ox", "raccoon"]
## Longest name, in characters.
const NAME_MAX := 16

## Off: nothing is read from or written to SAVE_PATH (headless test runs, so they neither see nor change the
## player's own pick; Main turns it off for them).
static var saving_enabled: bool = true

var player_name: String = ""
var icon: int = -1


static func load_saved() -> PlayerProfile:
	var profile := PlayerProfile.new()
	var file := ConfigFile.new()
	if saving_enabled and file.load(SAVE_PATH) == OK:
		profile.player_name = clean_name(str(file.get_value("player", "name", "")))
		var animal := str(file.get_value("player", "animal", ""))
		if animal == "":
			var old := int(file.get_value("player", "icon", -1))
			animal = OLD_ICON_ORDER[old] if old >= 0 and old < OLD_ICON_ORDER.size() else ""
		profile.icon = icon_for_animal(animal)
	return profile


## The index in PlayerInfo.ICON_PATHS of an animal by name ("fox"), or -1; and the name of an index.
static func icon_for_animal(animal: String) -> int:
	if animal == "":
		return -1
	return PlayerInfo.ICON_PATHS.find("res://assets/shared/players/%s.png" % animal)


static func animal_for_icon(index: int) -> String:
	return PlayerInfo.ICON_PATHS[index].get_file().get_basename() if valid_icon(index) >= 0 else ""


func save() -> void:
	if not saving_enabled:
		return
	var file := ConfigFile.new()
	file.set_value("player", "name", player_name)
	file.set_value("player", "animal", animal_for_icon(icon))
	file.save(SAVE_PATH)


func to_dict() -> Dictionary:
	return {"name": player_name, "icon": icon}


## Takes a profile Dictionary, tidied (see `tidy`).
func set_from(data: Dictionary) -> void:
	var tidy_data := tidy(data)
	player_name = tidy_data["name"]
	icon = tidy_data["icon"]


# --- Checking picks ---------------------------------------------------------------------------------------------

## A name as typed, made safe: no control characters, single spaces, no spaces at the ends, at most NAME_MAX long.
static func clean_name(text: String) -> String:
	var out := ""
	for i in text.length():
		var code := text.unicode_at(i)
		out += " " if code < 32 or code == 127 else text[i]
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges().left(NAME_MAX).strip_edges()


## An icon index, or -1 when it isn't one of the animals.
static func valid_icon(index: int) -> int:
	return index if index >= 0 and index < PlayerInfo.ICON_PATHS.size() else -1


## A profile Dictionary from anywhere (the wire included), with a clean name and a real icon (or -1).
static func tidy(data: Variant) -> Dictionary:
	if not (data is Dictionary):
		return {"name": "", "icon": -1}
	var dict: Dictionary = data
	return {"name": clean_name(str(dict.get("name", ""))), "icon": valid_icon(int(dict.get("icon", -1)))}


## Names shaped like a seat's default ("Player 4", "bot 2") are kept for the seats: a player called "Player 4"
## would clash with whoever sits in seat 4 later. "You" is kept too: the 1v1 games call this device's player that.
static func is_reserved(text: String) -> bool:
	var regex := RegEx.create_from_string("(?i)^((player|bot)\\s*\\d+|you)$")
	return regex.search(text) != null


## Names are compared without case: "Sam" and "sam" are the same name.
static func same_name(a: String, b: String) -> bool:
	return a.to_lower() == b.to_lower()


## The name seat `seat` shows: its pick, or "Player 3" / "Bot 3".
static func shown_name(profiles: Array, seat: int, is_bot: bool = false) -> String:
	if seat >= 0 and seat < profiles.size() and profiles[seat] is Dictionary:
		var picked := str((profiles[seat] as Dictionary).get("name", ""))
		if picked != "":
			return picked
	return PlayerInfo.default_name(seat, is_bot)


## The animals picked, for MatchLook.apply_choices: seat -> icon index.
static func icon_choices(profiles: Array) -> Dictionary:
	var choices := {}
	for seat in profiles.size():
		if profiles[seat] is Dictionary:
			var pick := valid_icon(int((profiles[seat] as Dictionary).get("icon", -1)))
			if pick >= 0:
				choices[seat] = pick
	return choices


## Why seat `seat` may not have `wanted` (a tidied profile Dictionary), or "" when it may. `profiles` are the
## lobby's profiles in seat order (`count` seats, the last `bots` of them bots), and `look` is the lobby's
## MatchLook with those profiles' picks applied (so it shows the animal every seat has now).
static func problem(wanted: Dictionary, seat: int, profiles: Array, count: int, bots: int, look: MatchLook) -> String:
	var wanted_name := str(wanted.get("name", ""))
	if wanted_name != "":
		if is_reserved(wanted_name):
			return "\"%s\" can't be used as a name. Pick another one." % wanted_name
		for other in count:
			if other != seat and same_name(wanted_name, shown_name(profiles, other, other >= count - bots)):
				return "Someone in this lobby is already called %s." % shown_name(profiles, other, other >= count - bots)
	var wanted_icon := int(wanted.get("icon", -1))
	if wanted_icon >= 0 and look != null:
		for other in count:
			if other != seat and look.icon_index(other) == wanted_icon:
				return "%s already has that animal." % shown_name(profiles, other, other >= count - bots)
	return ""


## A seat's own default name typed back in means "no name of my own".
static func normalized(wanted: Dictionary, seat: int) -> Dictionary:
	var out := tidy(wanted)
	if same_name(out["name"], PlayerInfo.default_name(seat)):
		out["name"] = ""
	return out
