extends SceneTree
## Two-process online test.  Run one of each (see run_net_test.sh):
##   godot --headless --path . --script tests/test_net.gd -- host
##   godot --headless --path . --script tests/test_net.gd -- client

const PORT := 24999
## CC_TRANSPORT=relay: play through tools/room_server.py's relay instead of a direct ENet connection
## (tests/run_relay_test.sh starts the server).
const CODE_FILE := "/tmp/cc_relay_code.txt"
var relay := OS.get_environment("CC_TRANSPORT") == "relay"
var role := ""
var mode := "classic"   # "classic": Player 2 goes second, scripted game.  "coin": coin toss decides.
var main: Control
var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("[%s]  ok   %s" % [role, label])
	else:
		failures += 1
		print("[%s]  FAIL %s" % [role, label])

func wait_until(cond: Callable, seconds: float = 8.0) -> bool:
	var waited := 0.0
	while not cond.call() and waited < seconds:
		await create_timer(0.05).timeout
		waited += 0.05
	return cond.call()

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	if args.size() > 1:
		mode = args[1]
	run.call_deferred()

## The lobby, the way players use it: everyone presses Ready, then the host presses Start.
func ready_up() -> void:
	# (joining by room code looks the room up first, so the controller appears a moment later)
	await wait_until(func(): return main.controller is NetworkController)
	var network := main.controller as NetworkController
	if role == "host":
		network.set_ready(true)
		check(await wait_until(func(): return network.can_start_now()), "host can start once the guest and the host are ready")
		network.start_now()
	else:
		await wait_until(func(): return network.lobby_slot >= 0)
		network.set_ready(true)


func screen() -> CardChessScreen:
	return main.game_screen

