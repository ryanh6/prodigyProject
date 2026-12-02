extends SceneTree
## Drives the real Main scene headlessly:  godot --headless --path . --script games/card_chess/tests/test_ui.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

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

func _init() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))   # start from defaults
	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	print("# title")
	check(main.title_screen.visible and not main.option_screen.visible, "title screen showing")

	print("# options")
	main._show_options()
	var opts: OptionScreen = main.option_screen
	check(opts.visible and opts.control_for(&"board_size") != null, "options show, board size row visible")
	var board_opt: OptionButton = opts.control_for(&"board_size")
	board_opt.select(0); board_opt.item_selected.emit(0)
	var rounds_opt: OptionButton = opts.control_for(&"best_of")
	rounds_opt.select(1); rounds_opt.item_selected.emit(1)
	check(main.settings.get_int(&"best_of") == 3 and main.settings.get_int(&"board_size") == 5, "settings edited in place")
	check(opts.control_for(&"coin_toss_first_round") != null, "turn order options shown")
	check(opts.control_for(&"coin_toss_first_round").button_pressed and opts.control_for(&"loser_goes_second").button_pressed, "both toggles start on")
	opts.control_for(&"coin_toss_first_round").button_pressed = false   # keep the rest of this test deterministic
	check(not main.settings.get_bool(&"coin_toss_first_round") and main.settings.get_bool(&"loser_goes_second"), "toggles write into the settings")
	check(opts.control_for(&"player_count") == null, "a two-player game offers no 'players' option")
	main._show_title()

	print("# local match")
	main._start_local_game()
	await process_frame
	await process_frame
	var screen: CardChessScreen = main.game_screen
	check(screen != null and screen.visible, "game screen created and visible")
	check(screen.draft_screen.visible, "draft overlay up at round start")
	check(screen.draft_screen.is_open() and screen.draft_screen.position.y < 0.0, "draft overlay is dropping in from the top")
	await screen.draft_screen.opened
	check(screen.draft_screen.position.y == 0.0, "draft overlay comes to rest")
	check(screen.status_label.text != "", "status: " + screen.status_label.text)

	# draft through the real draft UI
	var d: DraftScreen = screen.draft_screen
	d._on_card_pressed(&"rook"); d._on_card_pressed(&"bishop")
	check(not d.confirm_button.disabled, "continue enabled after two picks")
	await wait(0.3)
	var picked: CardView = d._card_views[&"rook"]
	check(picked.lift > LiftButton.LIFT * 0.9 and picked.art.scale.x > 1.07 and d._card_views[&"knight"].lift < 1.0, "draft: a picked card pops up, the others stay down (%.0f px)" % picked.lift)
	d._on_confirm_pressed()
	d._on_card_pressed(&"knight"); d._on_card_pressed(&"attacker")
	d._on_confirm_pressed()
	await process_frame
	check(not d.is_open() and d.visible and d.position.y < 0.0, "draft overlay starts sliding up")
	await d.closed
	check(not d.visible and d.position.y == 0.0, "draft overlay closed")
	check(screen.game.phase == CardChessGame.Phase.PLAYING, "playing")
	check(screen.waiting_card_view.card_id == &"jumper", "waiting card shown")
	check(screen.left_panel.hand.card_view(0).card_id == screen.game.players[0].hand[0], "left hand shows player 1's cards")

	print("# layout stays inside the gold frame; bigger waiting card; menu on top")
	var inner: Rect2 = screen._inner_rect()
	var win := Rect2(Vector2.ZERO, screen.size)
	check(win.encloses(inner) and inner.size.x > 900 and inner.size.y > 550, "frame area is %s" % str(inner))
	var piece_tops: float = 99999.0
	for id in screen.board_view._piece_views:
		piece_tops = minf(piece_tops, screen.board_view._piece_views[id].get_global_rect().position.y)
	check(piece_tops >= inner.position.y - 2.0, "tallest piece head stays inside the frame (%d >= %d)" % [int(piece_tops), int(inner.position.y)])
	var info_rect: Rect2 = screen.score_label.get_global_rect().merge(screen.status_label.get_global_rect())
	check(not info_rect.intersects(screen.board_view.get_global_rect()), "score/status text sits above the board")
	var group := screen.left_panel.get_global_rect().merge(screen.right_panel.get_global_rect()).merge(screen.board_view.get_global_rect())
	check(inner.grow(2).encloses(group), "panels + board are inside the frame (%s in %s)" % [str(group), str(inner)])
	check(screen.size == Vector2(1280, 720), "screen is 1280x720 (got %s)" % str(screen.size))
	check(screen.board_view.size.y < 440 and screen.board_view.size.y > 280, "board is about 300-400px (the round visual takes a row at the top), not 515: %s" % str(screen.board_view.size))
	check(screen.waiting_card_view.size.y >= 150, "waiting card is bigger: %s" % str(screen.waiting_card_view.size))
	var gap_left: float = screen.board_view.global_position.x - screen.left_panel.get_global_rect().end.x
	check(gap_left < 120, "characters are close to the board (gap %d px)" % int(gap_left))
	check(screen.pause_button.get_index() > screen.draft_screen.get_index() and screen.pause_button.get_index() > screen.round_overlay.get_index(), "menu button is drawn above the overlays")

	print("# piece views sit on their cells")
	await process_frame
	await process_frame
	var bv: BoardView = screen.board_view
	check(bv._piece_views.size() == 10, "10 piece views")
	var board_rect := Rect2(Vector2.ZERO, bv.size)
	var on_board := true
	for id in bv._piece_views:
		var v: PieceView = bv._piece_views[id]
		var foot := v.position + Vector2(v.size.x / 2.0, v.size.y)
		if not board_rect.grow(bv.size.y * 0.1).has_point(foot):
			on_board = false
	check(on_board, "every piece's feet are within the board (board %s)" % str(bv.size))
	var p := screen.game.board.piece_at(Vector2i(2, 4))
	var pv: PieceView = bv._piece_views[p.id]
	var cell: CellView = bv._cells[Vector2i(2, 4)]
	var cell_center_x: float = bv.cell_grid.position.x + cell.position.x + cell.size.x / 2.0
	check(absf(pv.position.x + pv.size.x / 2.0 - cell_center_x) < 1.0, "piece centred on its cell horizontally")

	print("# cards pop up when selected (real clicks)")
	var card: CardView = screen.left_panel.hand.card_view(1)
	check(not card.disabled and not card.is_queued_for_deletion(), "my card buttons are enabled on my turn")
	await click_control(card)
	await wait(0.3)
	check(screen.selected_card == 1, "clicking a card selects it")
	check(LiftButton.LIFT >= 24.0 and card.lift > LiftButton.LIFT * 0.9, "it pops up prominently (%.0f px)" % card.lift)
	check(card.art.scale.x > 1.07, "and grows a little (x%.2f)" % card.art.scale.x)
	check(card.outline.visible, "with the gold outline, which rises with it")
	check(screen.left_panel.hand.card_view(0).lift < 1.0, "the other card stays down")
	var raised_top: float = (card.art.get_global_transform() * Vector2.ZERO).y
	check(raised_top >= screen.left_panel.name_label.get_global_rect().end.y - 1.0, "the raised card never covers the player's name (visible top %.0f, name ends %.0f)" % [raised_top, screen.left_panel.name_label.get_global_rect().end.y])
	check(raised_top < card.get_global_rect().position.y + PlayingCard.headroom_for_height(170.0) - 20.0, "the card has really risen into its head-room")
	var piece_view: PieceView = bv._piece_views[screen.game.board.piece_at(Vector2i(2, 4)).id]
	await click_control(piece_view)
	check(screen.selected_cell == Vector2i(2, 4), "clicking a piece selects it (real click on the piece)")
	screen.selected_cell = CardChessGame.NO_CELL      # reset, so the next section starts from a clean state
	screen.selected_card = -1
	screen._sync_selection_visuals()
	await wait(0.3)
	check(card.lift < 1.0 and not card.outline.visible, "deselecting puts the card back down")

	print("# play a move through the click handlers")
	screen._on_cell_pressed(Vector2i(2, 4))                       # select piece
	screen._on_hand_card_chosen(1, screen.left_panel)             # attacker
	check(screen.selected_cell == Vector2i(2, 4) and screen.selected_card == 1, "selection recorded")
	screen._on_cell_pressed(Vector2i(2, 2))                       # destination
	check(screen._busy, "screen busy while animating")
	screen._on_cell_pressed(Vector2i(1, 4))                       # ignored while busy
	await wait(1.2)
	check(not screen._busy, "animation queue finished")
	check(screen.game.board.piece_at(Vector2i(2, 2)) != null, "model moved the piece")
	pv = bv._piece_views[p.id]
	var dest: CellView = bv._cells[Vector2i(2, 2)]
	var dest_x: float = bv.cell_grid.position.x + dest.position.x + dest.size.x / 2.0
	check(absf(pv.position.x + pv.size.x / 2.0 - dest_x) < 1.0, "piece view ended on destination cell")
	check(screen.waiting_card_view.card_id == &"attacker", "waiting card is now the played card")
	check(screen.game.current_player_id == 1 and screen.status_label.text.contains("Player 2"), "turn passed: " + screen.status_label.text)

	print("# a capture that ends the round: result overlay, then loser goes second")
	screen.game.board.from_dict({"size": 5, "next_id": 99, "pieces": [
		{"id": 0, "owner": 0, "pos": Vector2i(2, 2)},
		{"id": 2, "owner": 1, "pos": Vector2i(2, 1)}, {"id": 3, "owner": 1, "pos": Vector2i(0, 0)}]})
	screen._sync_all(true)
	await process_frame
	screen._on_cell_pressed(Vector2i(2, 1))
	screen._on_hand_card_chosen(0, screen.right_panel)   # rook
	screen._on_cell_pressed(Vector2i(2, 2))               # captures Player 1's last piece
	await wait(0.9)
	check(not bv._piece_views.has(0), "captured piece view freed")
	check(screen.game.phase == CardChessGame.Phase.ROUND_OVER and screen.game.last_winner_id == 1, "round over, Player 2 won")
	await wait(CardChessScreen.SUMMARY_DELAY + 0.3)
	var summary: RoundSummaryScreen = main.round_summary_screen
	check(summary.visible and not screen.round_overlay.visible, "the round summary is showing (no result overlay)")
	check(not summary.title_label.visible and summary.round_tracker.current_round == 1, "the summary shows round 1 on the round visual, with no title")
	check(summary.seats.size() == 2 and summary.seats[0].icon.texture == main.controller.look.icon(0), "both icons shown, Player 1 (the left panel) first")
	var guard := 0
	while not summary.is_ready_to_continue() and guard < 200:   # the summary's own animation
		guard += 1
		await wait(0.05)
	check(summary.seats[0].position.x < summary.seats[1].position.x, "1v1: the icons stay where they are, nobody is re-ordered")
	check(summary.seats[0].score_label.text == "0" and summary.seats[1].score_label.text == "1", "scores 0 and 1")
	check(screen.game.phase == CardChessGame.Phase.ROUND_OVER, "the next round starts only on the click")
	summary.continue_requested.emit()                      # a click anywhere continues
	await wait(0.3)
	check(not summary.visible and screen.visible, "back on the game screen")
	check(screen.game.phase == CardChessGame.Phase.DRAFT and screen.game.tracker.round_number == 2, "round 2 started")
	check(screen.game.second_player_id == 0 and screen.game.current_player_id == 1, "Player 1 lost, so Player 1 goes second; Player 2 moves first")
	check(screen.draft_screen.visible, "draft overlay up again")
	check(screen.draft_screen.info_label.visible and screen.draft_screen.info_label.text == "Player 1 lost the last round. Player 1 goes second and picks the cards.", "draft explains why: " + screen.draft_screen.info_label.text)
	check(screen.draft_screen.instruction_label.text.begins_with("Player 1:"), "Player 1 now picks the cards: " + screen.draft_screen.instruction_label.text)
	# the Menu button still works on top of the draft overlay
	var seen_pause := [false]
	screen.request_pause.connect(func(): seen_pause[0] = true)
	screen.pause_button.pressed.emit()
	check(seen_pause[0], "menu button works during the draft overlay")

	print("# board sizes + flipped view")
	for sz in [7, 9]:
		bv.configure(sz, false, screen.game.board.throne_cells())
		check(bv._cells.size() == sz * sz and not bv.board_texture.visible, "%dx%d builds %d plain cells" % [sz, sz, sz * sz])
	bv.configure(5, true, screen.game.board.throne_cells())
	check(bv._cells.size() == 25 and bv.board_texture.visible, "5x5 back to artwork")
	var seen := {}
	for pos in bv._cells: seen[pos] = true
	check(seen.size() == 25, "flipped mapping still covers all 25 board cells exactly once")

	print("# portrait layout: both characters along the bottom, cards under the icons")
	root.get_window().size = Vector2i(720, 1280)
	await wait(0.4)
	check(screen.layout.vertical and screen.bottom_row.visible, "portrait: stacked layout (screen %s)" % str(screen.size))
	check(screen.left_panel.get_parent() == screen.bottom_row and screen.right_panel.get_parent() == screen.bottom_row, "both characters live in the bottom row")
	check(screen.waiting_card_view.get_parent() == screen.bottom_row, "waiting card sits between them")
	var lp := screen.left_panel.get_global_rect()
	var rp := screen.right_panel.get_global_rect()
	check(absf(lp.position.y - rp.position.y) < 4.0 and lp.end.x <= rp.position.x, "side by side on the same row")
	check(lp.position.y > screen.board_view.get_global_rect().end.y, "below the board")
	check(screen.left_panel.hand.get_global_rect().position.y + screen.left_panel._hand_headroom >= screen.left_panel.icon.get_global_rect().end.y - roundf(screen.left_panel.icon.size.y * PlayerPanel.HAND_OVERLAP) - 2.0, "cards are tucked under the icon")
	check(screen.get_viewport_rect().encloses(lp) and screen.get_viewport_rect().encloses(rp), "nothing runs off screen")
	check(screen.board_view.portrait, "board rotated for portrait")
	var art: TextureRect = screen.board_view.board_texture
	check(art.pivot_offset.is_equal_approx(art.size / 2.0) and art.size.x > 100, "artwork rotates about its centre (pivot %s, size %s)" % [str(art.pivot_offset), str(art.size)])
	var art_center: Vector2 = art.get_global_transform() * (art.size / 2.0)
	var board_center: Vector2 = screen.board_view.get_global_rect().get_center()
	check(art_center.distance_to(board_center) < 2.0, "artwork stays on the board when rotated (off by %.1f px)" % art_center.distance_to(board_center))
	check(screen.waiting_card_view.size.y < 200, "waiting card keeps its own height in the bottom row (%s)" % str(screen.waiting_card_view.size))
	check(screen.header.get_global_rect().end.y <= screen.board_view.get_global_rect().position.y + 1.0 and not screen.score_label.get_global_rect().intersects(screen.board_view.get_global_rect()), "score text is above the board in portrait")
	root.get_window().size = Vector2i(1280, 720)
	await wait(0.4)
	check(not screen.layout.vertical and screen.layout.get_child(0) == screen.left_panel and not screen.bottom_row.visible, "back to landscape")
	check(screen.waiting_card_view.get_parent() == screen.bottom_bar, "waiting card back under the board")

	print("# pause + leave")
	main._open_pause()
	check(main.pause_screen.visible, "pause overlay on")
	main._leave_match()
	await process_frame
	check(main.title_screen.visible and main.game_screen == null and main.controller == null, "back at title, controller disposed")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
