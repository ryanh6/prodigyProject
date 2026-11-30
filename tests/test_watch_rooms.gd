extends SceneTree
## Who may watch a room, by what the room server (or LAN beacon) reports about it:
##   godot --headless --path . --script tests/test_watch_rooms.gd

var failures := 0


func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)


func _init() -> void:
	var rooms := RoomService.new()
	var lobby := {"ok": true, "open": true, "players": 1, "max_players": 4, "watchable": false, "spectators": 0}
	var started := {"ok": true, "open": false, "players": 4, "max_players": 4, "watchable": true, "spectators": 3}
	var closed := {"ok": true, "open": false, "players": 4, "max_players": 4, "watchable": false, "spectators": 0}
	var packed := {"ok": true, "open": false, "players": 4, "max_players": 4, "watchable": true, "spectators": NetworkController.MAX_SPECTATORS}
	print("# playing")
	check(rooms._check_joinable(lobby.duplicate()).get("ok", false), "a room still in its lobby can be joined")
	check(not rooms._check_joinable(started.duplicate()).get("ok", false), "a started match can't be joined to play")
	print("# watching")
	check(rooms._check_joinable(lobby.duplicate(), true).get("ok", false), "a lobby can be watched")
	check(rooms._check_joinable(started.duplicate(), true).get("ok", false), "a started match that allows watching can be watched")
	var refused := rooms._check_joinable(closed.duplicate(), true)
	check(not refused.get("ok", true) and String(refused.get("reason", "")).contains("spectators"), "a room that isn't watchable says so: '%s'" % refused.get("reason", ""))
	refused = rooms._check_joinable(packed.duplicate(), true)
	check(not refused.get("ok", true) and String(refused.get("reason", "")).contains("all the spectators"), "a room with every spectator seat taken says so")
	rooms.free()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
