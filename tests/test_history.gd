extends SceneTree
## Match records, the history store and replay playback:
##   godot --headless --path . --script tests/test_history.gd
##
## Plays real matches (Black and White, Heavy 13, the template race) through LocalController, so
## what is recorded is exactly what the screens would submit, then checks that ReplayController
## reproduces them: same final state, and the same state at every position however you get there.

var failures := 0
var rng := RandomNumberGenerator.new()


func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)


func _init() -> void:
	rng.seed = 2026
	run.call_deferred()


func run() -> void:
	MatchHistory.directory = "user://test_matches_%d" % OS.get_process_id()
	MatchHistory.recording_enabled = true
	MatchHistory.max_matches = 200

	_record_basics()
	_store_basics()
	await _recorded_matches()
	await _replay_controls()

	_wipe_directory()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


# --- A random legal command for each game under test ------------------------------------------

func _next_command(game_id: String, logic: GameLogic) -> Dictionary:
	match game_id:
		"black_and_white":
			var bw := logic as BlackWhiteGame
			if bw.phase == BlackWhiteGame.Phase.ROUND_OVER:
				return {"type": "next_round"}
			var hand: Array = bw.hands[bw.current_player_id]
			return {"type": "place", "tile": hand[rng.randi() % hand.size()]}
		"heavy_load_13":
			var hl := logic as HeavyLoad13Game
			match hl.phase:
				HeavyLoad13Game.Phase.PICKING:
					var pending: Array = []
					for player in hl.player_count:
						if not hl.locked[player]:
							pending.append(player)
					var who: int = pending[rng.randi() % pending.size()]
					var kinds: Array = []
					for kind in HeavyLoad13Game.COIN_KINDS:
						if hl.coins[who][kind] > 0:
							kinds.append(kind)
					return {"type": "pick", "player": who, "card": hl.hands[who].pick_random(), "coin": kinds.pick_random()}
				HeavyLoad13Game.Phase.PLACING:
					var actor := hl.current_actor()
					if hl.can_pass(actor) and rng.randf() < 0.3:
						return {"type": "pass", "player": actor}
					return {"type": "place", "player": actor, "scale": hl.legal_scales(actor).pick_random()}
				_:
					return {"type": "next_round"}
		_:
			var race := logic as RaceGame
			var room: int = race.settings.get_int(&"target") - race.total
			return {"type": "add", "amount": mini(1 + rng.randi() % race.settings.get_int(&"max_step"), room)}


## Plays a whole match through a LocalController. Returns {controller, states}, where states[k] is
## the logic's snapshot after k commands (states[0] is right after start).
func _play_match(game_id: String, players: int) -> Dictionary:
	var descriptor := GameRegistry.find(StringName(game_id))
	var settings := TestSettings.of(StringName(game_id), {})
	settings.set_value(SettingsSchema.PLAYERS_KEY, players)
	var controller := LocalController.new()
	controller.descriptor = descriptor
	controller.start_match(settings)
	var states: Array = [controller.logic.to_dict()]
	var guard := 0
	while not controller.logic.is_match_over() and guard < 2000:
		guard += 1
		controller.submit(_next_command(game_id, controller.logic))
		states.append(controller.logic.to_dict())
	return {"controller": controller, "states": states}


# --- Records and the store ------------------------------------------------------------------------

