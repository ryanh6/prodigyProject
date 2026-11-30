extends SceneTree
## Renders Cutline frames to the user data folder (needs a display):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/cutline/tests/screenshots.gd

func shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("user://cutline_%s.png" % name)
	print("saved ", name)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.select_game(GameRegistry.find(&"cutline"))
	main._start_local_game()
	for i in 6:
		await process_frame
	var s: CutlineScreen = main.game_screen
	var game: CutlineGame = s.game
	s.bid_panel.plus5_button.pressed.emit()
	await create_timer(0.3).timeout
	await shot("bid")
	s.controller.submit({"type": "bid", "player": 0, "amount": 5})
	for seat in range(1, 8):
		s.controller.submit({"type": "bid", "player": seat, "amount": seat % 4})
	await create_timer(0.5).timeout
	for seat in [3, 5, 1]:
		s._on_seat_chosen(seat)
	await create_timer(0.3).timeout
	await shot("order")
	s.controller.submit({"type": "set_order", "order": [0, 7, 6, 5, 4, 3, 2, 1]})
	await create_timer(0.5).timeout
	for i in 12:
		var seat := game.current_player_id()
		game.players[seat].hand.sort()
		s.controller.submit({"type": "place", "card": game.players[seat].hand[(i * 3) % game.players[seat].hand.size()], "group": game.legal_groups()[i % game.legal_groups().size()]})
		await process_frame
	await create_timer(0.8).timeout
	s.hand.selected_value = 1
	s._refresh_input()
	await create_timer(0.4).timeout
	await shot("draft")
	while game.phase == CutlineGame.Phase.DRAFTING:
		var seat := game.current_player_id()
		s.controller.submit({"type": "place", "card": game.players[seat].hand[0], "group": game.legal_groups()[0]})
		await process_frame
	await create_timer(2.6).timeout
	await shot("flipping")
	await create_timer(3.5).timeout
	await shot("counting")
	quit()
