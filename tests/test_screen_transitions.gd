extends SceneTree
## Screens slide when the player moves between them:
##   title -> game ............ down        title -> options ......... left
##   options -> title ......... right       title -> the lobby ..... down
##   the lobby -> game ...... left
##   leaving a match, Back from Play Online, a lost connection -> title: right
##   godot --headless --path . --script tests/test_screen_transitions.gd

var failures := 0
var main: Control
var screens: ScreenManager

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _init() -> void:
	run.call_deferred()

func settle() -> void:
	await wait(ScreenManager.SLIDE_TIME + 0.15)

## True when `screen` is the only full screen showing, resting at the origin.
func only_showing(screen: Control) -> bool:
	for other: Control in [main.title_screen, main.option_screen, main.lobby_screen, main.game_screen]:
		if other != null and other != screen and other.visible:
			return false
	return screen.visible and screen.position == Vector2.ZERO

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	screens = main.screens
	var title: Control = main.title_screen
	var options: Control = main.option_screen
	var lobby: Control = main.lobby_screen

	print("# headless runs swap instantly (so the other tests can click straight away)")
	check(not screens.transitions_enabled, "transitions are off when headless")
	main._show_options()
	check(only_showing(options), "options appears at once")
	main._show_title()
	check(only_showing(title), "...and so does the title")
	screens.transitions_enabled = true

	print("# title -> lobby swipes down (clicking a game)")
	main._open_game(GameRegistry.find(&"card_chess"))
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(title.position.y > 0.0 and title.position.x == 0.0, "the title leaves downwards (y = %.0f)" % title.position.y)
	check(lobby.position.y < 0.0 and lobby.position.x == 0.0, "the lobby drops in from the top (y = %.0f)" % lobby.position.y)
	await settle()
	check(only_showing(lobby), "the lobby rests in place")

	print("# lobby -> options swipes left")
	lobby.request_options.emit()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(lobby.visible and options.visible, "both screens are drawn while moving")
	check(lobby.position.x < 0.0 and lobby.position.y == 0.0, "the lobby leaves to the left (x = %.0f)" % lobby.position.x)
	check(options.position.x > 0.0 and options.position.y == 0.0, "options arrives from the right (x = %.0f)" % options.position.x)
	check(screens._blocker.visible, "clicks are blocked while it moves")
	await settle()
	check(only_showing(options), "options rests in place, the lobby is hidden")
	check(not screens._blocker.visible, "clicks work again")

	print("# options -> lobby swipes right")
	options.request_back.emit()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(options.position.x > 0.0 and options.position.y == 0.0, "options leaves to the right (x = %.0f)" % options.position.x)
	check(lobby.position.x < 0.0 and lobby.position.y == 0.0, "the lobby arrives from the left (x = %.0f)" % lobby.position.x)
	await settle()
	check(only_showing(lobby), "the lobby rests in place")
	lobby.request_back.emit()
	await settle()
	check(only_showing(title), "Back returns to the title")

	print("# title -> lobby again")
	main._show_lobby()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(title.position.y > 0.0 and title.position.x == 0.0, "the title leaves downwards (y = %.0f)" % title.position.y)
	check(lobby.position.y < 0.0 and lobby.position.x == 0.0, "the lobby drops in from the top (y = %.0f)" % lobby.position.y)
	await settle()
	check(only_showing(lobby), "the lobby rests in place")

	print("# the lobby -> in game swipes left")
	main._start_local_game()   # stands in for the online match starting: it starts from the lobby screen
	var game: Control = main.game_screen
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(lobby.position.x < 0.0 and lobby.position.y == 0.0, "the lobby leaves to the left (x = %.0f)" % lobby.position.x)
	check(game.position.x > 0.0 and game.position.y == 0.0, "the game arrives from the right (x = %.0f)" % game.position.x)
	await settle()
	check(only_showing(game), "the game rests in place")

	print("# leaving the match swipes right")
	main._leave_match()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(game.visible and is_instance_valid(game), "the game stays on show while it moves away")
	check(game.position.x > 0.0 and game.position.y == 0.0, "the game leaves to the right (x = %.0f)" % game.position.x)
	check(title.position.x < 0.0 and title.position.y == 0.0, "the title arrives from the left (x = %.0f)" % title.position.x)
	check(main.game_screen == null and main.controller == null, "the controller is already shut down")
	await settle()
	check(only_showing(title), "the title rests in place")
	check(not screens.has_screen(&"game") and not is_instance_valid(game) or game.is_queued_for_deletion(), "the game screen is freed once it is gone")

	print("# Back from the lobby swipes right")
	main._show_lobby()
	await settle()
	lobby.request_back.emit()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(lobby.position.x > 0.0 and lobby.position.y == 0.0, "the lobby leaves to the right (x = %.0f)" % lobby.position.x)
	check(title.position.x < 0.0 and title.position.y == 0.0, "the title arrives from the left (x = %.0f)" % title.position.x)
	await settle()
	check(only_showing(title), "the title rests in place")

	print("# a lost connection swipes right, and the title shows why")
	main._start_local_game()
	await settle()
	game = main.game_screen
	main._on_connection_lost("Host left the match.")
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(game.position.x > 0.0 and title.position.x < 0.0, "the game leaves to the right, the title arrives from the left")
	await settle()
	check(only_showing(title), "the title rests in place")
	check(title.message_label.text == "Host left the match.", "the reason is on the title")

	print("# title -> game swipes down")
	main._start_local_game()
	game = main.game_screen
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(title.position.y > 0.0 and title.position.x == 0.0, "the title leaves downwards (y = %.0f)" % title.position.y)
	check(game.position.y < 0.0 and game.position.x == 0.0, "the game drops in from the top (y = %.0f)" % game.position.y)
	await settle()
	check(only_showing(game), "the game rests in place")

	print("# the pause menu still works on top of a finished slide")
	main._open_pause()
	await main.pause_screen.opened
	check(main.pause_screen.position.y == 0.0 and game.position == Vector2.ZERO, "pause is in, the game has not moved")
	main._leave_match()
	await settle()
	check(only_showing(title) and not main.pause_screen.is_open(), "leaving from the pause menu closes it and lands on the title")

	print("# interrupted slides settle cleanly")
	main._start_local_game()
	await wait(ScreenManager.SLIDE_TIME / 3.0)
	main._leave_match()   # e.g. the connection drops, or the match is left mid-slide
	await settle()
	check(only_showing(title) and not screens._blocker.visible and not screens.has_screen(&"game"), "leaving mid-slide ends on the title, nothing stuck")
	main._start_local_game()
	await wait(ScreenManager.SLIDE_TIME / 3.0)
	main._start_local_game()   # a double click on Start: the first game is replaced
	await settle()
	check(only_showing(main.game_screen) and not screens._blocker.visible, "restarting mid-slide lands on one game")
	main._leave_match()
	await settle()
	check(only_showing(title), "...and leaving works afterwards")
	main._show_options()
	await wait(ScreenManager.SLIDE_TIME / 3.0)
	main._show_lobby()   # a second change before the first has finished
	await settle()
	check(only_showing(lobby) and not screens._blocker.visible, "a new slide takes over from one in progress")
	main._show_title()
	check(only_showing(title), "back to the title")

	print("# every game can be entered and left, also mid-slide")
	for game_descriptor: GameDescriptor in GameRegistry.all():
		main.select_game(game_descriptor)
		main._start_local_game()
		await settle()
		check(only_showing(main.game_screen), "%s: enters" % game_descriptor.id)
		main._leave_match()
		await wait(ScreenManager.SLIDE_TIME / 2.0)
		main._start_local_game()
		await wait(ScreenManager.SLIDE_TIME / 3.0)
		main._leave_match()
		await settle()
		check(only_showing(title) and not screens.has_screen(&"game"), "%s: leaves, even when interrupted" % game_descriptor.id)

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
