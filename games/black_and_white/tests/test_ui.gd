extends SceneTree
## Drives the real Main scene with Black and White, hot-seat, using real mouse clicks:
##   godot --headless --path . --script games/black_and_white/tests/test_ui.gd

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

func screen() -> BlackWhiteScreen:
	return main.game_screen

## A real mouse click, delivered the way the engine delivers a player's click.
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
	await wait(0.6)                       # the overlay ignores clicks for a moment, on purpose
	await click_at(Vector2(200, 200))

## True if no tile in this hand shows a number.
func no_numbers_shown(hand: TileHandView) -> bool:
	for tile in hand._tiles:
		if tile.number != -1:
			return false
	return true

func visible_tiles(hand: TileHandView) -> int:
	var count := 0
	for tile in hand._tiles:
		if tile.modulate.a > 0.5:
			count += 1
	return count

## The round summary slides in by itself after a round: wait for its animation to finish (clicks
## are ignored until then), then click it away.
func click_summary() -> void:
	var summary: RoundSummaryScreen = main.round_summary_screen
	await wait_until(func(): return summary.visible and summary.is_ready_to_continue(), 10.0)
	await click_at(Vector2(200, 200))
	await wait_until(func(): return not summary.visible)

## One whole player's move, with real clicks (there is no "pass the device" screen to dismiss):
## click a tile, click the slot.
func take_turn(tile: int) -> void:
	var s := screen()
	await wait_until(func(): return not s._busy and s._cover == BlackWhiteScreen.Cover.NONE)
	await click_control(s.left_hand.tile_for_number(tile))
	await click_control(s.my_slot)
	await wait_until(func(): return not s._busy)

## The shared PlayerPanel look: the tiles (not their head-room) start just above the portrait's bottom edge.
func tucked_under(panel: PlayerPanel) -> bool:
	var icon := panel.icon.get_global_rect()
	var hand := panel.content.get_global_rect()
	var tiles_top: float = hand.position.y + panel._hand_headroom
	var expected: float = icon.end.y - roundf(icon.size.y * PlayerPanel.HAND_OVERLAP)
	return absf(tiles_top - expected) < 3.0 and absf(hand.get_center().x - icon.get_center().x) < 2.0


