extends SceneTree
## A saved match replayed through the real Main scene and each game's real screen: the screen binds
## to a ReplayController, plays every step, redraws on seeks, never shows a secret, takes no input,
## and the shell finds its way back to the history list:
##   godot --headless --path . --script tests/test_replay_screens.gd

var failures := 0
var main: Control
var rng := RandomNumberGenerator.new()


func check(condition: bool, label: String) -> bool:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return condition


func _initialize() -> void:
	rng.seed = 5
	run.call_deferred()


func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	MatchHistory.directory = "user://test_replay_screens_%d" % OS.get_process_id()
	MatchHistory.recording_enabled = true
	await _case("black_and_white", 2)
	await _case("heavy_load_13", 3)
	await _case("template_game", 4)
	await _case("card_chess", 2)
	await _case("middle_race", 8)
	var dir := DirAccess.open(MatchHistory.directory)
	if dir != null:
		for f in dir.get_files():
			dir.remove(f)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _command(game_id: String, logic: GameLogic) -> Dictionary:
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
		"card_chess":
			var cc := logic as CardChessGame
			if cc.phase == CardChessGame.Phase.DRAFT:
				return {"type": "draft", "own_cards": ["rook", "bishop"], "opponent_cards": ["knight", "attacker"]}
			if cc.phase == CardChessGame.Phase.ROUND_OVER:
				return {"type": "next_round"}
			var options: Array = []
			var me := cc.current_player_id
			for piece in cc.board.all_pieces():
				if piece.owner_id != me:
					continue
				for card_index in cc.players[me].hand.size():
					for to in cc.get_legal_moves(me, piece.position, card_index):
						options.append({"type": "move", "from": piece.position, "to": to, "card_index": card_index})
			return options[rng.randi() % options.size()] if not options.is_empty() else {"type": "next_round"}
		"middle_race":
			var actions: Array = (logic as MiddleRaceGame).available_actions()
			return actions[rng.randi() % actions.size()]
		_:
			var race := logic as RaceGame
			return {"type": "add", "amount": mini(1 + rng.randi() % race.settings.get_int(&"max_step"), race.settings.get_int(&"target") - race.total)}


func _record(game_id: String, players: int) -> String:
	var settings := TestSettings.of(StringName(game_id), {})
	settings.set_value(SettingsSchema.PLAYERS_KEY, players)
	var local := LocalController.new()
	local.descriptor = GameRegistry.find(StringName(game_id))
	local.start_match(settings)
	var guard := 0
	var limit := 150 if game_id == "card_chess" else 2000   # random chess can take a very long time to end
	while not local.logic.is_match_over() and guard < limit:
		guard += 1
		local.submit(_command(game_id, local.logic))
	var id := local.match_id
	local.shutdown()
	local.free()
	return id


## A replay is a spectator's view of Black and White: both hands face up (every tile numbered).
func _bw_hidden(s: BlackWhiteScreen) -> bool:
	for hand in [s.left_hand, s.right_hand]:
		if not hand.is_showing_faces():
			return false
		for tile in hand._tiles:
			if tile.number == -1:
				return false
	return true


func _case(game_id: String, players: int) -> void:
	print("# %s, %d players, replayed on its own screen" % [game_id, players])
	var id := _record(game_id, players)
	main.title_screen.request_open_history.emit()
	await process_frame
	check(main.screens.current_screen() == &"history" and main.history_screen.list.get_child_count() >= 1, "the History button lists the saved match")
	var row: Node = main.history_screen.list.get_node_or_null("Row_" + id)
	check(row != null and not (row.get_node("Open") as Button).disabled, "its row is there: %s" % (row.get_node("Open") as Button).text if row else "no row")
	(row.get_node("Open") as Button).pressed.emit()
	await process_frame
	await process_frame
	var replay := main.controller as ReplayController
	if not check(replay != null and main.game_screen != null, "choosing it opens the replay on the game's own screen"):
		return
	check(main.replay_bar.visible and replay.is_spectator() and main.screens.current_screen() == &"game", "the replay bar is up and the game is showing")
	replay.set_speed(8.0)

	var hidden_ok := true
	var no_summary := true
	var no_overlay := true
	var steps := 0
	var bar: ReplayBar = main.replay_bar
	var third := maxi(replay.total() / 3, 1)
	while not replay.at_end() and steps < 5000:
		steps += 1
		if steps == third:
			bar.step_back_button.pressed.emit()   # the real button: one back
			await create_timer(0.15).timeout
			bar.step_button.pressed.emit()
		else:
			replay.step_forward()
		await create_timer(0.07).timeout
		no_summary = no_summary and main.screens.current_screen() == &"game"
		var overlay := main.game_screen.get_node_or_null("%RoundOverlay") as Control
		no_overlay = no_overlay and (overlay == null or not overlay.visible)
		if game_id == "black_and_white":
			hidden_ok = hidden_ok and _bw_hidden(main.game_screen)
		if game_id == "heavy_load_13" and replay.logic.phase == HeavyLoad13Game.Phase.PICKING:
			for seat in players:
				hidden_ok = hidden_ok and main.game_screen._pick_visible(seat)
	check(replay.at_end() and replay.problem == "", "all %d commands played through the screen" % replay.total())
	check(no_summary, "a replay never leaves the table: no round summaries, no end-of-match screens")
	check(no_overlay, "no round intros or results over the table")
	check(hidden_ok, "the screen always showed the spectator view (Black and White: every number; Heavy 13: every pick shown)")
	check(replay.logic.is_match_over() or game_id == "card_chess", "the match ended in the replay")

	# Input: the screen has no seat to act for.
	var before := replay.logic.to_dict()
	main.controller.submit({"type": "next_round"})
	check(replay.logic.to_dict() == before, "nothing a screen submits changes a replay")

	# Seeking redraws the screen without errors, and the slider's range matches.
	bar.restart_button.pressed.emit()
	await create_timer(0.2).timeout
	check(replay.position == 0 and int(bar.slider.value) == 0 and int(bar.slider.max_value) == replay.total(), "restart goes to the start; the slider follows")
	replay.seek(replay.total() / 2)
	await create_timer(0.2).timeout
	check(replay.position == replay.total() / 2 and bar.position_label.text == "%d / %d" % [replay.position, replay.total()], "a seek lands where asked and the label follows")
	if game_id == "black_and_white":
		check(_bw_hidden(main.game_screen), "still every number after a seek")

	# Leaving the replay goes back to the list, and gives the tempo back.
	bar.exit_button.pressed.emit()
	await process_frame
	await process_frame
	check(main.screens.current_screen() == &"history" and main.controller == null and not bar.visible, "Exit returns to the history list")
	check(Motion.speed_scale == 1.0, "the project's tempo is back to normal")
	MatchHistory.delete(id)


func _wait(cond: Callable, seconds: float) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()
