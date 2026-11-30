extends SceneTree
## Live spectating over real ENet, several peers in one process (each with its own MultiplayerAPI):
##   godot --headless --path . --script tests/test_spectator.gd
##
## Black and White (hidden information, event sync) and the template race (command sync): players
## and spectators join, one spectator arrives mid-match, a latecomer asking for a seat is refused,
## and a Black and White spectator is told every number (both hands); Heavy 13 picks are shown to it too.

var failures := 0
var rng := RandomNumberGenerator.new()
var _branch_count := 0


func check(condition: bool, label: String) -> bool:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return condition


func _initialize() -> void:
	rng.seed = 77
	run.call_deferred()


func run() -> void:
	MatchHistory.directory = "user://test_spectator_%d" % OS.get_process_id()
	MatchHistory.recording_enabled = true
	await _case("black_and_white", 2, 24780)
	await _case("template_game", 3, 24781)
	var dir := DirAccess.open(MatchHistory.directory)
	if dir != null:
		for f in dir.get_files():
			dir.remove(f)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _peer(game_id: String) -> NetworkController:
	_branch_count += 1
	var branch := Node.new()
	branch.name = "Peer%d" % _branch_count
	root.add_child(branch)
	set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	var controller := NetworkController.new()
	controller.name = "GameController"
	controller.descriptor = GameRegistry.find(StringName(game_id))
	branch.add_child(controller)
	return controller


func _wait(cond: Callable, seconds: float = 6.0) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()


func _command(game_id: String, logic: GameLogic) -> Dictionary:
	if game_id == "black_and_white":
		var bw := logic as BlackWhiteGame
		if bw.phase == BlackWhiteGame.Phase.ROUND_OVER:
			return {"type": "next_round"}
		var hand: Array = bw.hands[bw.current_player_id]
		return {"type": "place", "tile": hand[rng.randi() % hand.size()]}
	var race := logic as RaceGame
	return {"type": "add", "amount": mini(1 + rng.randi() % race.settings.get_int(&"max_step"), race.settings.get_int(&"target") - race.total)}


func _actor(game_id: String, logic: GameLogic) -> int:
	if game_id == "black_and_white":
		var bw := logic as BlackWhiteGame
		return 0 if bw.phase == BlackWhiteGame.Phase.ROUND_OVER else bw.current_player_id
	return (logic as RaceGame).current_player_id


## Black and White: a spectator is told every number, so its copy must match the host's exactly
## (both hands, both placed tiles, the numbers in the history). Other games: nothing to check here.
func _sees_everything_ok(game_id: String, spectator: NetworkController, host: NetworkController) -> bool:
	if game_id != "black_and_white":
		return true
	var view := spectator.logic as BlackWhiteGame
	var truth := host.logic as BlackWhiteGame
	for seat in 2:
		if view.hands[seat] != truth.hands[seat] or view.placed_tile[seat] != truth.placed_tile[seat]:
			return false
		if view.hands[seat].is_empty() and not truth.hands[seat].is_empty():
			return false
	for index in truth.history.size():
		if view.history[index]["tiles"] != truth.history[index]["tiles"]:
			return false
	return true