func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# the shell offers both games and their options")
	var games := GameRegistry.all()
	check(GameRegistry.find(&"card_chess") != null and GameRegistry.find(&"black_and_white") != null, "both games registered")
	var opts: OptionScreen = main.option_screen
	main.title_screen.card_for(&"black_and_white").pressed.emit()
	check(main.descriptor.id == &"black_and_white" and main.lobby_screen.title_label.text == "Black and White", "clicking it opens its lobby")
	main._show_options()
	check(opts.control_for(&"best_of") == null and opts.control_for(&"board_size") == null and opts.control_for(&"coin_toss_first_round") != null, "options: no best-of or board size, but turn order")
	check(opts.control_for(&"show_round_history") != null and opts.control_for(&"show_round_history").button_pressed, "options: 'Show round history' is offered, on by default")
	opts.control_for(&"show_round_history").button_pressed = false
	check(not main.settings.get_bool(&"show_round_history"), "turning it off is saved into the settings")
	opts.control_for(&"show_round_history").button_pressed = true
	check(main.settings.get_bool(&"show_round_history"), "and back on")
	main.title_screen.card_for(&"card_chess").pressed.emit()
	main._show_options()
	check(opts.control_for(&"show_round_history") == null and opts.control_for(&"best_of") != null, "Card Chess's options don't show the history toggle")
	main.title_screen.card_for(&"black_and_white").pressed.emit()
	main._show_title()
	main.settings.set_value(&"coin_toss_first_round", false)
	main.settings.set_value(&"loser_goes_second", true)

	print("# starting a hot-seat match")
	main._start_local_game()
	await process_frame
	await process_frame
	var s := screen()
	check(s != null and s is BlackWhiteScreen and s.visible, "Black and White screen created")
	check(s._cover == BlackWhiteScreen.Cover.INTRO and s.round_overlay.visible, "the round-1 intro is up (hot-seat has no 'pass the device' screen)")
	check(not s.round_overlay.title_label.text.begins_with("Pass the device"), "nothing asks to pass the device: " + s.round_overlay.title_label.text)
	check(s._view_id == 0 and no_numbers_shown(s.right_hand), "Player 1 is the viewer from the start; the other side shows no numbers")
	check(visible_tiles(s.left_hand) == 9 and visible_tiles(s.right_hand) == 9, "both sides show 9 tiles")

	print("# layout: like Card Chess, tiles right under the characters")
	var inner := FrameLayout.inner_rect(s.size, BlackWhiteScreen.FRAME_PADDING)
	check(s.size == Vector2(1280, 720), "screen is 1280x720")
	check(s.left_badge.icon.size.x >= 200 and s.right_badge.icon.size.x >= 200, "characters are big, like Card Chess (%d px)" % int(s.left_badge.icon.size.x))
	var lp := s.left_panel.get_global_rect()
	var rp := s.right_panel.get_global_rect()
	check(inner.grow(3).encloses(lp) and inner.grow(3).encloses(rp), "both panels are inside the gold frame (%s, %s in %s)" % [str(lp), str(rp), str(inner)])
	check(tucked_under(s.left_panel), "my tiles are tucked right under my character")
	check(tucked_under(s.right_panel), "their tiles are tucked right under their character")
	check(absf(s.left_hand.get_global_rect().get_center().x - s.left_badge.get_global_rect().get_center().x) < 2.0, "tiles are centred under the character")
	check(s.left_hand._rows.size() == 2 and s.left_hand._rows[0].get_child_count() == 4 and s.left_hand._rows[1].get_child_count() == 5, "4 white tiles and 5 black tiles")
	check(absf(s.left_hand._rows[0].get_global_rect().position.y - s.left_hand._rows[1].get_global_rect().position.y) < 1.0 and s.left_hand._rows[0].get_global_rect().end.x <= s.left_hand._rows[1].get_global_rect().position.x + 1.0, "all nine tiles on one row: white then black")
	check(absf(lp.position.y - rp.position.y) < 3.0, "both panels line up")
	var gap := s.my_slot.get_global_rect().position.x - lp.end.x
	var gap2 := rp.position.x - s.opponent_slot.get_global_rect().end.x
	check(gap > 24 and gap2 > 24, "the characters are spaced apart, with the slots between (gaps %d and %d px)" % [int(gap), int(gap2)])
	check(s.my_slot.get_global_rect().end.x <= s.opponent_slot.get_global_rect().position.x, "two slots side by side")
	check(s.score_label.get_global_rect().end.y <= s.slots_box.get_global_rect().position.y, "score and status are above the slots")
	var tile: TileView = s.left_hand.tile_for_number(4)
	check(tile.art.size.y > 45 and tile.art.size.y < 125 and absf(tile.art.size.x / tile.art.size.y - TileArt.ASPECT) < 0.02, "tiles are %s: vertical, like cards" % str(tile.art.size))
	check(s.pause_button.get_index() > s.round_overlay.get_index(), "menu button is drawn above the overlay")
	check(s.history.visible, "the round history is shown (setting on)")

	print("# Player 1's turn, with real clicks")
	await click_overlay()
	check(s._cover == BlackWhiteScreen.Cover.NONE and s._view_id == 0 and not s.round_overlay.visible, "intro dismissed by a click; Player 1 is the viewer")
	check(s.left_hand.is_showing_faces() and s.left_hand.tile_for_number(4).picture.texture == TileArt.face(4), "my tiles show their numbers")
	var top_numbers: Array = []
	var bottom_numbers: Array = []
	for t in s.left_hand._rows[0].get_children():
		top_numbers.append(t.number)
	for t in s.left_hand._rows[1].get_children():
		bottom_numbers.append(t.number)
	check(top_numbers == [1, 3, 5, 7] and bottom_numbers == [0, 2, 4, 6, 8], "white tiles 1 3 5 7, then black tiles 0 2 4 6 8")
	check(no_numbers_shown(s.right_hand), "their tiles show colours only")
	var white_top := true
	for t in s.right_hand._rows[0].get_children():
		if t.picture.texture != TileArt.hidden(&"white"):
			white_top = false
	var black_bottom := true
	for t in s.right_hand._rows[1].get_children():
		if t.picture.texture != TileArt.hidden(&"black"):
			black_bottom = false
	check(white_top and black_bottom, "their tiles: four white, then five black")
	check(not s.left_hand.tile_for_number(4).disabled, "my tile buttons are enabled on my turn")

	await click_control(s.left_hand.tile_for_number(5))
	await wait(0.3)
	var five: TileView = s.left_hand.tile_for_number(5)
	check(s.selected_tile == 5, "clicking a tile selects it")
	check(LiftButton.LIFT >= 24.0 and five.lift > LiftButton.LIFT * 0.9, "it pops up prominently (%.0f px)" % five.lift)
	check(five.art.scale.x > 1.07, "and grows a little (x%.2f)" % five.art.scale.x)
	check(s.left_hand.tile_for_number(3).lift < 1.0, "other tiles stay down")
	var five_top: float = (five.art.get_global_transform() * Vector2.ZERO).y
	check(five_top >= s.left_panel.name_label.get_global_rect().end.y + 1.0 and five_top >= five.get_global_rect().position.y - 1.0, "the raised tile stays inside its own head-room, clear of the name (top %.0f, name ends %.0f)" % [five_top, s.left_panel.name_label.get_global_rect().end.y])
	check(s.my_slot._pulse != null, "my slot pulses to show where to click")
	await click_control(five)
	await wait(0.3)
	check(s.selected_tile == -1 and five.lift < LiftButton.LIFT * 0.5 and five.art.scale.x < 1.05, "clicking it again puts it back down (the mouse is still over it, so only a hover-sized lift: %.0f px)" % five.lift)
	var hovered: TileView = s.left_hand.tile_for_number(6)
	hovered._set_hovered(true)
	await wait(0.25)
	check(hovered.lift > 3.0 and hovered.lift < LiftButton.LIFT * 0.8, "hovering raises a tile a little (%.0f px)" % hovered.lift)
	hovered._set_hovered(false)
	await click_control(s.my_slot)
	check(s.game.placed_color[0] == &"", "clicking the slot with nothing selected does nothing")
	await click_control(s.left_hand.tile_for_number(7))
	await click_control(s.left_hand.tile_for_number(4))
	check(s.selected_tile == 4, "choosing another tile switches the selection")
	await click_control(s.my_slot)
	check(s._busy and s.selected_tile == -1, "clicking the slot places it: animation starts, selection clears")
	await wait_until(func(): return not s._busy)
	check(s.game.placed_tile[0] == 4 and s.game.placed_color[0] == &"black", "the game recorded Player 1's black tile")
	check(s.effects_layer.get_child_count() == 0, "the flying tile was cleaned up")
	check(not s.round_overlay.visible and s._cover == BlackWhiteScreen.Cover.NONE, "no 'pass the device' screen between turns")

	print("# Player 2's turn")
	check(s._view_id == 1 and s.left_badge.player_id == 1, "Player 2 is now the viewer, on the left")
	check(s.left_hand.tile_for_number(6).number == 6 and not s.left_hand.tile_for_number(6).disabled, "Player 2 sees and can click their own tiles")
	check(no_numbers_shown(s.right_hand) and visible_tiles(s.right_hand) == 8, "Player 1's tiles: colours only, one fewer (8 left)")
	check(s.right_hand._rows[1].get_child(4).modulate.a < 0.5, "...the missing one is a black tile, at the end of the black row")
	check(s.opponent_slot.has_tile() and s.opponent_slot.art.texture == TileArt.hidden(&"black") and not s.my_slot.has_tile(), "Player 1's slot holds a face-down black tile (colour only)")
	check(s.status_label.text == "Player 1 placed a black tile. Player 2's turn" and s.screen_round_tracker().visible and s.screen_round_tracker().current_round == 1 and s.screen_round_tracker().total_rounds == 9, "status: " + s.status_label.text)
	await click_control(s.left_hand.tile_for_number(6))
	await click_control(s.my_slot)
	var summary: RoundSummaryScreen = main.round_summary_screen
	await wait_until(func(): return summary.visible, 8.0)
	check(s.game.wins == [0, 1] and s.game.last_winner_id == 1, "6 beats 4: Player 2 wins the round")
	check(summary.visible and not s.round_overlay.visible, "the round summary comes up instead of a result overlay")
	check(summary.seats.size() == 2 and summary.seats[0].icon.texture == main.controller.look.icon(0) and summary.seats[1].icon.texture == main.controller.look.icon(1), "it shows both icons, Player 1 first")
	await wait_until(func(): return summary.is_ready_to_continue(), 10.0)
	check(summary.seats[0].position.x < summary.seats[1].position.x, "1v1: the icons stayed where they were, even though Player 2 now leads")
	check(summary.seats[0].score_label.text == "0" and summary.seats[1].score_label.text == "1", "scores 0 and 1")
	check(s.my_slot.art.texture == TileArt.hidden(&"black") and s.opponent_slot.art.texture == TileArt.hidden(&"black"), "both tiles stay face down, both black (4 and 6), no numbers")
	check(s._view_id == BlackWhiteScreen.SPECTATOR and no_numbers_shown(s.left_hand) and no_numbers_shown(s.right_hand), "the result screen shows nobody's numbers")
	check(s.history._my_numbers[0].text == "" and s.history._my_numbers[1].text == "", "no numbers on the history strip while nobody is the viewer")

	print("# round 2: the loser places second")
	await click_summary()
	await wait_until(func(): return s.game.round_number == 2 and not s._busy)
	check(s.game.round_number == 2 and s.game.second_player_id == 0 and s.game.current_player_id == 1, "Player 1 lost, so Player 2 places first")
	check(not summary.visible and s.visible, "a click on the summary brings the game back")
	check(not s.my_slot.has_tile() and not s.opponent_slot.has_tile(), "slots are empty again")
	check(s._view_id == 1 and s.history._my_numbers[0].text == "6", "Player 2 now sees their own number on the strip: 6")
	await click_control(s.left_hand.tile_for_number(0))
	await click_control(s.my_slot)
	await wait_until(func(): return not s._busy)
	await take_turn(7)      # Player 1 answers with 7 (beats 0)
	await wait_until(func(): return summary.visible, 8.0)
	check(s.game.wins == [1, 1], "Player 1 won round 2")
	await click_summary()

	print("# playing to the end through the screen")
	var guard := 0
	while s.game.phase != BlackWhiteGame.Phase.MATCH_OVER and guard < 20:
		guard += 1
		await wait_until(func(): return s._cover == BlackWhiteScreen.Cover.MATCH or (not s._busy and s.game.phase == BlackWhiteGame.Phase.PLACING and s._cover == BlackWhiteScreen.Cover.NONE), 8.0)
		if s._cover == BlackWhiteScreen.Cover.MATCH:
			break
		var first := s.game.current_player_id
		var p0_hand: Array = s.game.hands[0]
		var p1_hand: Array = s.game.hands[1]
		var t_first: int = (p1_hand.max() if first == 1 else p0_hand.min())
		var t_second: int = (p0_hand.min() if first == 1 else p1_hand.max())
		await take_turn(t_first)
		await take_turn(t_second)
		await wait_until(func(): return summary.visible or s._cover == BlackWhiteScreen.Cover.MATCH, 8.0)
		if summary.visible and s._cover != BlackWhiteScreen.Cover.MATCH:
			await click_summary()
	check(s.game.phase == BlackWhiteGame.Phase.MATCH_OVER and s.game.match_winner_id == 1, "Player 2 won the match (%s)" % str(s.game.wins))
	var winners: WinnerScreen = main.winner_screen
	await wait_until(func(): return summary.visible, 4.0)
	check(summary.visible and not winners.visible and summary.title_label.text == "Final scores",
		"the final round summary comes first: " + summary.title_label.text)
	check(not s.round_overlay.visible, "no overlay over the table")
	await click_summary()
	await wait_until(func(): return winners.visible, 4.0)
	check(winners.visible and winners.title_label.text == "Player 2 wins the match!", "winner screen: " + winners.title_label.text)
	check(winners.shown.size() == 1 and winners.shown[0]["seat"] == 1 and winners.shown[0]["place"] == 0, "only the winner, with the gold wreath")
	var line: String = (winners.shown[0]["place_label"] as Label).text
	check(line.begins_with("1st") and line.ends_with("5 - %d" % s.game.wins[0]), "under the winner: " + line)
	await wait_until(func(): return winners.is_ready_to_continue(), 6.0)
	await click_control(winners)
	await wait(0.2)
	check(main.title_screen.visible and main.game_screen == null, "clicking returns to the title screen")

	print("# the overlay-then-tiles bug (online matches start with an intro overlay)")
	main._start_local_game()
	await process_frame
	s = screen()
	await click_overlay()                          # past the round-1 intro
	check(not s.left_hand.tile_for_number(2).disabled, "tiles are enabled on my turn")
	s._show_intro()                                # what an online player sees first
	check(s._cover == BlackWhiteScreen.Cover.INTRO and s.left_hand.tile_for_number(2).disabled, "while the intro is up, nothing is clickable")
	await click_overlay()
	check(s._cover == BlackWhiteScreen.Cover.NONE and not s.left_hand.tile_for_number(2).disabled, "after clicking it away the tiles are clickable again")
	await click_control(s.left_hand.tile_for_number(2))
	check(s.selected_tile == 2, "and a click on a tile selects it")
	main._leave_match()
	await process_frame

	print("# turning the round history off")
	main.settings.set_value(&"show_round_history", false)
	main._start_local_game()
	await process_frame
	s = screen()
	await click_overlay()
	await wait(0.2)
	check(not s.history.visible, "no history strip")
	check(s.score_label.visible and s.score_label.text == "Score 0 - 0", "the score is still shown: " + s.score_label.text)
	inner = FrameLayout.inner_rect(s.size, BlackWhiteScreen.FRAME_PADDING)
	check(inner.grow(3).encloses(s.left_panel.get_global_rect()) and inner.grow(3).encloses(s.right_panel.get_global_rect()), "layout still fits the frame")
	await click_control(s.left_hand.tile_for_number(5))
	await click_control(s.my_slot)
	await wait_until(func(): return not s._busy)
	await click_control(s.left_hand.tile_for_number(2))
	await click_control(s.my_slot)
	await wait_until(func(): return summary.visible, 8.0)
	check(s.game.history.size() == 1 and not s.history.visible, "the game still records rounds, but the strip stays hidden")
	main._leave_match()
	await process_frame
	main.settings.set_value(&"show_round_history", true)

	print("# portrait layout")
	main._start_local_game()
	await process_frame
	s = screen()
	await click_overlay()
	root.get_window().size = Vector2i(720, 1280)
	await wait(0.5)
	var view := Rect2(Vector2.ZERO, s.size)
	check(s.size == Vector2(720, 1280), "screen is 720x1280 (got %s)" % str(s.size))
	check(s.bottom_row.visible and s.left_panel.get_parent() == s.bottom_row and s.right_panel.get_parent() == s.bottom_row, "both characters live in the bottom row")
	lp = s.left_panel.get_global_rect()
	rp = s.right_panel.get_global_rect()
	check(absf(lp.position.y - rp.position.y) < 4.0 and lp.end.x <= rp.position.x, "side by side at the bottom")
	check(lp.position.y > s.slots_box.get_global_rect().end.y - 1.0, "below the two slots")
	check(view.encloses(lp) and view.encloses(rp), "everything is on screen")
	inner = FrameLayout.inner_rect(s.size, BlackWhiteScreen.FRAME_PADDING)
	check(inner.grow(3).encloses(lp) and inner.grow(3).encloses(rp), "inside the frame")
	check(tucked_under(s.left_panel), "tiles still tucked under the character")
	check(s.left_hand._rows[0].get_child_count() == 4 and s.left_hand._rows[1].get_child_count() == 5, "still 4 white and 5 black")
	check(absf(s.left_hand._rows[0].get_global_rect().position.y - s.left_hand._rows[1].get_global_rect().position.y) < 1.0, "still one row in portrait")
	check(s.left_hand.tile_for_number(3).art.size.x >= 28, "tiles are readable: %s" % str(s.left_hand.tile_for_number(3).art.size))
	check(s.score_label.get_global_rect().end.y <= s.slots_box.get_global_rect().position.y, "score above the slots")
	await click_control(s.left_hand.tile_for_number(3))
	check(s.selected_tile == 3, "tiles can be clicked in portrait too")
	root.get_window().size = Vector2i(1280, 720)
	await wait(0.5)
	check(not s.bottom_row.visible and s.left_panel.get_parent() == s.layout, "back to landscape: characters left and right")

	print("# pause + leave")
	main._open_pause()
	check(main.pause_screen.visible, "pause overlay on")
	main._leave_match()
	await process_frame
	check(main.title_screen.visible and main.controller == null, "back at the title screen")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
