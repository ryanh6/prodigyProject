extends SceneTree
## Hands are private: each screen shows the numbers of its own player's hand only; every other player's hand on
## the roster is face-down cards (how many they hold, never which).
##   godot --headless --path . --script games/cutline/tests/test_hands.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

## A screen bound to a controller that views the match as `viewer` (-1 shared device, seat, -2 spectator).
## The tests use the "same order" mode so that placing starts at once, with Player 1.
func screen_as(viewer: int, overrides: Dictionary = {"order": "rotate"}) -> Array:
	var descriptor := GameRegistry.find(&"cutline")
	var controller := LocalController.new()
	controller.descriptor = descriptor
	root.add_child(controller)
	var holder: Array = []
	controller.match_started.connect(func() -> void:
		controller.local_player_id = viewer
		var built := descriptor.instantiate_screen()
		root.add_child(built)
		built.bind(controller)
		holder.append(built))
	var settings := GameSettings.create(descriptor.settings_schema())
	for key in overrides:
		settings.set_value(StringName(key), overrides[key])
	controller.start_match(settings)
	await process_frame
	await process_frame
	return [holder[0], controller]

## Waits for the screen to finish playing what it was sent (a placed card flies to its group first).
func settle(screen: Variant = null) -> void:
	for i in 4:
		await process_frame
	var deadline := Time.get_ticks_msec() + 3000
	while is_instance_valid(screen) and screen is CutlineScreen and screen._events.is_busy() and Time.get_ticks_msec() < deadline:
		await process_frame

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	print("# a seated player sees only their own hand, even when it isn't their turn")
	var seated: Array = await screen_as(3)
	var s: CutlineScreen = seated[0]
	check(s.game.current_player_id() == 0, "it is Player 1's turn")
	check(s.hand.is_open() and s.hand.card_count() == 12 and s.hand == s.hands[3], "Player 4's own hand, on their seat of the roster, shows twelve numbers")
	check(not s.hand.is_playable() and s.roster.seats[0].is_active(), "...but they can't play from it: it is Player 1's turn")
	var others_hidden := true
	for seat in 8:
		if seat != 3:
			others_hidden = others_hidden and not s.hands[seat].is_open() and s.hands[seat].card_count() == 12
	check(others_hidden, "every other hand is twelve face-down cards, no numbers")
	check(s.status_label.text == "", "no turn text in the header: the roster shows whose turn it is")
	s.game.players[0].hand.clear()   # make Player 1's real hand obviously different from Player 4's
	for i in 3:
		s.game.players[0].hand.append(6)
	s._refresh_input()
	check(s.hand.card_count() == 12 and s.hand.button_for(1) != null, "even with Player 1's hand changed, Player 4's screen still shows Player 4's twelve cards")
	check(s.hands[0].card_count() == 12 and not s.hands[0].is_open(), "...and Player 1's hand on the roster is still twelve backs: it is drawn from the public counts, not their cards")
	s.game.players[0].hand = CutlinePlayer.full_set()
	seated[1].submit({"type": "place", "card": 6, "group": 0})
	await settle(s)
	check(s.game.current_player_id() == 1 and s.hand.card_count() == 12 and s.hand.is_open(), "after a move Player 4 still sees their own hand")
	check(s.hands[0].card_count() == 11 and not s.hands[0].is_open(), "...and Player 1's hand on the roster is one card down, still face down")
	check(s.group_views[0].chip_at(0).is_hidden() and s.group_views[0].chip_at(0).value_label.text == "?", "...and Player 1's card is face down: no number (the game knows it, the screen doesn't show it)")
	check(s.group_views[0].chip_at(0).status_label.text == "", "...and it isn't marked as Player 4's")
	seated[1].submit({"type": "place", "card": 1, "group": 1})
	seated[1].submit({"type": "place", "card": 1, "group": 1})
	await settle(s)
	check(s.game.current_player_id() == 3, "it is now Player 4's turn")
	seated[1].submit({"type": "place", "card": 5, "group": 2})
	await settle(s)
	check(s.group_views[2].chip_at(0).value_label.text == "5" and s.group_views[2].chip_at(0).status_label.text == "", "Player 4 does see the number of their own face-down card")
	check(s.hand.card_count() == 11 and s.hand.open_values().count(5) == 1, "...and their own hand is a card down (one 5 left)")
	check(s.group_views[1].chip_at(0).value_label.text == "?" and s.group_views[1].chip_at(1).value_label.text == "?", "...but not the others'")
	s.queue_free()
	seated[1].queue_free()
	await process_frame

	print("# when it is their turn, their cards are playable")
	var turn: Array = await screen_as(0)
	var t: CutlineScreen = turn[0]
	check(t.hand.is_open() and t.hand.is_playable() and t.hand == t.hands[0], "Player 1's own hand is open and playable on their turn")
	t.queue_free()
	turn[1].queue_free()
	await process_frame

	print("# a shared device shows whoever is up")
	var shared: Array = await screen_as(-1)
	var h: CutlineScreen = shared[0]
	check(h.hands[0].is_open() and h.hands[0].is_playable() and h.hand == h.hands[0], "Player 1's hand is open first")
	var shared_closed := true
	for seat in range(1, 8):
		shared_closed = shared_closed and not h.hands[seat].is_open()
	check(shared_closed, "...and nobody else's numbers show")
	shared[1].submit({"type": "place", "card": 2, "group": 0})
	await settle(h)
	check(h.hands[1].is_open() and h.hand == h.hands[1] and not h.hands[0].is_open(), "then Player 2's, and Player 1's closes")
	check(h.group_views[0].chip_at(0).value_label.text == "?", "Player 1's card is hidden from Player 2 looking at the shared screen")
	h.queue_free()
	shared[1].queue_free()
	await process_frame

	print("# a spectator sees every hand open (and can play none), and every card")
	var watching: Array = await screen_as(GameController.SPECTATOR_ID)
	var w: CutlineScreen = watching[0]
	check(w.hands.all(func(v: CutlineSeatHand) -> bool: return v.is_open() and v.card_count() == 12 and not v.is_playable()), "all eight hands are open, none playable")
	check(w.status_label.text == "", "no turn text: the roster shows whose turn it is")
	watching[1].submit({"type": "place", "card": 2, "group": 0})
	await settle(w)
	check(w.hands[0].card_count() == 11 and w.hands[0].is_open() and not w.hands[0].is_playable(), "after a move Player 1's open hand is a card down")
	check(w.group_views[0].chip_at(0).value_label.text == "2", "a spectator sees every card: the 2 is in group A")
	w.queue_free()
	watching[1].queue_free()
	await process_frame

	print("# bidding: nobody sees a bid but their own")
	var bidder: Array = await screen_as(2, {})
	var b: CutlineScreen = bidder[0]
	check(b.game.phase == CutlineGame.Phase.BIDDING and b.bid_panel.visible, "the bid panel is up")
	check(b.hands[2].is_open() and not b.hands[2].is_playable() and not b.hands[0].is_open(), "Player 3's own hand is open (not playable yet) and the others are closed")
	check(b.status_label.text == "Place your bid for the placement order", "status: " + b.status_label.text)
	b.bid_panel.plus5_button.pressed.emit()
	b.bid_panel.place_button.pressed.emit()
	await settle(b)
	check(b.game.players[2].bid == 5 and b.roster.seats[2].line(0).text == "bid is in", "Player 3's bid is in")
	check(b.roster.seats[2].line(0).text == "bid is in" and b.roster.seats[5].line(0).text == "bidding...", "...the others are still bidding")
	check(b.status_label.text == "Waiting for the other bids" and not b.bid_panel.controls.visible, "waiting for the rest")
	var shown := ""
	for panel in b.roster.seats:
		shown += panel.line(0).text + panel.line(1).text
	check(not shown.contains("bid 5"), "no panel shows the amount while bids are secret")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