func play(from: Vector2i, card_index: int, to: Vector2i) -> void:
	# exactly what mouse clicks would do, once the screen is idle and it is my turn
	await wait_until(func(): return not screen()._busy and screen().game.current_player_id == screen().local_player_id)
	var panel: CardChessPlayerPanel = screen().left_panel   # left panel is always "me"
	screen()._on_cell_pressed(from)
	screen()._on_hand_card_chosen(card_index, panel)
	screen()._on_cell_pressed(to)

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)   # real clicks are placed in window coordinates
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame

	if role == "host":
		# the guest is NOT told which game: it must follow the host
		main.select_game(GameRegistry.find(&"black_and_white" if mode == "bw" else &"card_chess"))
		main.settings.set_value(&"coin_toss_first_round", mode == "coin")   # the host's settings decide
		if relay:
			# through the room server's WebSocket relay, the way a browser plays
			main._open_room()
			check(await wait_until(func(): return main.rooms.is_open()), "room opened through the relay")
			var code_file := FileAccess.open(CODE_FILE, FileAccess.WRITE)
			code_file.store_string(main.rooms.code)
			code_file.close()
		else:
			main._host_game(PORT)
		check(main.controller is NetworkController, "hosting")
	else:
		if relay:
			await wait_until(func(): return FileAccess.file_exists(CODE_FILE))
			await create_timer(0.3).timeout
			main._join_room(FileAccess.get_file_as_string(CODE_FILE).strip_edges())
		else:
			await create_timer(0.8).timeout
			main._join_game("127.0.0.1", PORT)
	await ready_up()

	var started: bool = await wait_until(func(): return main.game_screen != null)
	check(started, "match started and game screen built")
	if not started:
		quit(1); return

	if mode == "bw":
		await run_bw_mode()
		return

	var s := screen()
	check(s.local_player_id == (0 if role == "host" else 1), "local player id is %d" % s.local_player_id)
	check(s._flipped == (role == "client"), "board flipped only for the guest")
	check(s.left_panel.player_id == s.local_player_id, "my panel is on the left")

	if mode == "coin":
		await run_coin_mode(s)
		return

	# Player 2 (the guest) drafts through the real draft UI; the host only waits.
	if role == "client":
		check(s.draft_screen.visible and s.draft_screen.cards_box.visible, "guest sees the card picker")
		var d := s.draft_screen
		d._on_card_pressed(&"rook"); d._on_card_pressed(&"bishop"); d._on_confirm_pressed()
		d._on_card_pressed(&"knight"); d._on_card_pressed(&"attacker"); d._on_confirm_pressed()

	check(await wait_until(func(): return s.game.phase == CardChessGame.Phase.PLAYING and not s._busy), "draft reached both peers")
	check(await wait_until(func(): return not s.draft_screen.visible), "draft overlay closed")
	if role == "host":   # (the guest may already have seen the host's first move by now)
		check(s.game.players[0].hand == [&"knight", &"attacker"] and s.game.players[1].hand == [&"rook", &"bishop"], "hands as drafted")

	# sequence: 1 = draft, then moves: host, guest, host, guest
	if role == "host":
		await play(Vector2i(2, 4), 1, Vector2i(2, 2))         # attacker forward two
		await wait_until(func(): return s.game.sequence >= 3 and not s._busy)
		await play(Vector2i(2, 2), 1, Vector2i(2, 0))         # jumper over the rook onto the throne
		await wait_until(func(): return s.game.sequence >= 5 and not s._busy)
	else:
		await wait_until(func(): return s.game.sequence >= 2 and not s._busy)
		await play(Vector2i(2, 0), 0, Vector2i(2, 1))
		await wait_until(func(): return s.game.sequence >= 4 and not s._busy)
		await play(Vector2i(1, 0), 0, Vector2i(1, 1))
		await wait_until(func(): return s.game.sequence >= 5 and not s._busy)

	# Host held the throne through the guest's turn: the round ends on both peers.
	check(await wait_until(func(): return s.game.phase == CardChessGame.Phase.ROUND_OVER and not s._busy), "round ended on this peer")
	check(s.game.last_winner_id == 0 and s.game.tracker.rounds_won == [1, 0], "player 1 won the round, score 1-0")
	check(s.game.sequence == 5, "five accepted commands (got %d)" % s.game.sequence)
	var summary: RoundSummaryScreen = main.round_summary_screen
	check(await wait_until(func(): return summary.visible, 10.0), "round summary shown on this peer")
	check(summary.round_tracker.current_round == 1 and summary.seats.size() == 2, "it is the Round 1 summary for two players")
	var expected := "You win the round!" if role == "host" else "Player 1 wins the round!"
	check(s.status_label.text == expected, "status text: '%s'" % s.status_label.text)
	check(s.score_label.text == ("Score 1 - 0" if role == "host" else "Score 0 - 1"), "score shown from my side: " + s.score_label.text)
	check(s.board_view._piece_views.size() == 10, "10 piece views, none leaked or lost (got %d)" % s.board_view._piece_views.size())

	# Only the host (Player 1) continues; the guest's summary says so, ignores clicks, and closes by
	# itself once the host has continued. Both peers move to a fresh draft.
	if role == "host":
		await wait_until(func(): return summary.is_ready_to_continue(), 10.0)
		check(summary.hint_label.text == RoundSummaryScreen.CONTINUE_HINT, "host's summary invites a click")
		summary.continue_requested.emit()
	else:
		await wait_until(func(): return summary.is_ready_to_continue(), 10.0)
		check(summary.hint_label.text.begins_with("Waiting for Player 1"), "guest's summary says it is waiting for Player 1: " + summary.hint_label.text)
		# (Over a slower link the host may already have continued, closing this summary; then there is
		# nothing left to click. Only a summary that is still up must ignore the click.)
		var still_up: bool = summary.visible and main._early_continue_serial < 0   # (the host hasn't continued yet)
		summary._gui_input(_click())
		check(not still_up or (summary.visible and s.game.phase == CardChessGame.Phase.ROUND_OVER), "a guest's click does not continue")
	check(await wait_until(func(): return s.game.phase == CardChessGame.Phase.DRAFT and s.game.tracker.round_number == 2 and not s._busy), "round 2 draft on this peer")
	check(await wait_until(func(): return main.screens.current_screen() == &"game", 8.0), "the summary closed on this peer, with only the host clicking")
	check(s.draft_screen.visible and not s.round_overlay.visible, "draft overlay shown for round 2, result overlay gone")
	check(s.game.second_player_id == 1 and s.game.turn_order_reason == &"round_loser", "the loser (guest) goes second")
	if role == "host":
		check(s.draft_screen.waiting_label.visible and not s.draft_screen.cards_box.visible, "host sees 'waiting', not the picker")
	else:
		check(s.draft_screen.cards_box.visible and not s.draft_screen.waiting_label.visible, "guest sees the picker")

	# Guest sends a command that isn't allowed right now; the host rejects it and
	# pushes a full snapshot back, which the guest's screen redraws from.
	if role == "client":
		var resynced := [false]
		s.controller.state_replaced.connect(func(): resynced[0] = true)
		s.controller.submit({"type": "move", "from": Vector2i(0, 0), "to": Vector2i(0, 1), "card_index": 0})
		check(await wait_until(func(): return resynced[0]), "rejected command -> snapshot received (resync)")
		check(s.game.sequence == 6 and s.draft_screen.visible, "state intact after resync")

	await create_timer(0.6).timeout
	print("[%s] RESULT hash=%d seq=%d" % [role, hash(JSON.stringify(s.game.to_dict(), "", true)), s.game.sequence])

	if role == "client":
		await create_timer(0.3).timeout
		main._leave_match()        # guest leaves; host should notice
		check(main.title_screen.visible, "guest back at title")
		await create_timer(0.5).timeout
	else:
		var noticed: bool = await wait_until(func(): return main.title_screen.visible, 6.0)
		check(noticed, "host noticed the disconnect and returned to title")
		check(main.title_screen.message_label.text.contains("disconnected"), "host shows message: " + main.title_screen.message_label.text)

	print("[%s] FAILURES: %d" % [role, failures])
	quit(1 if failures > 0 else 0)


