extends SceneTree
## Renders Equation Tower frames (needs a display; use xvfb-run):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/equation_tower/tests/screenshots.gd
## Output goes to <user data folder>/shots_equation_tower

var out := OS.get_user_data_dir() + "/shots_equation_tower"
var main: Control


func shot(name: String, wait: float = 0.5) -> void:
	for i in 3:
		await process_frame
	await create_timer(wait).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func screen() -> EquationTowerScreen:
	return main.game_screen


func settle() -> void:
	var s := screen()
	for i in 4:
		await process_frame
	while s.is_animating():
		await process_frame


func _init() -> void:
	run.call_deferred()


func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false
	await process_frame
	main.select_game(GameRegistry.find(&"equation_tower"))
	await shot("01_title_picker")
	main._show_options()
	await shot("02_options")
	main._show_title()
	main._start_local_game()
	await settle()
	await shot("03_open", 1.0)
	var s := screen()
	var game := s.game
	s.controller.submit({"type": "buzz", "player": 1})
	await settle()
	await shot("04_declaring")
	var plan: Array = EquationTowerSolver.best_plan(game.stands, game.height, game.target, game.numbers, 2)
	s.controller.submit({"type": "declare", "player": 1, "moves": plan.size() + 1})
	await settle()
	s.controller.submit({"type": "buzz", "player": 2})
	await settle()
	await shot("04b_undercutting")
	s.controller.submit({"type": "declare", "player": 2, "moves": plan.size()})
	await create_timer(0.25).timeout
	await shot("04c_declarer_fading_in", 0.0)
	await settle()
	await shot("05_bidding")
	s.controller.submit({"type": "timeout", "serial": game.clock_serial})
	await settle()
	# pick up a group to show the selection
	var first: Dictionary = plan[0]
	s._on_block_chosen(int(first["stand"]), int(first.get("index", game.stands_model.height(int(first["stand"])) - int(first.get("count", 1)))))
	await shot("06_solving_selected")
	s._selection = {}
	for step in plan:
		var command: Dictionary = step.duplicate()
		command["player"] = 2
		s.controller.submit(command)
		await create_timer(0.12).timeout
		if step == plan[0]:
			await shot("07_mid_flight", 0.0)
		await settle()
	await shot("08_solved", 0.3)
	print("done: ", out)
	quit()
