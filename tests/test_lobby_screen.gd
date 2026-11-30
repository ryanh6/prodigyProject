extends SceneTree
## The lobby: the big title, the stacked ways to play, Join Game via Code and the player strip along the bottom:
##   godot --headless --path . --script tests/test_lobby_screen.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func settle() -> void:
	for i in 3:
		await process_frame

## The centres of the strip's panels, left to right.
func panel_centres(lobby: LobbyScreen) -> Array[float]:
	var centres: Array[float] = []
	for cell: Control in lobby.players_row.get_children():
		centres.append((cell.get_child(0) as Control).get_global_rect().get_center().x)
	return centres

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await settle()
	var lobby: LobbyScreen = main.lobby_screen
	var game := GameRegistry.find(&"heavy_load_13")
	main.select_game(game)
	main._show_lobby()
	await settle()

	print("# the plain lobby")
	check(lobby.title_label.text == game.title, "the title names the game")
	check(lobby.title_label.get_theme_font_size("font_size") >= 72, "the title is big")
	var title_y := lobby.title_label.get_global_rect().get_center().y
	check(title_y > 120.0 and title_y < 360.0, "the title sits towards the middle of the page (y = %.0f)" % title_y)
	var stacked: Array[Control] = [lobby.play_local_button, lobby.play_bot_button, lobby.host_button, lobby.join_button]
	var labels := stacked.map(func(b: Button) -> String: return b.text)
	check(labels == ["Play Local", "Play vs Bot", "Host Online Game", "Join Game via Code"], "the four ways to play: %s" % str(labels))
	check(stacked.all(func(b: Control) -> bool: return b.is_visible_in_tree()), "all four are showing")
	var tops := stacked.map(func(b: Control) -> float: return b.get_global_rect().position.y)
	var going_down := true
	for i in range(1, tops.size()):
		going_down = going_down and tops[i] > tops[i - 1]
	check(going_down, "they are stacked top to bottom in that order")
	check(lobby.bot_level_option.is_visible_in_tree(), "the bot difficulty sits beside Play vs Bot")
	check(not lobby.code_panel.visible and not lobby.ready_row.visible, "no room is showing yet")

	print("# the player strip, alone")
	check(lobby.players_row.get_child_count() == 1, "just this player on the strip")
	var alone := panel_centres(lobby)
	var middle := lobby.players_row.get_global_rect().get_center().x
	check(alone.size() == 1 and absf(alone[0] - middle) < 2.0, "a lone player stands in the middle (%.0f vs %.0f)" % [alone[0], middle])
	check(lobby.players_box.get_global_rect().end.y <= 720.0 and lobby.players_box.get_global_rect().position.y > 480.0, "the strip runs along the bottom")

	print("# the player strip, filling up")
	lobby.show_hosting()
	lobby.set_room_code("ABCD")
	for count: int in [2, 3, 5, 7]:
		lobby.set_roster(count, 7, 0, false, [], 1)
		await settle()
		var centres := panel_centres(lobby)
		var row := lobby.players_row.get_global_rect()
		var spacing := row.size.x / count
		var even := centres.size() == count
		for i in centres.size():
			even = even and absf(centres[i] - (row.position.x + spacing * (i + 0.5))) < 2.0
		check(even, "%d players are evenly spaced across the strip" % count)
		var fits := true
		for node: Node in lobby.find_children("*", "Control", true, false):
			var control := node as Control
			if control.is_visible_in_tree() and control.get_global_rect().size.y > 0.0:
				fits = fits and control.get_global_rect().end.y <= 721.0 and control.get_global_rect().position.y >= -1.0
		check(fits, "with %d players the whole room fits on the page" % count)
	check(lobby.players_caption.text == "Players: 7 / 7", "the room counts its players")
	check(not lobby.host_button.visible and not lobby.join_button.visible and lobby.ready_row.visible, "in a room: Ready and Start instead of the ways to play")

	print("# Join Game via Code")
	main._show_lobby()
	await settle()
	check(not lobby.join_row.visible, "the code box starts closed")
	lobby.join_button.button_pressed = true
	check(lobby.join_row.visible, "pressing Join Game via Code opens the code box")
	var asked: Array[String] = []
	lobby.request_join_room.connect(func(code: String) -> void: asked.append(code))
	lobby.join_edit.text = ""
	lobby.join_go_button.pressed.emit()
	check(asked.is_empty() and lobby.join_message.visible, "an empty code asks for one")
	lobby.join_edit.text = "ab-cd"
	lobby.join_edit.text_changed.emit("ab-cd")
	check(lobby.join_edit.text == "AB-CD", "codes are shown in capitals")
	lobby.join_go_button.pressed.emit()
	check(asked == ["ABCD"], "Join sends the cleaned-up code: %s" % str(asked))

	print("# a code that leads nowhere comes back to the lobby")
	main._join_failed("No room has that code.", true)
	await settle()
	check(main.screens.current_screen() == &"lobby" and lobby.title_label.text == game.title, "back on the game's lobby")
	check(lobby.join_row.visible and lobby.join_message.text == "No room has that code.", "with the code box open and the reason under it")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