func run_coin_mode(s: CardChessScreen) -> void:
	check(s.game.turn_order_reason == &"coin_toss", "turn order reason is the coin toss")
	var second := s.game.second_player_id
	print("[%s] SECOND %d" % [role, second])
	var i_pick := s.local_player_id == second
	# (the other peer may already have drafted and closed the overlay, so look at what it was told to do)
	check(s.draft_screen._interactive == i_pick, "the card picker is offered only to the second player (me=%s)" % str(i_pick))
	check(s.draft_screen.info_label.text.begins_with("Coin toss!"), "draft explains the toss: " + s.draft_screen.info_label.text)
	if i_pick:
		var d := s.draft_screen
		d._on_card_pressed(&"rook"); d._on_card_pressed(&"bishop"); d._on_confirm_pressed()
		d._on_card_pressed(&"knight"); d._on_card_pressed(&"attacker"); d._on_confirm_pressed()
	check(await wait_until(func(): return s.game.phase == CardChessGame.Phase.PLAYING and not s._busy), "draft reached both peers")
	check(s.game.current_player_id == 1 - second, "the first player is the one who did not lose the toss")
	check(s.game.players[second].hand == [&"rook", &"bishop"], "the second player got their own picks")
	await create_timer(0.6).timeout
	print("[%s] RESULT hash=%d seq=%d" % [role, hash(JSON.stringify(s.game.to_dict(), "", true)), s.game.sequence])
	if role == "client":
		await create_timer(0.3).timeout
		main._leave_match()
		await create_timer(0.5).timeout
	else:
		await wait_until(func(): return main.title_screen.visible, 6.0)
	print("[%s] FAILURES: %d" % [role, failures])
	quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------------------------------------
# Black and White: hidden information over the network
# ---------------------------------------------------------------------------------------------

