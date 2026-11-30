extends SceneTree
## Online play with many players, one process per player (see run_net_players_test.sh):
##   godot --headless --path . --script tests/test_net_players.gd -- host <expected> <joining>
##   godot --headless --path . --script tests/test_net_players.gd -- guest <index> <players the match should have>
## `expected` is the player count the host asks for; `joining` is how many guests will
## really show up. Everyone presses Ready and the host presses Start; with fewer guests than
## expected the host just starts with whoever came.

const PORT := 24998
var role := ""
var expected := 4
var joining := 3
var guest_index := 0
var match_players := 0
var main: Control
var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("[%s]  ok   %s" % [role, label])
	else:
		failures += 1
		print("[%s]  FAIL %s" % [role, label])

func wait_until(cond: Callable, seconds: float = 20.0) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	if role == "host":
		expected = int(args[1])
		joining = int(args[2])
	else:
		guest_index = int(args[1])
		match_players = int(args[2])
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.select_game(GameRegistry.find(&"template_game"))

	if role == "host":
		main.settings.set_value(&"player_count", expected)
		main.settings.set_value(&"target", 100)
		main._host_game(PORT)
		check(main.controller is NetworkController, "hosting, expecting %d players" % expected)
		var arrived: bool = await wait_until(func(): return main.controller.connected_count() == joining + 1)
		check(arrived, "%d guests joined and the lobby counts them" % joining)
		check(main.lobby_screen.players_caption.text == "Players: %d / %d" % [joining + 1, expected], "roster text: " + main.lobby_screen.players_caption.text)
		check(not main.controller.can_start_now(), "nothing starts by itself, and the host can't start before anyone is ready")
		await create_timer(0.3).timeout
		main.controller.set_ready(true)
		var everyone: bool = await wait_until(func(): return main.controller.can_start_now())
		check(everyone, "the host can start once every guest and the host are ready")
		check(not main.lobby_screen.start_now_button.disabled, "the Start button is enabled")
		main.lobby_screen.start_now_button.pressed.emit()
	else:
		await create_timer(1.0 + 0.25 * guest_index).timeout   # guests arrive one at a time
		main._join_game("127.0.0.1", PORT)
		await wait_until(func(): return main.controller.lobby_slot >= 0)
		main.controller.set_ready(true)

	var started: bool = await wait_until(func(): return main.game_screen != null)
	check(started, "match started and the game screen was built")
	if not started:
		quit(1); return

	var s: RaceScreen = main.game_screen
	var count := s.game.player_count
	var me: int = s.controller.local_player_id
	print("[%s] PLAYERID %d of %d" % [role, me, count])
	check(me >= 0 and me < count, "my player id (%d) is in range for %d players" % [me, count])
	check(role != "host" or me == 0, "the host is player 0")
	check(s.badges.size() == count, "%d badges on my screen" % count)
	var want := match_players if role == "guest" else (expected if joining >= expected - 1 else joining + 1)
	check(count == want, "everyone agrees on %d players" % want)

	# Play: whoever's turn it is sends a move, until the match is over.
	var moves := 0
	while s.game.phase == RaceGame.Phase.PLAYING:
		if s.game.current_player_id == me:
			var amount := 1 + (s.game.total * 7 + me) % 3
			var command := {"type": "add", "amount": amount}
			if s.game.validate(command, me) != "":
				command["amount"] = 1
			var seq := s.game.sequence
			s.controller.submit(command)
			moves += 1
			await wait_until(func(): return s.game.sequence > seq or s.game.phase != RaceGame.Phase.PLAYING)
		else:
			await create_timer(0.02).timeout
		if not is_instance_valid(main) or main.game_screen == null:
			break
	check(s.game.phase == RaceGame.Phase.MATCH_OVER, "the match ended on this peer")
	check(await wait_until(func(): return s.round_overlay.visible), "result overlay shown")
	print("[%s] moves made by me: %d" % [role, moves])
	await create_timer(0.8).timeout
	print("[%s] RESULT hash=%d total=%d winner=%d seq=%d" % [role, hash(JSON.stringify(s.game.to_dict(), "", true)), s.game.total, s.game.winner_id, s.game.sequence])
	print("[%s] FAILURES: %d" % [role, failures])
	await create_timer(0.5).timeout
	quit(1 if failures > 0 else 0)
