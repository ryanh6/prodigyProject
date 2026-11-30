class_name GameRegistry
extends RefCounted
## Finds the games. Every folder under res://games/ that contains a game.tres
## is a game; dropping a folder in is all it takes to add one (no list to edit).
## Descriptors are tiny, so all of them load at startup; the games' code and art
## do not (see GameDescriptor).
##
## Exported builds rename resources (game.tres becomes game.tres.remap), so this
## asks ResourceLoader whether a file exists instead of looking at file names.

const GAMES_DIR := "res://games"
const DESCRIPTOR_FILE := "game.tres"

static var _all: Array[GameDescriptor] = []
static var _loaded: bool = false


## The games the picker offers, in display order.
static func all() -> Array[GameDescriptor]:
	var result: Array[GameDescriptor] = []
	for descriptor in _load_all():
		if descriptor.listed:
			result.append(descriptor)
	return result


## Every game, including unlisted ones (templates, work in progress).
static func all_including_unlisted() -> Array[GameDescriptor]:
	return _load_all().duplicate()


static func default_game() -> GameDescriptor:
	var games := all()
	return games[0] if not games.is_empty() else null


## Finds any game by id, listed or not. An online guest uses this to follow the host.
static func find(game_id: StringName) -> GameDescriptor:
	for descriptor in _load_all():
		if descriptor.id == game_id:
			return descriptor
	return null


## Listed games that match the search words and can be played by `players` people
## (0 = any number).
static func search(query: String = "", players: int = 0) -> Array[GameDescriptor]:
	var result: Array[GameDescriptor] = []
	for descriptor in all():
		if descriptor.matches_search(query) and (players == 0 or descriptor.supports_player_count(players)):
			result.append(descriptor)
	return result


## Forget what was found, so the next call looks again (used by tests).
static func reload() -> void:
	_all.clear()
	_loaded = false


static func _load_all() -> Array[GameDescriptor]:
	if _loaded:
		return _all
	_loaded = true
	var folders := DirAccess.get_directories_at(GAMES_DIR)
	folders.sort()
	for folder in folders:
		var path := "%s/%s/%s" % [GAMES_DIR, folder, DESCRIPTOR_FILE]
		if not ResourceLoader.exists(path):
			continue
		var descriptor := load(path) as GameDescriptor
		if descriptor == null:
			push_error("Game folder '%s': game.tres isn't a GameDescriptor." % folder)
			continue
		var problems := descriptor.problems(false)
		if not problems.is_empty():
			push_error("Game '%s' is skipped: %s." % [folder, ", ".join(problems)])
			continue
		if descriptor.id != StringName(folder):
			push_warning("Game folder '%s' has id '%s'; keep them the same." % [folder, descriptor.id])
		if _contains(descriptor.id):
			push_error("Two games have the id '%s'. Skipping the one in '%s'." % [descriptor.id, folder])
			continue
		_all.append(descriptor)
	_all.sort_custom(func(a: GameDescriptor, b: GameDescriptor) -> bool:
		if a.sort_order != b.sort_order:
			return a.sort_order < b.sort_order
		return a.title.naturalnocasecmp_to(b.title) < 0)
	return _all


static func _contains(game_id: StringName) -> bool:
	for descriptor in _all:
		if descriptor.id == game_id:
			return true
	return false
