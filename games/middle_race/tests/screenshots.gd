extends SceneTree
## Renders Middle Race frames (needs a display; use xvfb-run):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/middle_race/tests/screenshots.gd
## Output goes to <user data folder>/shots_middle_race

var out := OS.get_user_data_dir() + "/shots_middle_race"
var main: Control


func shot(name: String) -> void:
	for i in 3:
		await process_frame
	await create_timer(0.4).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func screen() -> MiddleRaceScreen:
	return main.game_screen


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
	main.select_game(GameRegistry.find(&"middle_race"))
	await shot("01_title_picker")
	main._show_options()
	await shot("02_options")
	main._show_title()
	main._start_local_game()
	await create_timer(0.3).timeout
	await shot("03_draft")
	for role in 11:
		screen()._role_squares[role].pressed.emit()
		await process_frame
	await shot("04_first_turn")
	screen()._choose_card(3)
	await shot("05_card_selected")
	screen().movement_duration = 0.05
	screen().reading_pause = 0.05
	screen().ability_intro = 0.05
	screen()._buttons.get_child(0).pressed.emit()
	while screen()._busy:
		await process_frame
	await shot("06_after_move_one_reacts")
	print("done: ", out)
	quit()
