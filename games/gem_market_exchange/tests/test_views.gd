extends SceneTree
## What each viewer's screen may draw face up:
##   godot --headless --path . --script games/gem_market_exchange/tests/test_views.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

## A screen bound to a controller that views the match as `viewer` (-1 shared device, a seat, SPECTATOR_ID).
func screen_as(viewer: int) -> Array:
	var descriptor := GameRegistry.find(&"gem_market_exchange")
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
	controller.start_match(GameSettings.create(descriptor.settings_schema()))
	for i in 8:
		await process_frame
	if viewer == GameController.SPECTATOR_ID:   # a spectator never deals; something else (the host) did
		controller.submit({"type": "next_round", "deal_seed": 12345})
		for i in 12:
			await process_frame
	var waited := 0
	while (holder[0]._dealing or holder[0]._events.is_busy()) and waited < 2000:   # the deck shuffles and deals
		waited += 1
		await process_frame
	await settle(10)
	return [holder[0], controller]

## Every GemMarketCardView anywhere under `node`.
func all_cards(node: Node, found: Array = []) -> Array:
	if node is GemMarketCardView:
		found.append(node)
	for child in node.get_children():
		all_cards(child, found)
	return found

func faces(s: Node) -> Array:
	return all_cards(s).filter(func(v: GemMarketCardView) -> bool: return v.face_up)

func settle(frames: int = 10) -> void:
	for i in frames:
		await process_frame

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 25.0

	print("# a seated player (Player 4) sees one card face up: their own")
	var seated: Array = await screen_as(3)
	var s: GemMarketExchangeScreen = seated[0]
	var game: GemMarketExchangeGame = s.game
	var c: LocalController = seated[1]
	check(game.phase == GemMarketExchangeGame.Phase.SWAPPING, "the round was dealt")
	var open := faces(s)
	check(open.size() == 1 and open[0] == s.card_views[3] and s.card_views[3].card == game.card_of(3), "only Player 4's own card is face up, in its place on the board")
	check(not s.has_node("%PassButton") and not s.has_node("%LookButton"), "no Pass or Look button: your own card is just there")
	check(s.roster.seats.all(func(p: PlayerSeat) -> bool: return not p.is_targetable()), "nobody can be clicked yet")
	check(s.status_label.text == "Waiting for Player 1", "status: " + s.status_label.text)

	# Player 1 swaps with Player 4 (this player): their card changes, and the screen follows.
	var old_card: int = game.card_of(3)
	var taker_card: int = game.card_of(0)
	c.submit({"type": "swap", "zone": "player", "index": 3})
	await settle(30)
	check(game.card_of(3) == taker_card and s.card_views[3].card == taker_card and s.card_views[3].card != old_card, "when Player 1 swaps with you, your card changes to the one they gave you")
	check(faces(s).size() == 1, "...and still only your own card is face up")

	# Two other players swap: nothing changes for this player.
	var mine_before: int = s.card_views[3].card
	c.submit({"type": "swap", "zone": "player", "index": 6})   # Player 2 swaps with Player 7
	await settle(20)
	check(s.card_views[3].card == mine_before and faces(s).size() == 1, "a swap between two other players changes nothing on your screen")

	# Play on to the reveal.
	var guard := 0
	while game.phase == GemMarketExchangeGame.Phase.SWAPPING and guard < 30:
		guard += 1
		if game.current_player_id() == 3:
			check(s.roster.seats[0].is_targetable() and not s.roster.seats[3].is_targetable(), "on Player 4's own turn: they can click anyone but themselves") if guard < 30 and game.turn_index == 3 else null
		var open_now := faces(s)
		if open_now.size() != 1 or open_now[0] != s.card_views[3]:
			check(false, "mid-round: exactly one card, your own, is face up at all times")
			break
		var turn_command := {"type": "swap", "zone": "player", "index": (game.current_player_id() + 1) % 9}
		c.submit(turn_command)
		await settle(6)
	await settle(300)
	check(game.is_revealed(), "the round was revealed")
	check(faces(s).size() >= 9 + 3 + 1, "after the reveal every player's card, the common zone and the discard are face up for everyone")
	s.queue_free()
	c.queue_free()
	await settle(2)

	print("# a shared device shows only the player who is up, by itself")
	var shared: Array = await screen_as(-1)
	var h: GemMarketExchangeScreen = shared[0]
	await settle(30)
	check(faces(h).size() == 1 and h.card_views[0].card == h.game.card_of(0), "Player 1's card alone is face up, on the board, without asking")
	shared[1].submit({"type": "swap", "zone": "player", "index": 4})
	check(faces(h).is_empty(), "the moment Player 1 swaps, nothing is face up (not Player 2's card either, while the swap plays)")
	await settle(30)
	check(faces(h).size() == 1 and h.card_views[1].card == h.game.card_of(1) and h.status_label.text.begins_with("Player 2"), "once the swap has landed, Player 2 is up and sees their own card alone")
	h.queue_free()
	shared[1].queue_free()
	await settle(2)

	print("# a spectator (or a replay) sees every card, but no hand controls")
	var watching: Array = await screen_as(GameController.SPECTATOR_ID)
	var w: GemMarketExchangeScreen = watching[0]
	var wgame: GemMarketExchangeGame = w.game
	check(wgame.phase == GemMarketExchangeGame.Phase.SWAPPING, "the round was dealt (by someone else)")
	var seen_faces := w.card_views.filter(func(v: GemMarketCardView) -> bool: return v.face_up)
	check(seen_faces.size() == 9, "all nine players' cards are face up for a spectator")
	var matches := true
	for seat in 9:
		matches = matches and w.card_views[seat].card == wgame.card_of(seat)
	check(matches and w.board.common_slots.all(func(v: GemMarketCardView) -> bool: return v.face_up), "the right cards, and the common zone too")
	check(not w.has_node("%PassButton") and not w.has_node("%LookButton"), "no Pass or Look buttons")
	check(w.roster.seats.all(func(p: PlayerSeat) -> bool: return not p.is_targetable()) and not w.board.common_slots[0].is_pickable() and not w.card_views[1].is_pickable(), "nothing is clickable")
	check(w.status_label.text == "Player 1 is deciding", "status: " + w.status_label.text)

	print()
	Motion.speed_scale = 1.0
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
