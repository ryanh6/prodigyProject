extends SceneTree
## Live spectating through the real Main scene and each game's real screen: a spectator joins by
## room-style connection (before the match, and late), follows a real online match, never has a
## secret drawn, can't act, and its round summaries close by themselves:
##   godot --headless --path . --script tests/test_spectator_screens.gd

var failures := 0
var rng := RandomNumberGenerator.new()
var _branches := 0


func check(condition: bool, label: String) -> bool:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return condition


func _initialize() -> void:
	rng.seed = 9
	run.call_deferred()


func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 8.0
	MatchHistory.directory = "user://test_spectator_screens_%d" % OS.get_process_id()
	MatchHistory.recording_enabled = false
	await _case("black_and_white", 2, 24790, false)
	await _case("card_chess", 2, 24791, true)
	await _case("heavy_load_13", 3, 24792, true)
	await _case("middle_race", 8, 24793, false)
	Motion.speed_scale = 1.0
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _wait(cond: Callable, seconds: float = 8.0) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()


## The seat that must act next, and the command it submits.
func _next(game_id: String, logic: GameLogic) -> Array:
	match game_id:
		"black_and_white":
			var bw := logic as BlackWhiteGame
			if bw.phase == BlackWhiteGame.Phase.ROUND_OVER:
				return [0, {"type": "next_round"}]
			var hand: Array = bw.hands[bw.current_player_id]
			return [bw.current_player_id, {"type": "place", "tile": hand[rng.randi() % hand.size()]}]
		"card_chess":
			var cc := logic as CardChessGame
			if cc.phase == CardChessGame.Phase.DRAFT:
				return [cc.second_player_id, {"type": "draft", "own_cards": ["rook", "bishop"], "opponent_cards": ["knight", "attacker"]}]
			if cc.phase == CardChessGame.Phase.ROUND_OVER:
				return [0, {"type": "next_round"}]
			var options: Array = []
			var me := cc.current_player_id
			for piece in cc.board.all_pieces():
				if piece.owner_id != me:
					continue
				for card_index in cc.players[me].hand.size():
					for to in cc.get_legal_moves(me, piece.position, card_index):
						options.append({"type": "move", "from": piece.position, "to": to, "card_index": card_index})
			return [me, options[rng.randi() % options.size()] if not options.is_empty() else {"type": "next_round"}]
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
					return [who, {"type": "pick", "player": who, "card": hl.hands[who].pick_random(), "coin": kinds.pick_random()}]
				HeavyLoad13Game.Phase.PLACING:
					var actor := hl.current_actor()
					if hl.can_pass(actor) and rng.randf() < 0.3:
						return [actor, {"type": "pass", "player": actor}]
					return [actor, {"type": "place", "player": actor, "scale": hl.legal_scales(actor).pick_random()}]
				_:
					return [0, {"type": "next_round"}]
		_:
			var race := logic as MiddleRaceGame
			var actions: Array = race.available_actions()
			return [race.action_player(), actions[rng.randi() % actions.size()]]


func _hidden(game_id: String, main: Control) -> bool:
	var screen = main.game_screen
	if screen == null:
		return true
	if game_id == "black_and_white":
		# A Black and White spectator sees everything: both hands face up, never clickable.
		for hand in [screen.left_hand, screen.right_hand]:
			if not hand.is_showing_faces():
				return false
			for tile in hand._tiles:
				if tile.number == -1 or not tile.disabled:
					return false
	if game_id == "heavy_load_13" and screen.game != null and screen.game.phase == HeavyLoad13Game.Phase.PICKING:
		# A spectator sees every pick, as soon as it is locked in.
		for seat in screen.game.player_count:
			if not screen._pick_visible(seat):
				return false
			if screen.game.players[seat].locked and screen.game.players[seat].pick.is_empty():
				return false
	return true


