extends SceneTree
## Renders Gem Market Exchange frames to the user data folder (needs a display):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/gem_market_exchange/tests/screenshots.gd

func shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("user://gem_%s.png" % name)
	print("saved ", name)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.select_game(GameRegistry.find(&"gem_market_exchange"))
	main._start_local_game()
	for i in 10:
		await process_frame
	await create_timer(1.0).timeout
	var s: GemMarketExchangeScreen = main.game_screen
	var game: GemMarketExchangeGame = s.game
	for i in 5:
		var other := (game.current_player_id() + 3) % 9
		s.controller.submit({"type": "swap", "zone": "player", "index": other})
		await create_timer(0.35).timeout
	await create_timer(0.5).timeout
	await shot("swapping")   # hot-seat: the player up sees their own card, by itself
	s.controller.submit({"type": "swap", "zone": "common", "index": 1} if not game.must_swap_with_player(game.current_player_id()) else {"type": "swap", "zone": "player", "index": (game.current_player_id() + 3) % 9})
	await create_timer(0.12).timeout
	await shot("mid_swap")   # while the swap crosses the table nothing is face up, not even the next player's card
	await create_timer(1.0).timeout
	await shot("next_turn")
	while game.phase == GemMarketExchangeGame.Phase.SWAPPING:
		var other := (game.current_player_id() + 2) % 9
		s.controller.submit({"type": "swap", "zone": "player", "index": other} if game.turn_index % 3 != 0 or game.must_swap_with_player(game.current_player_id()) else {"type": "swap", "zone": "discard", "index": 0})
		await process_frame
	await create_timer(1.6).timeout
	await shot("revealing")
	await create_timer(6.5).timeout
	await shot("revealed")
	quit()