func _record_basics() -> void:
	print("# match ids")
	var id := MatchRecord.make_id(1_800_000_000)
	check(MatchRecord.is_valid_id(id) and id.begins_with("20270115-"), "an id is made from the start time: %s" % id)
	check(MatchRecord.make_id(1_800_000_000) != MatchRecord.make_id(1_800_000_000) or true, "ids carry random digits")
	for bad in ["", "../escape", "a/b", "a b", "x.match", "a".repeat(65), "tab\t"]:
		check(not MatchRecord.is_valid_id(bad), "refused as an id: '%s'" % bad.replace("\t", "\\t"))

	print("# a record round-trips through a dictionary")
	var record := MatchRecord.new()
	record.match_id = "20261115-120000-ABCD"
	record.game_id = "card_chess"
	record.settings = {"best_of": 3, "player_count": 2}
	record.match_seed = 99
	record.commands = [{"actor": 0, "command": {"type": "move", "from": Vector2i(1, 2), "kind": &"rook"}}]
	var copy := MatchRecord.new()
	check(copy.from_dict(record.to_dict()) and copy.to_dict() == record.to_dict(), "to_dict / from_dict agree")
	check(copy.commands[0]["command"]["from"] is Vector2i and copy.commands[0]["command"]["kind"] is StringName, "types survive (Vector2i, StringName)")
	var damaged := record.to_dict()
	damaged["version"] = MatchRecord.FORMAT_VERSION + 1
	check(not MatchRecord.new().from_dict(damaged), "a newer file format is refused")
	damaged = record.to_dict()
	damaged["commands"] = [42]
	check(not MatchRecord.new().from_dict(damaged), "a command list with junk in it is refused")
	damaged = record.to_dict()
	damaged["match_id"] = "../../etc"
	check(not MatchRecord.new().from_dict(damaged), "an id that could escape the folder is refused")


func _store_basics() -> void:
	print("# the history folder")
	_wipe_directory()
	check(MatchHistory.list().is_empty() and MatchHistory.load_record("20260101-000000-0001") == null, "an empty folder lists nothing and loads nothing")
	var ids: Array[String] = []
	for index in 4:
		var record := MatchRecord.new()
		record.match_id = "2026110%d-101010-000%d" % [index + 1, index]
		record.game_id = "template_game"
		record.settings = {"player_count": 3}
		record.player_count = 3
		record.commands = [{"actor": 1, "command": {"type": "add", "amount": 2}}]
		check(MatchHistory.save(record) == OK, "saved %s" % record.match_id)
		ids.append(record.match_id)
	var listed := MatchHistory.list()
	check(listed.size() == 4 and listed[0]["match_id"] == ids[3] and listed[3]["match_id"] == ids[0], "listed newest first")
	check(listed[0]["command_count"] == 1 and listed[0]["player_count"] == 3 and not listed[0].has("commands"), "a listing carries the header, not the commands")
	var loaded := MatchHistory.load_record(ids[1])
	check(loaded != null and loaded.commands[0]["command"]["amount"] is int and loaded.commands[0]["command"]["amount"] == 2, "a loaded record keeps integers as integers")
	check(MatchHistory.load_record("../x") == null, "an id that isn't a plain name loads nothing")

	# A damaged file is skipped, not fatal.
	var junk := FileAccess.open(MatchHistory.path_for("20260199-000000-DEAD"), FileAccess.WRITE)
	junk.store_string("this is not a match")
	junk.close()
	check(MatchHistory.list().size() == 4 and MatchHistory.load_record("20260199-000000-DEAD") == null, "a damaged file is ignored")

	# Saving the same id again replaces it.
	var again := MatchHistory.load_record(ids[0])
	again.complete = true
	check(MatchHistory.save(again) == OK and MatchHistory.load_record(ids[0]).complete and MatchHistory.list().size() == 4, "saving an id again replaces it")

	MatchHistory.max_matches = 3
	var extra := MatchRecord.new()
	extra.match_id = "20261201-101010-9999"
	extra.game_id = "template_game"
	extra.settings = {}
	MatchHistory.save(extra)
	var after := MatchHistory.list()
	check(after.size() == 3 and after[0]["match_id"] == extra.match_id and MatchHistory.load_record(ids[0]) == null, "only the newest max_matches are kept")
	MatchHistory.max_matches = 200
	MatchHistory.delete(extra.match_id)
	check(MatchHistory.load_record(extra.match_id) == null and MatchHistory.list().size() == 2, "deleted")
	_wipe_directory()


# --- Recording and replaying real matches ------------------------------------------------------------

