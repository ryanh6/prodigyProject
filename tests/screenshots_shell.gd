extends SceneTree
## Renders the shell screens to PNGs (saved to the user data folder):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script tests/screenshots_shell.gd

func shot(name: String) -> void:
	for i in 3:
		await process_frame
	await create_timer(0.3).timeout
	var image := root.get_viewport().get_texture().get_image()
	image.save_png("user://shell_%s.png" % name)
	print("saved ", name)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false   # screenshots want settled screens, not mid-slide ones
	await process_frame
	await shot("title_2_games")

	main._show_lobby()
	await shot("lobby_card_chess")
	main._show_options()
	await shot("options_card_chess")
	main.select_game(GameRegistry.find(&"template_game"))
	main._show_options()
	await shot("options_template")
	main._show_title()

	# 60 games, as the picker will look one day
	var games: Array[GameDescriptor] = []
	var real := GameRegistry.all()
	for index in 60:
		var game := GameDescriptor.new()
		var source := real[index % real.size()]
		game.id = StringName("fake_%d" % index)
		game.title = "%s %d" % [source.title, index + 1] if index >= real.size() else source.title
		game.description = source.description
		game.tags = source.tags
		game.thumbnail = source.thumbnail if index % 4 != 3 else null   # some without a picture
		game.min_players = 2
		game.max_players = 2 + (index % 4) * 6
		games.append(game)
	main.title_screen.game_chosen.disconnect(main._open_game)   # the fakes can't be played
	main.title_screen.setup(games, &"fake_1")
	await shot("title_60_games")
	main.title_screen.search_edit.text = "chess"
	main.title_screen.search_edit.text_changed.emit("chess")
	await shot("title_search")

	root.get_window().size = Vector2i(720, 1280)
	main.title_screen.search_edit.text = ""
	main.title_screen.search_edit.text_changed.emit("")
	await shot("title_portrait")
	root.get_window().size = Vector2i(1280, 720)

	main.title_screen.game_chosen.connect(main._open_game)
	main.title_screen.setup(GameRegistry.all(), &"card_chess")
	main.select_game(GameRegistry.find(&"card_chess"))
	main._start_local_game()
	await create_timer(0.5).timeout
	await shot("card_chess_draft")
	quit()
