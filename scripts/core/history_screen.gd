class_name HistoryScreen
extends Control
## The matches saved on this device (MatchHistory), newest first. Clicking one replays it.

signal request_back
signal request_replay(match_id: String)

@onready var back_button: Button = %BackButton
@onready var list: VBoxContainer = %List
@onready var empty_label: Label = %EmptyLabel


func _ready() -> void:
	back_button.pressed.connect(request_back.emit)


## Re-reads the folder and rebuilds the rows.
func refresh() -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var matches := MatchHistory.list()
	empty_label.visible = matches.is_empty()
	for head in matches:
		list.add_child(_row(head))


## One match: a wide button that opens it, and a small one that deletes it.
func _row(head: Dictionary) -> HBoxContainer:
	var match_id := String(head["match_id"])
	var game := GameRegistry.find(StringName(head["game_id"]))
	var row := HBoxContainer.new()
	row.name = "Row_" + match_id
	row.add_theme_constant_override("separation", 8)
	var open := Button.new()
	open.name = "Open"
	open.alignment = HORIZONTAL_ALIGNMENT_LEFT
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open.text = describe(head, game)
	open.disabled = game == null
	open.pressed.connect(request_replay.emit.bind(match_id))
	row.add_child(open)
	var delete := Button.new()
	delete.name = "Delete"
	delete.text = "Delete"
	delete.pressed.connect(func() -> void:
		MatchHistory.delete(match_id)
		refresh())
	row.add_child(delete)
	return row


## "Heavy 13 - 4 players - online - 15 Nov 2026 20:30 - 26 moves - finished"
static func describe(head: Dictionary, game: GameDescriptor) -> String:
	var parts: PackedStringArray = []
	parts.append(game.title if game != null else "%s (not installed)" % head["game_id"])
	var players := int(head.get("player_count", 2))
	parts.append("%d players" % players)
	parts.append("online" if bool(head.get("online", false)) else "same device")
	parts.append(when_text(int(head.get("started_at", 0))))
	var moves := int(head.get("command_count", 0))
	parts.append("%d move%s" % [moves, "" if moves == 1 else "s"])
	parts.append("finished" if bool(head.get("complete", false)) else "unfinished")
	return "   |   ".join(parts)


static func when_text(unix_time: int) -> String:
	if unix_time <= 0:
		return "unknown date"
	var local := Time.get_datetime_dict_from_unix_time(unix_time + int(Time.get_time_zone_from_system().get("bias", 0)) * 60)
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %d %02d:%02d" % [local["day"], MONTHS[int(local["month"]) - 1], local["year"], local["hour"], local["minute"]]