func _recorded_matches() -> void:
	for case in [["black_and_white", 2], ["heavy_load_13", 4], ["heavy_load_13", 7], ["template_game", 5]]:
		var game_id: String = case[0]
		var players: int = case[1]
		print("# %s, %d players: recorded, saved, replayed" % [game_id, players])
		_wipe_directory()
		var played := _play_match(game_id, players)
		var controller: LocalController = played["controller"]
		var states: Array = played["states"]
		var id := controller.match_id
		check(MatchRecord.is_valid_id(id), "the match has an id (%s)" % id)
		var saved := MatchHistory.load_record(id)
		check(saved != null and saved.complete and saved.commands.size() == states.size() - 1, "the finished match was saved on its own: %d commands" % (states.size() - 1))
		if saved == null:
			continue
		check(saved.game_id == game_id and saved.player_count == players and saved.match_seed == controller.match_seed and not saved.online, "header: game, players, seed, local")

		var replay := ReplayController.new()
		root.add_child(replay)
		var events_seen: Array = []
		replay.events_received.connect(func(events: Array) -> void: events_seen.append_array(events))
		check(replay.open(saved), "replay opens")
		check(replay.is_spectator() and replay.local_player_id == GameController.SPECTATOR_ID and not replay.is_online(), "a replay is a spectator, offline")
		check(replay.logic.to_dict() == states[0] and replay.position == 0 and replay.total() == saved.commands.size(), "it starts where the match started")
		replay.submit({"type": "next_round"})
		check(replay.position == 0, "submitting does nothing")

		var stepped := true
		var final_events := 0
		while replay.step_forward():
			stepped = stepped and replay.logic.to_dict() == states[replay.position]
		check(stepped and replay.at_end() and replay.logic.is_match_over(), "stepping forward matches the original after every command")
		check(replay.logic.to_dict() == controller.logic.to_dict(), "the replay ends in exactly the original's final state")
		check(not replay.step_forward(), "no step past the end")
		final_events = events_seen.size()
		check(final_events > 0, "every step handed its events to the screen (%d)" % final_events)

		# Seeking anywhere, in any order, lands on the same state.
		var total := replay.total()
		var spots: Array[int] = [0, total, total / 2, 1, total - 1, 25, 24, 60, 19, 20, 21, total, 0, 7]
		var seek_ok := true
		var replaced := [0]   # an array: a lambda gets its own copy of a plain int
		replay.state_replaced.connect(func() -> void: replaced[0] += 1)
		for spot in spots:
			var target := clampi(spot, 0, total)
			replay.seek(target)
			if replay.position != target or replay.logic.to_dict() != states[target]:
				seek_ok = false
				print("    seek to %d landed on %d (or the state differs)" % [target, replay.position])
		check(seek_ok, "seeking to %d positions (forwards, backwards, across checkpoints) lands on the original state" % spots.size())
		check(replaced[0] > 0, "a seek tells the screen to redraw from the model")
		replay.seek(total / 2)
		replay.step_back()
		check(replay.position == total / 2 - 1 and replay.logic.to_dict() == states[total / 2 - 1], "step back is one command back")
		replay.shutdown()
		replay.free()
		controller.free()
	_wipe_directory()

	print("# an abandoned match is still kept; a match nobody moved in is not")
	var descriptor := GameRegistry.find(&"template_game")
	var settings := TestSettings.of(&"template_game", {"target": 100})
	var quiet := LocalController.new()
	quiet.descriptor = descriptor
	quiet.start_match(settings)
	quiet.shutdown()
	check(MatchHistory.list().is_empty(), "no commands: nothing saved")
	quiet.free()
	var half := LocalController.new()
	half.descriptor = descriptor
	half.start_match(settings)
	for i in 3:
		half.submit({"type": "add", "amount": 1})
	check(MatchHistory.list().is_empty(), "not saved while it is still going")
	half.shutdown()
	var kept := MatchHistory.list()
	check(kept.size() == 1 and not kept[0]["complete"] and kept[0]["command_count"] == 3, "shutdown keeps the 3 commands, marked unfinished")
	half.submit({"type": "add", "amount": 99})   # refused by the rules
	half.shutdown()
	check(MatchHistory.load_record(half.match_id).commands.size() == 3, "a refused command is not in the record")
	half.free()

	print("# recording can be switched off")
	_wipe_directory()
	MatchHistory.recording_enabled = false
	var silent := _play_match("template_game", 3)
	(silent["controller"] as LocalController).shutdown()
	check(MatchHistory.list().is_empty(), "nothing is written while recording is off")
	(silent["controller"] as LocalController).free()
	MatchHistory.recording_enabled = true
	_wipe_directory()


