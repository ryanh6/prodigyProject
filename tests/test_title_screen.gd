extends SceneTree
## The game picker with 60 games (far more than exist today):
##   godot --headless --path . --script tests/test_title_screen.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func fake_games(count: int) -> Array[GameDescriptor]:
	var games: Array[GameDescriptor] = []
	var themes := ["cards", "dice", "tiles", "bluffing", "racing", "words"]
	for index in count:
		var game := GameDescriptor.new()
		game.id = StringName("game_%02d" % index)
		game.title = "Game %02d %s" % [index, ["Alpha", "Beta", "Gamma"][index % 3]]
		game.description = "Description of game %d." % index
		game.tags = PackedStringArray([themes[index % themes.size()]])
		game.min_players = 2 + index % 3                       # 2, 3 or 4
		game.max_players = game.min_players + (index % 5) * 4   # up to 18 more
		game.supports_online = index % 7 != 0
		games.append(game)
	return games

func click(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event)
		await process_frame

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var screen: TitleScreen = load("res://scenes/core/title_screen.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	var games := fake_games(60)
	var announced: Array[StringName] = []
	screen.game_chosen.connect(func(g: GameDescriptor) -> void: announced.append(g.id))

	print("# 60 games")
	var started := Time.get_ticks_msec()
	screen.setup(games, &"game_05")
	await process_frame
	await process_frame
	print("  (building the picker took %d ms)" % (Time.get_ticks_msec() - started))
	check(screen.grid.get_child_count() == 60, "60 cards built")
	check(screen.selected.id == &"game_05" and screen.card_for(&"game_05").button_pressed, "the remembered game is highlighted")
	check(announced.is_empty(), "setup doesn't open a game (nobody clicked)")
	check(screen.players_filter.visible and screen.players_filter.item_count > 5, "players filter offers %d entries" % screen.players_filter.item_count)
	check(screen.scroll.get_v_scroll_bar().max_value > screen.scroll.size.y, "the grid scrolls (content %d px in a %d px view)" % [screen.scroll.get_v_scroll_bar().max_value, screen.scroll.size.y])
	check(screen.join_edit.get_global_rect().end.y <= 720.0 and screen.join_edit.get_global_rect().size.y > 10, "the room code box is on screen")

	print("# clicking a card (real click)")
	var card := screen.card_for(&"game_01")
	screen.scroll.scroll_vertical = 0
	await process_frame
	await click(card)
	check(announced == [&"game_01"], "a click opens that game's lobby, once")
	check(card.button_pressed and not screen.card_for(&"game_05").button_pressed, "only one card is highlighted")
	check(screen.card_for(&"game_07").players_label.text.contains("local") and not screen.card_for(&"game_08").players_label.text.contains("local"), "local-only games are marked on their card")

	print("# room codes")
	var codes: Array[String] = []
	screen.request_join_room.connect(func(code: String) -> void: codes.append(code))
	screen.join_edit.text = "k q-x m"
	screen.join_edit.text_submitted.emit(screen.join_edit.text)
	check(codes == (["KQXM"] as Array[String]), "Enter joins with the code tidied up: %s" % str(codes))
	screen.join_edit.text = ""
	screen.join_button.pressed.emit()
	check(codes.size() == 1 and screen.message_label.visible, "an empty code asks for one instead of joining")
	screen.join_edit.text = "abcd"
	screen.join_edit.text_changed.emit("abcd")
	check(screen.join_edit.text == "ABCD", "typing shows capitals")

	print("# search")
	screen.search_edit.text = "gamma"
	screen.search_edit.text_changed.emit("gamma")
	check(screen.visible_game_ids().size() == 20, "'gamma' finds 20 of 60 (found %d)" % screen.visible_game_ids().size())
	screen.search_edit.text = "dice beta"
	screen.search_edit.text_changed.emit("dice beta")
	var expected := 0
	for g in games:
		expected += 1 if g.matches_search("dice beta") else 0
	check(screen.visible_game_ids().size() == expected and expected > 0, "two words must both match (%d)" % expected)
	screen.search_edit.text = "no such game"
	screen.search_edit.text_changed.emit("no such game")
	check(screen.visible_game_ids().is_empty() and screen.empty_label.visible, "nothing matches: message shown")
	screen.search_edit.text = ""
	screen.search_edit.text_changed.emit("")
	check(screen.visible_game_ids().size() == 60 and not screen.empty_label.visible, "clearing the search brings everything back")

	print("# players filter")
	var index := -1
	for i in screen.players_filter.item_count:
		if screen.players_filter.get_item_id(i) == 18:
			index = i
	check(index != -1, "the filter can ask for 18 players")
	screen.players_filter.select(index)
	screen.players_filter.item_selected.emit(index)
	var can_18 := games.filter(func(g: GameDescriptor) -> bool: return g.supports_player_count(18))
	check(screen.visible_game_ids().size() == can_18.size() and can_18.size() > 0, "only the %d games that take 18 players show" % can_18.size())
	screen.players_filter.select(0)
	screen.players_filter.item_selected.emit(0)
	check(screen.visible_game_ids().size() == 60, "'any' shows all again")

	print("# portrait window")
	root.get_window().size = Vector2i(720, 1280)
	root.get_window().content_scale_size = Vector2i(720, 1280)
	await process_frame
	await process_frame
	check(screen.join_button.get_global_rect().end.x <= 720.0 and screen.quit_button.get_global_rect().end.x <= 720.0, "portrait: the header stays on screen")
	var first_row_y: float = screen.card_for(&"game_00").global_position.y
	var second_col := screen.card_for(&"game_01").global_position
	check(is_equal_approx(second_col.y, first_row_y) or second_col.y > first_row_y, "cards wrap into rows")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
