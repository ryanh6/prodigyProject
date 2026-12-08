extends SceneTree
## Renders Otrio frames (needs a display; use xvfb-run):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/otrio/tests/screenshots.gd
## Output goes to <user data folder>/shots_otrio

var out := OS.get_user_data_dir() + "/shots_otrio"
var main: Control


func shot(name: String, wait: float = 0.5) -> void:
	for i in 3:
		await process_frame
	await create_timer(wait).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func screen() -> OtrioScreen:
	return main.game_screen


func settle() -> void:
	for i in 4:
		await process_frame
	while screen() != null and screen().is_animating():
		await process_frame


func play(cell: int, size: int) -> void:
	var game := screen().game
	screen().controller.submit({"type": "place", "player": game.current_player(), "cell": cell, "size": size})
	await settle()


func _init() -> void:
	run.call_deferred()


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	MatchHistory.recording_enabled = false
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false
	await process_frame
	main.select_game(GameRegistry.find(&"otrio"))
	await shot("01_title_picker")
	main._show_options()
	await shot("02_options")
	main.settings.set_value(&"turn_timer", true)
	main._show_title()
	main._start_local_game()
	await settle()
	await shot("03_start", 0.8)
	for move in [[4, 2], [4, 0], [0, 1], [8, 2], [1, 2], [2, 0], [3, 1], [5, 2], [2, 1], [6, 0]]:
		var game := screen().game
		var cell: int = move[0]
		var size: int = move[1]
		if game.phase != OtrioGame.Phase.PLAYING:
			break
		if game.validate({"type": "place", "player": game.current_player(), "cell": cell, "size": size}, -1) != "":
			var legal := game.legal_moves(game.current_colour())
			cell = legal[0][0]
			size = legal[0][1]
		await play(cell, size)
	await shot("04_mid_board")
	# Hover a target space to show the preview ring.
	var s := screen()
	var targets := s.board_view.targets()
	if not targets.is_empty():
		var view := s.board_view.cell_view(targets[0])
		var motion := InputEventMouseMotion.new()
		motion.position = view.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion)
	await shot("05_hover")

	print("# two players")
	main.game_screen.request_leave.emit()
	await process_frame
	main.select_game(GameRegistry.find(&"otrio"))
	main.settings.set_value(SettingsSchema.PLAYERS_KEY, 2)
	main.settings.set_value(&"match_mode", OtrioGame.MODE_ROUNDS)
	main._start_local_game()
	await settle()
	for i in 6:
		var game := screen().game
		var legal := game.legal_moves(game.current_colour())
		var pick: Array = legal[(i * 7) % legal.size()]
		await play(pick[0], pick[1])
	await shot("06_two_players")
	quit(0)
