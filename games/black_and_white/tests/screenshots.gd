extends SceneTree
## Renders Black and White frames (needs a display; use xvfb-run):
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script games/black_and_white/tests/screenshots.gd
## Output goes to <user data folder>/shots_bw

var out := OS.get_user_data_dir() + "/shots_bw"
var main: Control

func shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])

func s() -> BlackWhiteScreen:
	return main.game_screen

func click() -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	s().round_overlay._accept_clicks_after = 0
	s().round_overlay._gui_input(e)
	await process_frame

func until(cond: Callable) -> void:
	var t := 0.0
	while not cond.call() and t < 6.0:
		await create_timer(0.05).timeout
		t += 0.05

## Waits for the round summary's animation, then clicks it away.
func click_summary() -> void:
	var summary: RoundSummaryScreen = main.round_summary_screen
	await until(func(): return summary.visible and summary.is_ready_to_continue())
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	summary._gui_input(e)
	await process_frame

func turn(tile: int) -> void:
	await until(func(): return not s()._busy and s()._cover == BlackWhiteScreen.Cover.NONE)
	s()._on_my_tile_chosen(tile)
	s()._on_my_slot_pressed()
	await until(func(): return not s()._busy)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false   # screenshots want settled screens, not mid-slide ones
	await create_timer(0.2).timeout
	main.settings.set_value(&"coin_toss_first_round", false)
	main.title_screen.game_select.select(1)
	main.title_screen.game_select.item_selected.emit(1)
	await shot("01_title_picker")
	main._show_options()
	await shot("02_options")
	main._show_title()
	main._start_local_game()
	await create_timer(0.3).timeout
	await shot("03_round_intro")
	await click()
	await create_timer(0.3).timeout
	await shot("04_my_turn")
	s()._on_my_tile_chosen(5)
	await create_timer(0.3).timeout
	await shot("05_tile_selected")
	s()._on_my_slot_pressed()
	await create_timer(0.2).timeout
	await shot("06_tile_flying")
	await until(func(): return not s()._busy)
	await create_timer(0.3).timeout
	await shot("07_second_player_sees_colour")
	s()._on_my_tile_chosen(7)
	s()._on_my_slot_pressed()
	await until(func(): return main.round_summary_screen.visible)
	await create_timer(0.3).timeout
	await shot("08_round_summary_before")
	await until(func(): return main.round_summary_screen.is_ready_to_continue())
	await shot("08b_round_summary_after")
	await click_summary()
	# a few more rounds so the history strip has something in it
	var plan := [[3, 6], [8, 1], [0, 0], [4, 5]]   # [Player 1's tile, Player 2's tile]
	for entry in plan:
		await until(func(): return not s()._busy and s().game.phase == BlackWhiteGame.Phase.PLACING)
		var first: int = s().game.current_player_id
		await turn(entry[first])
		await turn(entry[1 - first])
		await until(func(): return main.round_summary_screen.visible or s()._cover == BlackWhiteScreen.Cover.MATCH)
		if main.round_summary_screen.visible:
			await click_summary()
	await until(func(): return not s()._busy)
	await create_timer(0.3).timeout
	await shot("09_mid_game_with_history")
	root.get_window().size = Vector2i(540, 960)
	await create_timer(0.6).timeout
	await shot("10_portrait")
	quit()
