extends SceneTree
## Renders real frames and saves PNGs (needs a display; use xvfb-run):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/card_chess/tests/screenshots.gd
## Output goes to <user data folder>/shots

var out := OS.get_user_data_dir() + "/shots"

func shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false   # screenshots want settled screens, not mid-slide ones
	main.settings.set_value(&"coin_toss_first_round", false)
	await shot("01_title")
	main._start_local_game()
	await shot("02_draft_menu_button_on_top")
	var s: CardChessScreen = main.game_screen
	var d := s.draft_screen
	d._on_card_pressed(&"rook"); d._on_card_pressed(&"bishop"); d._on_confirm_pressed()
	d._on_card_pressed(&"knight"); d._on_card_pressed(&"attacker"); d._on_confirm_pressed()
	await create_timer(0.5).timeout
	await shot("03_playing")
	s._on_cell_pressed(Vector2i(2, 4))
	s._on_hand_card_chosen(1, s.left_panel)
	await shot("04_selected")
	s._on_cell_pressed(Vector2i(2, 2))
	await create_timer(0.14).timeout
	await shot("05_mid_move")
	await create_timer(1.2).timeout
	# end the round with a capture
	s.game.board.from_dict({"size": 5, "next_id": 99, "pieces": [
		{"id": 0, "owner": 0, "pos": Vector2i(2, 2)},
		{"id": 2, "owner": 1, "pos": Vector2i(2, 1)}, {"id": 3, "owner": 1, "pos": Vector2i(0, 0)}]})
	s._sync_all(true)
	await process_frame
	s._on_cell_pressed(Vector2i(2, 1))
	s._on_hand_card_chosen(0, s.right_panel)
	s._on_cell_pressed(Vector2i(2, 2))
	await create_timer(2.0).timeout
	await shot("06_round_result")
	s.round_overlay._accept_clicks_after = 0
	s._on_result_continue()
	await create_timer(0.3).timeout
	await shot("07_round2_draft_loser_second")
	# 7x7, then portrait
	main._leave_match()
	main.settings.set_value(&"board_size", 7)
	main._start_local_game()
	await process_frame
	s = main.game_screen
	s.draft_screen.visible = false
	s.game.execute({"type":"draft","own_cards":["rook","bishop"],"opponent_cards":["knight","attacker"]})
	s._sync_all(true)
	await create_timer(0.3).timeout
	await shot("08_board_7x7")
	main._leave_match()
	main.settings.set_value(&"board_size", 5)
	main._start_local_game()
	await process_frame
	s = main.game_screen
	s.draft_screen.visible = false
	s.game.execute({"type":"draft","own_cards":["rook","bishop"],"opponent_cards":["knight","attacker"]})
	s._sync_all(true)
	root.get_window().size = Vector2i(540, 960)
	await create_timer(0.4).timeout
	await shot("09_portrait")
	quit()