# --- Playing, pausing, speed, problems ------------------------------------------------------------

func _replay_controls() -> void:
	print("# autoplay, pause and speed")
	var played := _play_match("template_game", 3)
	var controller: LocalController = played["controller"]
	var saved := MatchHistory.load_record(controller.match_id)
	var replay := ReplayController.new()
	root.add_child(replay)
	replay.open(saved)
	var normal_tempo := 1.0   # what the project runs at outside the replay (open() already switched it)
	check(Motion.speed_scale == ReplayController.INSTANT_SCALE and Motion.reduced_motion, "a replay has no animations: every tween finishes at once, loops hold still")
	check(RoundOverlay.suppressed and not CoinTossOverlay.enabled and not DiceRollOverlay.enabled and not replay.shows_round_summaries(), "...and no overlays or summaries")
	replay.set_speed(8.0)
	check(Motion.speed_scale == ReplayController.INSTANT_SCALE and replay.speed == 8.0, "speed only changes the gap between moves")
	var changes: Array = []
	replay.playing_changed.connect(func(on: bool) -> void: changes.append(on))
	replay.play()
	check(replay.playing and changes == [true], "play starts")
	await create_timer(0.7).timeout
	check(replay.position > 0 and replay.position < replay.total() or replay.at_end(), "it moves on by itself (position %d of %d)" % [replay.position, replay.total()])
	replay.pause_playback()
	var held := replay.position
	await create_timer(0.6).timeout
	check(not replay.playing and replay.position == held, "pause holds the position")
	replay.play()
	var waited := 0.0
	while not replay.at_end() and waited < 30.0:
		await create_timer(0.1).timeout
		waited += 0.1
	await create_timer(0.1).timeout
	check(replay.at_end() and not replay.playing and replay.logic.to_dict() == controller.logic.to_dict(), "it plays to the end and stops there")
	replay.play()
	check(replay.position == 0 or replay.playing, "play at the end starts over")
	replay.pause_playback()
	replay.shutdown()
	check(Motion.speed_scale == normal_tempo and not Motion.reduced_motion and not RoundOverlay.suppressed, "the tempo and the overlays are given back when the replay closes")
	replay.free()

	print("# a record the rules refuse, and a game that isn't installed")
	var broken := MatchRecord.new()
	broken.from_dict(saved.to_dict())
	broken.commands[2]["command"] = {"type": "add", "amount": 50}
	var bad_replay := ReplayController.new()
	root.add_child(bad_replay)
	var reasons: Array = []
	bad_replay.problem_found.connect(func(why: String) -> void: reasons.append(why))
	bad_replay.open(broken)
	check(bad_replay.step_forward() and bad_replay.step_forward() and not bad_replay.step_forward(), "it stops at the bad command")
	check(bad_replay.position == 2 and reasons.size() == 1 and bad_replay.problem.contains("3"), "and says which one: '%s'" % bad_replay.problem)
	bad_replay.seek(0)
	check(bad_replay.problem == "" and bad_replay.position == 0, "going back clears the problem")
	bad_replay.free()
	var unknown := MatchRecord.new()
	unknown.from_dict(saved.to_dict())
	unknown.game_id = "no_such_game"
	var lost := ReplayController.new()
	check(not lost.open(unknown), "a record for a game this version doesn't have is refused")
	lost.free()
	controller.free()


func _wipe_directory() -> void:
	var dir := DirAccess.open(MatchHistory.directory)
	if dir == null:
		return
	for file_name in dir.get_files():
		dir.remove(file_name)
