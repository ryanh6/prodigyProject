extends SceneTree
## Renders Heavy 13 frames (needs a display; use xvfb-run):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/heavy_load_13/tests/screenshots.gd
## Output goes to <user data folder>/shots_heavy_load_13

var out := OS.get_user_data_dir() + "/shots_heavy_load_13"
var main: Control

func shot(name: String) -> void:
	for i in 3:
		await process_frame
	await create_timer(0.4).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)

func screen() -> HeavyLoad13Screen:
	return main.game_screen

func lock(player_card: int, coin: String) -> void:
	var s := screen()
	s._hotseat_ready = s._next_unlocked()
	s._refresh()
	s._card = player_card
	s._coin = coin
	s._refresh()
	s._on_lock_pressed()

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false   # screenshots want settled screens, not mid-slide ones
	await process_frame
	main.select_game(GameRegistry.find(&"heavy_load_13"))
	await shot("01_title_picker")
	main._start_local_game()
	await shot("02_cover")
	var s := screen()
	s._hotseat_ready = 0
	s.round_overlay.dismiss()
	s._cover = HeavyLoad13Screen.Cover.NONE
	s._card = 5
	s._coin = "rainbow"
	s._refresh()
	await shot("03_picking")
	lock(5, "rainbow")
	var picks := [[3, "red"], [6, "blue"], [3, "green"], [1, "rainbow"], [5, "red"], [0, "blue"]]
	for pick in picks:
		lock(pick[0], pick[1])
	await shot("04_revealed")
	# play a few rounds quickly to build up the scales, with a collapse
	for round in 3:
		while s.game.phase == HeavyLoad13Game.Phase.PLACING:
			var actor := s.game.current_actor()
			var scale := s.game.legal_scales(actor)[0]
			s.controller.submit({"type": "place", "player": actor, "scale": scale})
		await shot("05_round_%d_done" % (round + 1))
		if round == 2:
			break
		s.controller.submit({"type": "next_round"})
		s._hotseat_ready = -1
		var cards := [[2, "green"], [4, "green"], [6, "red"], [1, "blue"], [3, "blue"], [5, "green"], [0, "red"]]
		for p in 7:
			lock(cards[p][0] + round, cards[p][1])
	print("done: ", out)
	quit()