func bw() -> BlackWhiteScreen:
	return main.game_screen as BlackWhiteScreen

func no_numbers(hand: TileHandView) -> bool:
	for tile in hand._tiles:
		if tile.number != -1:
			return false
	return true

## A real mouse click at a screen position, delivered the way the engine delivers a player's click.
func _click() -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	return event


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

func dismiss_overlay() -> void:
	await create_timer(0.6).timeout          # the overlay ignores clicks for a moment, on purpose
	await click_at(Vector2(300, 300))

## What both peers are allowed to agree on: everything except tile numbers.
func public_hash(g: BlackWhiteGame) -> int:
	var hist := []
	for e in g.history:
		hist.append([e["round"], e["first_player_id"], e["colors"].map(func(c): return String(c)), e["winner_id"]])
	var d := {"phase": int(g.phase), "round": g.round_number, "cur": g.current_player_id, "second": g.second_player_id,
		"wins": g.wins, "ties": g.ties, "bl": g.black_left, "wl": g.white_left,
		"pc": g.placed_color.map(func(c): return String(c)), "hist": hist, "seq": g.sequence,
		"reason": String(g.turn_order_reason), "last": g.last_winner_id}
	return hash(JSON.stringify(d, "", true))

## Waits until the tile can actually be clicked (its button is enabled), then clicks it and the slot.
func place_when_ready(tile: int) -> void:
	var button: TileView = bw().left_hand.tile_for_number(tile)
	check(await wait_until(func(): return not button.disabled and bw()._cover == BlackWhiteScreen.Cover.NONE, 6.0), "[%s] tile %d becomes clickable on my turn" % [role, tile])
	await click_control(button)
	await click_control(bw().my_slot)
	await wait_until(func(): return not bw()._busy)

