class_name MatchHistory
extends RefCounted
## The matches saved on this device (one file each in `directory`), newest first.
##
## A file holds two Variants: the record's header (so a list needs only the first), then the whole
## record. They are written with FileAccess.store_var, which keeps Vector2i, StringName and
## int/float exactly (JSON would turn every integer in a command into a float and a replay would
## stop being the same match). Objects are never stored or loaded, so a file somebody sends you
## cannot construct anything.

const EXTENSION: String = "match"
## The first bytes of every file, so something that isn't a match is turned away before any of it
## is decoded.
const MAGIC: PackedByteArray = [67, 67, 77, 65, 84, 67, 72, 49]   # "CCMATCH1"

## Where matches are kept. Tests point this somewhere disposable.
static var directory: String = "user://matches"
## False stops MatchRecorder writing anything (Main turns it off in headless runs so the test
## suite doesn't fill the player's folder; tests that want records switch it on).
static var recording_enabled: bool = true
## The newest matches kept; older ones are deleted when a new one is saved. 0 keeps everything.
static var max_matches: int = 200


static func path_for(match_id: String) -> String:
	return "%s/%s.%s" % [directory, match_id, EXTENSION]


static func save(record: MatchRecord) -> Error:
	if not MatchRecord.is_valid_id(record.match_id):
		return ERR_INVALID_PARAMETER
	var made := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	if made != OK and made != ERR_ALREADY_EXISTS:
		return made
	# Write beside the final name first, so a crash can't leave half a match under its real one.
	var final_path := path_for(record.match_id)
	var temp_path := final_path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(MAGIC)
	file.store_var(record.header(), false)
	file.store_var(record.to_dict(), false)
	file.close()
	var dir := DirAccess.open(directory)
	if dir == null:
		return ERR_CANT_OPEN
	var renamed := dir.rename(record.match_id + "." + EXTENSION + ".tmp", record.match_id + "." + EXTENSION)
	if renamed != OK:
		return renamed
	_prune()
	return OK


## The whole record, or null if there's no such match or the file is damaged / from a newer version.
static func load_record(match_id: String) -> MatchRecord:
	if not MatchRecord.is_valid_id(match_id):
		return null
	var file := FileAccess.open(path_for(match_id), FileAccess.READ)
	if file == null:
		return null
	if file.get_buffer(MAGIC.size()) != MAGIC:
		file.close()
		return null
	file.get_var(false)   # the header: skip it
	var body: Variant = file.get_var(false)
	file.close()
	if not (body is Dictionary):
		return null
	var record := MatchRecord.new()
	return record if record.from_dict(body) else null


## The header of every readable match, newest first. Reads one Variant per file, not the commands.
static func list() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var dir := DirAccess.open(directory)
	if dir == null:
		return found
	for file_name in dir.get_files():
		if file_name.get_extension() != EXTENSION:
			continue
		var file := FileAccess.open("%s/%s" % [directory, file_name], FileAccess.READ)
		if file == null:
			continue
		var head: Variant = null
		if file.get_buffer(MAGIC.size()) == MAGIC:
			head = file.get_var(false)
		file.close()
		if head is Dictionary and MatchRecord.is_valid_id(String(head.get("match_id", ""))) \
				and int(head.get("version", 0)) >= 1 and int(head.get("version", 0)) <= MatchRecord.FORMAT_VERSION:
			found.append(head)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["match_id"]) > String(b["match_id"]))
	return found


static func delete(match_id: String) -> void:
	if MatchRecord.is_valid_id(match_id):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path_for(match_id)))


static func _prune() -> void:
	if max_matches <= 0:
		return
	var all := list()
	for index in range(max_matches, all.size()):
		delete(String(all[index]["match_id"]))
