extends SceneTree
## Room codes end to end, one process per player (see run_rooms_test.sh, which also starts the
## room server). The host clicks a game and gets a code; the guest types it:
##   godot --headless --path . --script tests/test_rooms.gd -- host <code file>
##   godot --headless --path . --script tests/test_rooms.gd -- guest <code file>

var role := ""
var code_file := ""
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
	code_file = args[1]
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var template := GameRegistry.find(&"template_game")
	if role == "host":
		await run_host(template)
	else:
		await run_guest(template)
	print("[%s] FAILURES: %d" % [role, failures])
	await create_timer(0.5).timeout
	quit(1 if failures > 0 else 0)

func run_host(template: GameDescriptor) -> void:
	main.select_game(template)
	main.settings.set_value(&"player_count", 2)
	main.settings.set_value(&"target", 100)
	main.title_screen.game_chosen.emit(template)   # what clicking the game card does
	check(main.screens.current_screen() == &"lobby", "clicking a game opens its lobby")
	var lobby: LobbyScreen = main.lobby_screen
	check(lobby.title_label.text == template.title, "the lobby names the game")
	check(lobby.host_button.visible and not lobby.code_panel.visible, "nothing is hosted until the host button is pressed")
	check(main.controller == null, "no room is open before pressing Host")
	lobby.host_button.pressed.emit()   # what clicking Host Online Game does
	check(not lobby.host_button.visible and lobby.code_panel.visible, "hosting shows the room code panel")
	check(await wait_until(func(): return lobby.copy_button.visible), "a room code appears")
	var code := lobby.code_label.text
	check(code.length() == RoomService.CODE_LENGTH and not code.contains("-"), "the code is %d letters: %s" % [RoomService.CODE_LENGTH, code])
	check(lobby.players_caption.text == "Players: 1 / 2" and lobby.players_row.get_child_count() == 1, "the host sees just themselves on the player strip")

	# The server knows the room.
	var looked_up: Dictionary = await main.rooms.lookup(code)
	check(looked_up["ok"] and looked_up["game"] == "template_game" and int(looked_up["players"]) == 1, "the server lists the room: %s" % str(looked_up.get("reason", "ok")))
	var lower: Dictionary = await main.rooms.lookup(code.to_lower())
	check(lower["ok"], "codes work in lower case too")
	var missing: Dictionary = await main.rooms.lookup("ZZZZ")
	check(not missing["ok"] and String(missing["reason"]).begins_with("No room"), "an unknown code says so: %s" % missing.get("reason", ""))

	var file := FileAccess.open(code_file, FileAccess.WRITE)
	file.store_string(code)
	file.close()

	check(await wait_until(func(): return main.game_screen != null), "the match starts when the guest arrives")
	check(main.controller.local_player_id == 0, "the host is player 1")
	await create_timer(0.5).timeout
	var closed: Dictionary = await main.rooms.lookup(code)
	check(not closed["ok"], "the room closes once the match has started")

func run_guest(template: GameDescriptor) -> void:
	check(await wait_until(func(): return FileAccess.file_exists(code_file) and FileAccess.get_file_as_string(code_file).length() == RoomService.CODE_LENGTH, 30.0), "got the host's code")
	var code := FileAccess.get_file_as_string(code_file)
	main.title_screen.join_edit.text = code.to_lower()
	main.title_screen.join_button.pressed.emit()
	check(main.screens.current_screen() == &"lobby", "joining opens the lobby")
	check(await wait_until(func(): return main.game_screen != null), "joined by code and the match started")
	check(main.controller.local_player_id == 1, "the guest is player 2")
	check(main.descriptor.id == template.id, "the guest plays the host's game")