func run_bw_mode() -> void:
	var s := bw()
	check(s != null and main.descriptor.id == &"black_and_white", "this peer is playing Black and White (the guest followed the host's choice)")
	check(s.local_player_id == (0 if role == "host" else 1), "local player id is %d" % s.local_player_id)
	check(s.game.viewer_id == (-1 if role == "host" else 1), "the host's game knows everything; the guest's is limited to player 1 (viewer %d)" % s.game.viewer_id)
	var me: int = s.local_player_id
	var them := 1 - me

	check(await wait_until(func(): return s._cover == BlackWhiteScreen.Cover.INTRO), "round 1 intro overlay shown")
	check(s.round_overlay.detail_label.text == ("You place first." if role == "host" else "Player 1 places first."), "it says who goes first: " + s.round_overlay.detail_label.text)
	await dismiss_overlay()

	# [host's tile, guest's tile] per round; the order of play follows the rules
	var plan := [[5, 6], [3, 8], [0, 0], [7, 4]]
	for r in plan.size():
		var mine: int = plan[r][me]
		await place_when_ready(mine)
		var summary: RoundSummaryScreen = main.round_summary_screen
		check(await wait_until(func(): return summary.visible, 10.0), "round %d resolved on this peer (summary shown)" % (r + 1))
		check(no_numbers(s.right_hand) and not no_numbers(s.left_hand), "round %d: their row shows colours only, mine shows my numbers" % (r + 1))
		if r < plan.size() - 1:
			if role == "host":
				await wait_until(func(): return summary.is_ready_to_continue(), 10.0)
				summary.continue_requested.emit()   # the host clicks to continue
			await wait_until(func(): return s.game.round_number == r + 2 and s.game.phase == BlackWhiteGame.Phase.PLACING and not s._busy, 8.0)
			check(await wait_until(func(): return main.screens.current_screen() == &"game", 8.0), "round %d: the summary closed on this peer (only the host clicked)" % (r + 1))

	check(s.game.wins == [1, 2] and s.game.ties == 1, "after 4 rounds: host 1 win, guest 2 wins, 1 tie (got %s, %d ties)" % [str(s.game.wins), s.game.ties])
	check(s.game.history.size() == 4 and s.game.phase == BlackWhiteGame.Phase.ROUND_OVER, "four rounds recorded; waiting to continue")
	check(s.game.turn_order_reason == &"unchanged" and s.game.second_player_id == 0, "a tie left the order alone (guest still places first)")

	# --- secrets ---
	check(s.game.hands[me].size() == 5, "I still hold 5 tiles of my own")
	check(s.game.hands[me] == ([1, 2, 4, 6, 8] if role == "host" else [1, 2, 3, 5, 7]), "and they are the right ones: " + str(s.game.hands[me]))
	if role == "guest" or role == "client":
		check(s.game.hands[them].is_empty(), "GUEST: the host's tile numbers are not in the guest's game")
		check(s.game.placed_tile[them] == -1, "GUEST: the host's last placed number is unknown")
		var leaked := false
		for entry in s.game.history:
			if entry["tiles"][them] != -1:
				leaked = true
		check(not leaked, "GUEST: no round in the history reveals a host number")
		check(s.game.history[0]["tiles"][me] == 6 and s.game.history[3]["tiles"][me] == 4, "GUEST: but it remembers its own numbers (6, ..., 4)")
	check(s.history._my_numbers[0].text == ("5" if role == "host" else "6") and s.history._my_numbers[3].text == ("7" if role == "host" else "4"), "my own numbers show on the history strip: %s ... %s" % [s.history._my_numbers[0].text, s.history._my_numbers[3].text])
	check(s.game.black_left[them] + s.game.white_left[them] == 5, "I know how many tiles they have left (5)")
	# the colours they played are public: host played 5(white), 3(white), 0(black), 7(white)
	var their_colors: Array = []
	for entry in s.game.history:
		their_colors.append(String(entry["colors"][them]))
	# host placed 5, 3, 0, 7 (white, white, black, white); guest placed 6, 8, 0, 4 (black, black, black, black)
	var expected_their: Array = ["white", "white", "black", "white"] if role != "host" else ["black", "black", "black", "black"]
	check(their_colors == expected_their, "the colours they placed are visible: " + str(their_colors))

	# --- a lost message: the guest falls out of step and must be resynced without being told secrets ---
	if role == "guest" or role == "client":
		s.game.sequence -= 1     # pretend a message was dropped
	await create_timer(0.3).timeout
	var resynced := [false]
	s.controller.state_replaced.connect(func(): resynced[0] = true)
	if role == "host":
		await dismiss_overlay()           # host continues to round 5
	if role == "guest" or role == "client":
		check(await wait_until(func(): return resynced[0], 8.0), "GUEST: noticed it was out of step and was resynced from a snapshot")
	check(await wait_until(func(): return s.game.round_number == 5 and s.game.phase == BlackWhiteGame.Phase.PLACING and not s._busy, 8.0), "round 5 began on this peer")
	if role == "guest" or role == "client":
		check(s.game.hands[them].is_empty() and s.game.placed_tile[them] == -1, "GUEST: still no host numbers after the snapshot")
		check(s.game.hands[me] == [1, 2, 3, 5, 7], "GUEST: its own hand survived the snapshot")
		var leaked_after := false
		for entry in s.game.history:
			if entry["tiles"][them] != -1:
				leaked_after = true
		check(not leaked_after, "GUEST: the history in the snapshot has no host numbers either")

	await create_timer(0.4).timeout
	print("[%s] RESULT hash=%d seq=%d" % [role, public_hash(s.game), s.game.sequence])

	if role == "client" or role == "guest":
		await create_timer(0.3).timeout
		main._leave_match()
		await create_timer(0.5).timeout
	else:
		var noticed: bool = await wait_until(func(): return main.title_screen.visible, 6.0)
		check(noticed, "host noticed the disconnect")
	print("[%s] FAILURES: %d" % [role, failures])
	quit(1 if failures > 0 else 0)
