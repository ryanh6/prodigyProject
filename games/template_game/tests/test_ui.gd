extends SceneTree
## The real Main scene with the template game at 20 players, driven by real clicks:
##   godot --headless --path . --script games/template_game/tests/test_ui.gd

var failures := 0
var main: Control

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func click_control(control: Control) -> void:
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
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# unlisted games stay out of the picker but can still be played")
	check(main.title_screen.card_for(&"template_game") == null, "the template isn't in the picker")
	var template := GameRegistry.find(&"template_game")
	main.select_game(template)
	check(main.descriptor == template and main.settings.player_count == 4, "selecting it directly works, default 4 players")

	print("# options: a game with a player range offers a players option")
	main._show_options()
	var opts: OptionScreen = main.option_screen
	var players: OptionButton = opts.control_for(&"player_count")
	check(players != null and players.item_count == 19, "players: 2..20 offered (19 choices)")
	check(opts.control_for(&"target") != null and opts.control_for(&"max_step") is SpinBox and opts.control_for(&"random_first_player") is CheckButton, "its own options are generated: a list, a number and a toggle")
	check(opts.game_label.text == "Race to 21", "the screen says which game these options belong to")
	players.select(18); players.item_selected.emit(18)
	check(main.settings.player_count == 20, "choosing the last entry sets 20 players")
	opts.control_for(&"random_first_player").button_pressed = false
	(opts.control_for(&"max_step") as SpinBox).value = 3
	check(not main.settings.get_bool(&"random_first_player"), "toggle written to the settings")
	main._show_title()

	print("# a 20-player hot-seat match, played with real clicks")
	main._start_local_game()
	await process_frame
	await process_frame
	var s: RaceScreen = main.game_screen
	check(s != null and s.visible, "game screen built")
	check(s.badges.size() == 20 and s.roster.get_child_count() == 20, "20 player badges")
	check(s.status_label.text == "Player 1's turn", "status: " + s.status_label.text)
	var distinct := {}
	for badge in s.badges:
		distinct[badge.icon.texture] = true
	check(distinct.size() == 20, "every player has their own icon or colour")

	var turns := 0
	while s.game.phase == RaceGame.Phase.PLAYING and turns < 60:
		turns += 1
		var before := s.game.total
		var pick: Button = null
		for button in s.step_buttons:
			if not button.disabled and pick == null:
				pick = button   # the smallest step: 21 turns, so play wraps round all 20 players
		await click_control(pick)
		check(s.game.total == before + 1, "turn %d: a click advanced the total to %d" % [turns, s.game.total]) if turns <= 2 else null
	check(s.game.phase == RaceGame.Phase.MATCH_OVER, "the match finished after %d clicked turns" % turns)
	check(s.step_buttons.all(func(b: Button) -> bool: return b.disabled), "no step button is enabled after the end")
	check(s.round_overlay.visible and s.status_label.text.ends_with("wins!"), "result shown: " + s.status_label.text)
	var expected_winner := (turns - 1) % 20
	check(s.game.winner_id == expected_winner, "winner is the player who made the last of %d turns (Player %d)" % [turns, expected_winner + 1])

	await wait(0.6)
	await click_control(s.round_overlay)
	await process_frame
	check(main.title_screen.visible and main.game_screen == null, "clicking the result returns to the title and frees the screen")

	print("# the player count is remembered per game")
	check(main.settings_store.settings_for(template).player_count == 20, "the template remembers 20")
	check(main.settings_store.settings_for(GameRegistry.find(&"card_chess")).player_count == 2, "Card Chess is untouched")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