func _watcher(game_id: String, port: int) -> Control:
	_branches += 1
	var branch := Node.new()
	branch.name = "Watcher%d" % _branches
	root.add_child(branch)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	branch.add_child(main)
	# The controller must sit at the same path, relative to its multiplayer root, as the host's.
	set_multiplayer(MultiplayerAPI.create_default_interface(), main.get_path())
	main._use_game(GameRegistry.find(StringName(game_id)))
	main._join_game("127.0.0.1", port, true)
	return main


func _case(game_id: String, players: int, port: int, late_too: bool) -> void:
	print("# %s, %d players: a spectator on the real screen" % [game_id, players])
	var settings := TestSettings.of(StringName(game_id), {})
	settings.set_value(SettingsSchema.PLAYERS_KEY, players)
	var peers: Array[NetworkController] = []
	for index in players:
		_branches += 1
		var branch := Node.new()
		branch.name = "Seat%d" % _branches
		root.add_child(branch)
		set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
		var controller := NetworkController.new()
		controller.name = "GameController"
		controller.descriptor = GameRegistry.find(StringName(game_id))
		branch.add_child(controller)
		if index == 0:
			controller.host(port, settings)
		else:
			controller.join("127.0.0.1", port)
		peers.append(controller)
	var host := peers[0]
	var watcher := _watcher(game_id, port)
	await _wait(func() -> bool: return host.spectator_count() == 1 and host.connected_count() == players)
	check(host.spectator_count() == 1 and host.connected_count() == players, "a spectator and %d players are in the room" % players)
	await _wait(func() -> bool: return peers.back().lobby_slot >= 0)
	for peer in peers:
		peer.set_ready(true)
	await _wait(func() -> bool: return host.can_start_now())
	host.start_now()
	check(await _wait(func() -> bool: return watcher.game_screen != null), "its real game screen opens when the match starts")
	check(watcher.controller.is_spectator() and watcher.controller.match_id == host.match_id, "it is a spectator of match %s" % host.match_id)

	var late: Control = null
	var hidden_ok := true
	var guard := 0
	var limit := 120 if game_id == "card_chess" else 2000
	var steps := 0
	while not host.logic.is_match_over() and guard < limit:
		guard += 1
		var pick := _next(game_id, host.logic)
		peers[pick[0]].submit(pick[1])
		await create_timer(0.04).timeout
		steps += 1
		hidden_ok = hidden_ok and _hidden(game_id, watcher) and (late == null or _hidden(game_id, late))
		if late_too and late == null and steps == 12:
			late = _watcher(game_id, port)
			await _wait(func() -> bool: return late.game_screen != null)
			check(late.game_screen != null and late.controller.logic.sequence <= host.logic.sequence, "a spectator joins mid-match and gets the real screen at once (position %d)" % late.controller.logic.sequence)
	check(guard > 0 and hidden_ok, "after %d commands: the spectator's screen was always right (Black and White: both hands face up; Heavy 13: every pick shown)" % guard)
	var settled := await _wait(func() -> bool: return watcher.controller.logic.sequence == host.logic.sequence, 15.0)
	check(settled, "the spectator caught up with the host (%d)" % host.logic.sequence)
	if late != null:
		check(await _wait(func() -> bool: return late.controller.logic.sequence == host.logic.sequence, 15.0), "so did the late one")

	# It can't act, and the shell never waits for it on a summary.
	var before := host.logic.sequence
	watcher.controller.submit({"type": "next_round"})
	await create_timer(0.2).timeout
	check(host.logic.sequence == before, "a spectator's command changes nothing")
	if host.logic.is_match_over():
		check(await _wait(func() -> bool: return watcher._showing_results or watcher.screens.current_screen() == &"game", 10.0), "it is looking at the results or the table, not stuck on a summary")
	else:
		check(watcher.screens.current_screen() != &"round_summary" or await _wait(func() -> bool: return watcher.screens.current_screen() != &"round_summary", 10.0), "its round summary closes by itself")

	for peer in peers:
		peer.shutdown()
	watcher.controller.shutdown()
	if late != null:
		late.controller.shutdown()
	for node in root.get_children():
		if node.name.begins_with("Seat") or node.name.begins_with("Watcher"):
			node.queue_free()
	await create_timer(0.3).timeout
