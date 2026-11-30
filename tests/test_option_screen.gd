extends SceneTree
## The options screen: rows built from a game's settings, with explanations, sections, clickable toggle rows,
## indented sub-options and "Reset to defaults":
##   godot --headless --path . --script tests/test_option_screen.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func find_label(node: Node, text: String) -> Label:
	if node is Label and (node as Label).text == text:
		return node
	for child in node.get_children():
		var found := find_label(child, text)
		if found != null:
			return found
	return null

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var options: OptionScreen = load("res://scenes/core/option_screen.tscn").instantiate()
	root.add_child(options)
	var game := GameRegistry.find(&"black_and_white")
	var settings := GameSettings.create(game.settings_schema())
	var changes := [0]
	options.changed.connect(func() -> void: changes[0] += 1)
	options.bind(settings, game)
	await process_frame
	await process_frame

	print("# the look")
	check(options.game_label.text == "Black and White", "the game's name at the top")
	check(options.backdrop.texture != null, "its art behind everything")
	check(options.find_child("Thumb", true, false) == null, "no thumbnail beside the title")
	check(find_label(options.rows, "TURN ORDER") != null, "sections have headings")
	check(find_label(options.rows, "Round 1: a coin toss decides who goes first. When off, Player 2 goes second.") != null, "each option is explained under its name")
	var card := options.card.get_global_rect()
	check(card.size.x <= OptionScreen.CARD_WIDTH + 1.0 and absf(card.get_center().x - options.size.x / 2.0) < 2.0, "the card sits in the middle")
	check(card.size.x >= options.size.x - 60.0 and card.size.y >= options.size.y * 0.75, "and fills the page like a game screen: %s" % card.size)

	print("# toggles")
	var history := options.control_for(&"show_round_history") as CheckButton
	check(history != null and history.button_pressed, "toggles are switches (on by default here)")
	var row := options.row_for(&"show_round_history")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	row.gui_input.emit(click)
	check(not history.button_pressed and not settings.get_bool(&"show_round_history") and changes[0] == 1, "clicking anywhere on the row flips it, and it is saved")

	print("# sub-options")
	check(not options.row_for(&"turn_seconds").visible, "Time per turn hides while the timer is off")
	(options.control_for(&"turn_timer") as CheckButton).button_pressed = true
	await process_frame
	var timer_row := options.row_for(&"turn_timer").get_global_rect()
	var seconds_row := options.row_for(&"turn_seconds")
	check(seconds_row.visible, "and shows when it is on")
	var indent: float = (seconds_row.get_theme_stylebox("panel") as StyleBoxFlat).content_margin_left
	var plain: float = (options.row_for(&"turn_timer").get_theme_stylebox("panel") as StyleBoxFlat).content_margin_left
	check(indent > plain and seconds_row.get_global_rect().position.y > timer_row.position.y, "indented, under its toggle")

	print("# reset")
	options.reset_to_defaults()
	await process_frame
	check(settings.get_bool(&"show_round_history") and not settings.get_bool(&"turn_timer"), "Reset to defaults puts every option back")
	check((options.control_for(&"show_round_history") as CheckButton).button_pressed, "and the switches show it")

	print("# a narrow window")
	root.get_window().size = Vector2i(720, 1280)
	await process_frame
	await process_frame
	check(options.card.get_global_rect().size.x <= options.size.x, "the card fits the width")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