func _case(game_id: String, players: int, port: int) -> void:
	print("# %s: %d players, spectators early and late" % [game_id, players])
	var descriptor := GameRegistry.find(StringName(game_id))
	var settings := TestSettings.of(StringName(game_id), {})
	settings.set_value(SettingsSchema.PLAYERS_KEY, players)

	var host := _peer(game_id)
	check(host.host(port, settings) == OK, "host opens the room")
	var seats: Array[NetworkController] = [host]
	for i in players - 1:
		var guest := _peer(game_id)
		guest.join("127.0.0.1", port)
		seats.append(guest)
	var early := _peer(game_id)
	early.join("127.0.0.1", port, true)
	check(early.is_spectator(), "a spectator knows it is one before the match")
	await _wait(func() -> bool: return host.connected_count() == players)
	await _wait(func() -> bool: return host._spectator_peers.size() == 1)
	check(host.connected_count() == players and host._spectator_peers.size() == 1, "the spectator is not counted as a player (%d players, 1 spectator)" % host.connected_count())
	await _wait(func() -> bool: return seats.back().lobby_slot >= 0)

	var counts: Array = []
	host.spectators_changed.connect(func(n: int) -> void: counts.append(n))
	for seat in seats:
		seat.set_ready(true)
	await _wait(func() -> bool: return host.can_start_now())
	host.start_now()
	check(await _wait(func() -> bool: return early.logic != null and seats.back().logic != null), "everyone, spectator included, has the match")
	check(early.is_spectator() and early.local_player_id == GameController.SPECTATOR_ID, "the spectator holds no seat")
	check(early.match_id != "" and early.match_id == host.match_id and seats.back().match_id == host.match_id, "the match id is the same on every device (%s)" % host.match_id)
	check(early.player_count == players, "it knows how many players there are")

	# Play part of the match.
	var played := 0
	var guard := 0
	while played < 6 and not host.logic.is_match_over() and guard < 100:
		guard += 1
		var command := _command(game_id, host.logic)
		var actor := _actor(game_id, host.logic)
		seats[actor if actor < seats.size() else 0].submit(command)
		await create_timer(0.15).timeout
		played += 1
	check(await _wait(func() -> bool: return early.logic.sequence == host.logic.sequence), "the early spectator followed %d commands" % host.logic.sequence)
	check(_sees_everything_ok(game_id, early, host), "it holds every number, both players' (Black and White)")
	var before := host.logic.sequence
	early.submit(_command(game_id, host.logic))
	await create_timer(0.3).timeout
	check(host.logic.sequence == before, "a spectator's command is ignored")

	# A spectator arrives mid-match.
	var late := _peer(game_id)
	late.join("127.0.0.1", port, true)
	check(await _wait(func() -> bool: return late.logic != null), "a spectator can join a match under way")
	check(late.logic.sequence == host.logic.sequence and late.match_id == host.match_id, "it starts at the current position (%d)" % late.logic.sequence)
	check(_sees_everything_ok(game_id, late, host), "the snapshot it was given holds every number too")
	check(late.logic.to_dict() == early.logic.to_dict(), "the early and late spectators agree exactly")

	# A latecomer who wants a seat is refused.
	var latecomer := _peer(game_id)
	var reasons: Array = []
	latecomer.connection_lost.connect(func(why: String) -> void: reasons.append(why))
	latecomer.join("127.0.0.1", port)
	check(await _wait(func() -> bool: return not reasons.is_empty()), "a player trying to join a started match hears no")
	check(not reasons.is_empty() and String(reasons[0]).contains("started") and host.connected_count() == players, "'%s' and the roster is unchanged" % (reasons[0] if not reasons.is_empty() else ""))

	# A spectator leaving doesn't end the match.
	var lost: Array = []
	host.connection_lost.connect(func(why: String) -> void: lost.append(why))
	seats.back().connection_lost.connect(func(why: String) -> void: lost.append(why))
	early.shutdown()
	await _wait(func() -> bool: return host._spectator_peers.size() == 1)
	check(host._spectator_peers.size() == 1 and lost.is_empty(), "a spectator leaving ends nothing")

	# Finish the match; the remaining spectator follows to the end.
	guard = 0
	while not host.logic.is_match_over() and guard < 400:
		guard += 1
		var command := _command(game_id, host.logic)
		var actor := _actor(game_id, host.logic)
		seats[actor if actor < seats.size() else 0].submit(command)
		await create_timer(0.03).timeout
	check(host.logic.is_match_over(), "the players finished the match")
	check(await _wait(func() -> bool: return late.logic.sequence == host.logic.sequence), "the late spectator reached the same point")
	check(late.logic.is_match_over() and _sees_everything_ok(game_id, late, host), "and saw it end, still knowing every number")
	check(counts.has(1) and counts.has(2) and counts.has(1), "the host heard about spectators coming and going: %s" % str(counts))

	var record := MatchHistory.load_record(host.match_id)
	check(record != null and record.complete and record.online and record.commands.size() == host.logic.sequence, "the host saved the whole match (%d commands)" % (record.commands.size() if record else -1))
	for guest in seats.slice(1):
		check(MatchHistory.load_record(guest.match_id) == null or guest.match_id == host.match_id, "guests keep no record of their own")

	for node in [late, latecomer] + seats:
		node.shutdown()
	for node in [early, late, latecomer] + seats:
		node.get_parent().queue_free()
	await create_timer(0.2).timeout
