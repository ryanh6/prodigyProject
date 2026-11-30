extends SceneTree
## Cutline online with 8 players: real ENet peers in one process, each with its own MultiplayerAPI:
##   godot --headless --path . --script games/cutline/tests/test_online.gd

var failures: int = 0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition

func run() -> void:
	await run_match(8, 24640)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)

func _ready_up(peers: Array[NetworkController], count: int) -> void:
	await create_timer(0.5).timeout
	check(peers[0].logic == null and peers[0].connected_count() == count, "all %d joined, and the match has not started by itself" % count)
	for peer in peers:
		for _i in 100:
			if peer.is_host or peer.lobby_slot >= 0:
				break
			await create_timer(0.05).timeout
		peer.set_ready(true)
	for _i in 100:
		if peers[0].can_start_now():
			break
		await create_timer(0.05).timeout
	check(peers[0].can_start_now(), "the host can start once all are ready")
	peers[0].start_now()

func run_match(count: int, port: int) -> void:
	var controllers: Array[NetworkController] = []
	var descriptor := GameRegistry.find(&"cutline")
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(&"rounds", 4)
	for index in count:
		var branch := Node.new()
		branch.name = "Cutline%dPeer%d" % [count, index]
		root.add_child(branch)
		set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
		var controller := NetworkController.new()
		controller.name = "GameController"
		controller.descriptor = descriptor if index == 0 else GameRegistry.find(&"card_chess")
		branch.add_child(controller)
		controllers.append(controller)
		var error := controller.host(port, settings) if index == 0 else controller.join("127.0.0.1", port)
		if not check(error == OK, "create peer %d of %d" % [index, count]):
			_cleanup(controllers)
			return
		if index == count - 2:
			await create_timer(0.25).timeout
	await _ready_up(controllers, count)
	await create_timer(1.0).timeout
	var seats: Dictionary = {}
	for controller in controllers:
		if not check(controller.logic is CutlineGame and controller.logic.player_count == count, "a peer joins the right game with 8 seats"):
			_cleanup(controllers)
			return
		seats[controller.local_player_id] = controller
	check(seats.size() == count, "every seat is taken exactly once")
	var host := controllers[0].logic as CutlineGame

	print("# bids are secret and only your own")
	seats[3].submit({"type": "bid", "player": 4, "amount": 3})
	await create_timer(0.2).timeout
	check(not host.players[4].has_bid(), "Player 4's bid can't be sent by Player 3")
	var amounts := [2, 9, 4, 1, 0, 3, 5, 6]
	for seat in 8:
		seats[seat].submit({"type": "bid", "player": seat, "amount": amounts[seat]})
		await create_timer(0.1).timeout
		if seat == 4:
			var guest := seats[7].logic as CutlineGame
			check(guest.players[1].bid == CutlinePlayer.BID_HIDDEN and guest.players[4].bid == CutlinePlayer.BID_HIDDEN, "mid-bidding Player 8's copy knows others have bid, but not how much")
			check(guest.players[7].bid == CutlinePlayer.NO_BID, "...and its own bid isn't in yet")
	await create_timer(0.3).timeout
	check(host.phase == CutlineGame.Phase.ORDERING and host.bid_winner == 1 and host.bid_paid == 9, "Player 2 won with 9")
	var revealed := true
	for seat in seats:
		var copy := seats[seat].logic as CutlineGame
		revealed = revealed and copy.phase == CutlineGame.Phase.ORDERING and copy.bid_winner == 1 and copy.players[4].bid == 0 and copy.players[1].coins == 11
	check(revealed, "after the reveal every peer knows every bid and who won")
	seats[0].submit({"type": "set_order", "order": [0, 1, 2, 3, 4, 5, 6, 7]})
	await create_timer(0.2).timeout
	check(host.phase == CutlineGame.Phase.ORDERING, "only the winner may set the order")
	seats[1].submit({"type": "set_order", "order": [0, 1, 2, 3, 4, 5, 6, 7]})
	await create_timer(0.3).timeout
	check(host.phase == CutlineGame.Phase.DRAFTING and host.current_player_id() == 0, "the winner's order is accepted")

	print("# only the player whose turn it is can place, and cards stay secret")
	seats[3].submit({"type": "place", "card": 1, "group": 0})
	await create_timer(0.2).timeout
	check(host.groups[0].entries.is_empty(), "Player 4 placing out of turn is refused by the host")
	var secret_card: int = host.players[0].hand[host.players[0].hand.size() - 1]
	seats[0].submit({"type": "place", "card": secret_card, "group": 2})
	await create_timer(0.3).timeout
	check(host.groups[2].entries.size() == 1 and int(host.groups[2].entries[0]["value"]) == secret_card, "Player 1's card is accepted")
	var leaked := false
	for seat in seats:
		var copy := seats[seat].logic as CutlineGame
		check(copy.groups[2].entries.size() == 1 and int(copy.groups[2].entries[0]["seat"]) == 0, "seat %d's copy knows who placed a card in group C" % seat)
		var value := int(copy.groups[2].entries[0]["value"])
		if seat != 0 and value != 0:
			leaked = true
		if seat == 0:
			check(value == secret_card, "Player 1 knows its own card")
	check(not leaked, "no other peer was told the number")

	print("# a whole 4-round match, each seat acting from its own machine")
	var guard := 0
	while not host.is_match_over() and guard < 600:
		guard += 1
		if host.phase == CutlineGame.Phase.ROUND_OVER:
			var before := host.round_number
			seats[3].submit({"type": "next_round"})   # a guest may not close the round summary for everyone
			await create_timer(0.15).timeout
			if before == 1:
				check(host.round_number == before and host.phase == CutlineGame.Phase.ROUND_OVER, "Player 4's next_round is refused: only the host continues")
			seats[0].submit({"type": "next_round"})
			await create_timer(0.15).timeout
			if before == 1:
				check(host.round_number == 2 and host.phase == CutlineGame.Phase.BIDDING, "the host's next_round starts round 2 (a new bid)")
			continue
		if host.phase == CutlineGame.Phase.BIDDING:
			for seat in 8:
				seats[seat].submit({"type": "bid", "player": seat, "amount": mini((guard + seat) % 4, host.players[seat].coins)})
				await create_timer(0.05).timeout
			await create_timer(0.2).timeout
			continue
		if host.phase == CutlineGame.Phase.ORDERING:
			var order: Array = [7, 6, 5, 4, 3, 2, 1, 0]
			seats[host.bid_winner].submit({"type": "set_order", "order": order})
			await create_timer(0.2).timeout
			continue
		var seat := host.current_player_id()
		var hand: Array = host.players[seat].hand
		seats[seat].submit({"type": "place", "card": hand[0], "group": host.legal_groups()[guard % host.legal_groups().size()]})
		await create_timer(0.03).timeout
	check(host.is_match_over() and host.round_number == 4, "the match finished after 4 rounds")
	await create_timer(0.5).timeout
	var same := true
	for seat in seats:
		var copy := seats[seat].logic as CutlineGame
		same = same and copy.scores() == host.scores() and copy.is_match_over() and copy.winner_ids == host.winner_ids and copy.history == host.history
		for index in 4:
			same = same and copy.groups[index].entries == host.groups[index].entries
	check(same, "all 8 peers end with the host's scores, winners and every card turned over")
	var top := 0
	for player in host.players:
		top = maxi(top, player.score)
	check(not host.winner_ids.is_empty() and host.players[host.winner_ids[0]].score == top, "a winner was decided (top score %d)" % top)
	_cleanup(controllers)

func _cleanup(controllers: Array[NetworkController]) -> void:
	for controller in controllers:
		var branch := controller.get_parent()
		controller.shutdown()
		set_multiplayer(null, branch.get_path())
		branch.queue_free()
