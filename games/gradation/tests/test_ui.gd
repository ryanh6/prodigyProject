extends SceneTree
## Drives the real Main scene with Gradation, hot-seat, using real mouse clicks:
##   godot --headless --path . --script games/gradation/tests/test_ui.gd

var failures := 0
var main: Control

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func wait_until(cond: Callable, seconds: float = 6.0) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()

func screen() -> GradationScreen:
	return main.game_screen

func click_at(position: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event)
		await process_frame

func click_control(control: Control) -> void:
	await click_at(control.get_global_rect().get_center())

func click_overlay() -> void:
	await wait(0.6)
	await click_at(Vector2(200, 200))

func click_summary() -> void:
	var summary: RoundSummaryScreen = main.round_summary_screen
	await wait_until(func(): return summary.visible and summary.is_ready_to_continue(), 10.0)
	await click_at(Vector2(200, 200))
	await wait_until(func(): return not summary.visible)

## Plays the numbers onto the tiles with real clicks on the number cards (each flies onto its tile), then clicks Done.
func number_tiles(numbers: Array) -> void:
	var s := screen()
	await wait_until(func(): return s.numbering.is_open() and s.numbering._picker.visible)
	await wait(0.4)   # let it finish sliding in
	for number in numbers:
		var card: PlayingCard = s.numbering.card_for(int(number))
		await click_at(card.card_global_rect().get_center())
		await wait_until(func(): return not s.numbering.is_animating())
	await click_control(s.numbering.done_button)

func visible_tiles(hand: GradationHandView) -> int:
	var count := 0
	for tile in hand._tiles:
		if tile.modulate.a > 0.5:
			count += 1
	return count

func numbers_shown(hand: GradationHandView) -> Array:
	var shown: Array = []
	for tile in hand._tiles:
		shown.append(tile.number)
	return shown

## Click a tile in the hand on the left, then the slot.
func take_turn(slot: int) -> void:
	var s := screen()
	await wait_until(func(): return not s._busy and s._cover == GradationScreen.Cover.NONE)
	await click_control(s.left_hand.tile_at(slot))
	await click_control(s.my_slot)
	await wait_until(func(): return not s._busy)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# it is in the picker")
	check(GradationGame != null and GameRegistry.find(&"gradation") != null, "Gradation is registered")
	check(GameRegistry.all().has(GameRegistry.find(&"gradation")), "and listed")
	main.title_screen.card_for(&"gradation").pressed.emit()
	check(main.lobby_screen.title_label.text == "Gradation", "clicking it opens its lobby")
	main.settings.set_value(&"coin_toss_first_round", false)
	main.settings.set_value(&"loser_goes_second", true)

	print("# numbering, one player after the other")
	main._start_local_game()
	await process_frame
	await process_frame
	var s := screen()
	check(s != null and s is GradationScreen, "the Gradation screen is up")
	check(await wait_until(func(): return s.numbering.is_open()), "the numbering overlay opens")
	check(s.numbering.title_label.text.begins_with("Player 1"), "Player 1 numbers first: " + s.numbering.title_label.text)
	check(s.numbering.done_button.disabled, "Done waits for seven numbers")
	s.numbering.add_number(9)
	s.numbering.add_number(9)
	check(s.numbering.card_for(9) == null and not s.numbering.can_add(9), "a number can't go in a third time (both its cards are played)")
	s.numbering.add_number(8)
	s.numbering.add_number(8)   # 26 + 8 would pass 30
	check(s.numbering.picked == [8, 9, 9], "a number that would take the total past 30 isn't added")
	check(s.numbering.card_for(8).disabled and not s.numbering.card_for(2).disabled, "so 8 is greyed out, smaller numbers still fit")
	s.numbering.remove_at(2)   # takes back a 9
	check(s.numbering.picked == [8, 9], "clicking a tile takes its number back")
	s.numbering._on_clear()
	check(s.numbering.picked.is_empty() and s.numbering.card_for(9) != null, "Clear puts every card back in the spread")

	print("# a card flies onto its tile and fades away")
	await wait(0.4)   # let the overlay finish sliding in
	var four: PlayingCard = s.numbering.card_for(4)
	await click_at(four.card_global_rect().get_center())
	check(s.numbering.picked == [4] and s.numbering.is_animating(), "clicking a card plays its number, and the card takes off")
	check(four.is_empty() and s.numbering.preview[0].number == -1, "its place in the spread empties; the tile waits for it to land")
	check(await wait_until(func(): return not s.numbering.is_animating()), "the card lands")
	check(s.numbering.preview[0].number == 4, "and the tile shows its number")
	check(await wait_until(func(): return s.numbering._ghosts.is_empty()), "then the card fades away")
	await click_at(s.numbering.preview[0].tile_global_rect().get_center())
	check(s.numbering.picked.is_empty() and s.numbering.is_animating(), "clicking the tile takes the number back: the card flies home")
	check(await wait_until(func(): return not s.numbering.is_animating() and s.numbering._ghosts.is_empty()), "and lands")
	check(four.is_face_up() and not four.disabled, "back in its place in the spread")
	s.numbering._on_random()
	check(s.numbering.picked.size() == 7 and s.numbering.is_animating(), "Random deals seven cards onto the tiles")
	check(await wait_until(func(): return not s.numbering.is_animating() and s.numbering._ghosts.is_empty()), "which land and fade")
	check(s.numbering.preview[6].number == int(s.numbering.picked[6]), "leaving the numbers on the tiles")
	s.numbering._on_clear()
	await number_tiles([9, 0, 5, 3, 5, 1, 7])   # 0 1 3 5 5 7 9
	check(await wait_until(func(): return s.numbering.title_label.text.begins_with("Player 2")), "then Player 2 numbers")
	check(s.numbering.picked.is_empty(), "Player 2 doesn't see Player 1's numbers")
	await number_tiles([0, 2, 2, 4, 4, 6, 8])
	check(await wait_until(func(): return s.game.phase == GradationGame.Phase.PLACING), "round 1 starts")
	check(await wait_until(func(): return not s.numbering.visible), "the numbering overlay goes away")

	print("# playing")
	check(await wait_until(func(): return s._cover == GradationScreen.Cover.INTRO), "the round-1 intro is up")
	await click_overlay()
	check(s._view_id == 0 and numbers_shown(s.left_hand) == [0, 1, 3, 5, 5, 7, 9], "Player 1 sees their tiles lowest to highest")
	check(s.left_hand._tiles[0].color == &"black" and s.left_hand._tiles[3].color == &"white" and s.left_hand._tiles[6].color == &"black",
		"on black, dark, light, white, light, dark, black")
	check(numbers_shown(s.right_hand).count(-1) == 7, "the other side shows no numbers")
	await take_turn(6)   # black 9
	check(s.game.players[0].placed_color == &"black" and s._view_id == 1, "placed; now Player 2's view")
	check(s.status_label.text.contains("black"), "Player 2 is told the colour: " + s.status_label.text)
	check(visible_tiles(s.right_hand) == 6, "Player 1's hand shows six tiles left")
	await take_turn(3)   # white 4
	check(await wait_until(func(): return s.my_slot.number >= 0 and s.opponent_slot.number >= 0), "both tiles turn face up")
	check(s.status_label.text.contains("9") and s.status_label.text.contains("4"), "the status says both numbers: " + s.status_label.text)
	check(s.history._my_numbers[0].text != "" and s.history._their_numbers[0].text != "", "the history shows both numbers")
	await click_summary()
	check(await wait_until(func(): return s.game.round_number == 2), "round 2")

	main._show_title()
	await process_frame
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
