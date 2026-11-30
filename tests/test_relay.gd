extends SceneTree
## Two-process online test through the WebSocket relay (what a browser uses). See run_relay_test.sh.
##   godot --headless --path . --script tests/test_relay.gd -- host
##   godot --headless --path . --script tests/test_relay.gd -- client
## The host opens a room through main.gd (room server + relay), writes the code to a file, and the
## client joins with it. Both then ready up, the host starts, and each checks the match began.

const CODE_FILE := "/tmp/cc_relay_code.txt"
var role := ""
var main: Control
var failures := 0


func check(condition: bool, label: String) -> void:
	if condition:
		print("[%s]  ok   %s" % [role, label])
	else:
		failures += 1
		print("[%s]  FAIL %s" % [role, label])


func wait_until(cond: Callable, seconds: float = 10.0) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()


func _init() -> void:
	role = OS.get_cmdline_user_args()[0]
	run.call_deferred()


func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	check(NetworkController.use_relay(), "relay transport is selected")
	if role == "host":
		main.select_game(GameRegistry.find(&"black_and_white"))
		main._open_room()
		check(await wait_until(func(): return main.rooms.is_open()), "room opened through the room server")
		check(main.controller is NetworkController, "hosting")
		var f := FileAccess.open(CODE_FILE, FileAccess.WRITE)
		f.store_string(main.rooms.code)
		f.close()
	else:
		await wait_until(func(): return FileAccess.file_exists(CODE_FILE))
		await create_timer(0.3).timeout
		var code := FileAccess.get_file_as_string(CODE_FILE).strip_edges()
		main._join_room(code)
	var network: NetworkController
	await wait_until(func(): return main.controller is NetworkController)
	network = main.controller
	if role == "host":
		check(await wait_until(func(): return network.connected_count() >= 2), "guest joined the host's room")
		network.set_ready(true)
		check(await wait_until(func(): return network.can_start_now()), "host can start once both are ready")
		network.start_now()
	else:
		check(await wait_until(func(): return network.lobby_slot >= 0), "guest was given a seat by the host")
		network.set_ready(true)
	var started: bool = await wait_until(func(): return main.game_screen != null)
	check(started, "match started and game screen built")
	if started:
		var screen = main.game_screen
		check(screen.game != null and screen.game.sequence >= 0, "both sides hold the game")
		check(network.player_count == 2, "two players")
		check(network.local_player_id == (0 if role == "host" else 1), "seat is right (%d)" % network.local_player_id)
	await create_timer(1.0).timeout
	print("[%s] RESULT failures=%d" % [role, failures])
	quit(1 if failures > 0 else 0)
