extends SceneTree
## Rules test for Cutline:
##   godot --headless --path . --script games/cutline/tests/test_logic.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func game_for(overrides: Dictionary = {}, match_seed: int = 1) -> CutlineGame:
	var g := CutlineGame.new()
	g.start_match(TestSettings.of(&"cutline", overrides), match_seed)
	return g

## Counts a list of values (placed in the order given) against a limit.
func count(values: Array, limit: int) -> Dictionary:
	var cards: Array = []
	for position in values.size():
		cards.append({"value": values[position], "order": position})
	return CutlineGroup.resolve_entries(cards, limit)

func bid_all(g: CutlineGame, amounts: Array) -> void:
	for seat in g.player_count:
		g.execute({"type": "bid", "player": seat, "amount": amounts[seat]})

func straight_order() -> Array:
	var order: Array = []
	for seat in 8:
		order.append(seat)
	return order

func first_legal(g: CutlineGame) -> Dictionary:
	var seat := g.current_player_id()
	return {"type": "place", "card": g.players[seat].hand[0], "group": g.legal_groups()[0]}

## Plays out the drafting phase with the first legal move; returns all events.
func play_draft(g: CutlineGame) -> Array:
	var events: Array = []
	var guard := 0
	while g.phase == CutlineGame.Phase.DRAFTING and guard < 100:
		guard += 1
		var command := first_legal(g)
		if g.validate(command, g.current_player_id()) != "":
			break
		events.append_array(g.execute(command))
	return events

## Gets a bidding-mode round to the drafting phase (seat 3 wins with 5, sets the straight order).
func to_draft(g: CutlineGame) -> void:
	bid_all(g, [0, 0, 0, 5, 1, 0, 0, 2])
	g.execute({"type": "set_order", "order": straight_order()})

func _init() -> void:
	print("# the points table")
	var expected := {1: 1, 2: 4, 3: 5, 4: 6, 5: 3, 6: 2}
	var table_ok := true
	for value in expected:
		table_ok = table_ok and CutlineGame.points_for(value) == expected[value]
	check(table_ok, "1 -> 1, 2 -> 4, 3 -> 5, 4 -> 6, 5 -> 3, 6 -> 2")

	print("# counting a group (the example from the rules: limit 15, cards 6 6 4 1)")
	var example := count([6, 6, 4, 1], 15)
	check(example["registered"] == [true, true, false, true] and example["total"] == 13, "6 and 6 count (12), the 4 is cut, the 1 still fits (13)")
	check(count([3, 3, 3], 8)["registered"] == [true, true, false], "equal values: the earlier placed card is counted first")
	check(count([2, 5, 5, 5], 12)["registered"] == [true, true, true, false], "a card that exactly reaches the limit counts")
	check(count([6, 6, 6], 5)["registered"] == [false, false, false], "a group where nothing fits registers nothing")

	print("# a new match (bidding is the default)")
	var g := game_for()
	check(g.order_mode() == "bidding" and g.uses_bidding(), "the default placement order is bidding")
	check(g.player_count == 8 and g.players.size() == 8, "eight players")
	check(g.rounds_total == 4 and CutlineGame.ROUND_CHOICES == [2, 3, 4], "4 rounds by default; 2, 3 or 4 offered")
	check(g.phase == CutlineGame.Phase.BIDDING, "round 1 starts with the bidding")
	check(g.players.all(func(p: CutlinePlayer) -> bool: return p.coins == 20 and p.hand.size() == 12), "everybody has 20 coins and twelve cards")
	var capacity := 0
	for group in g.groups:
		capacity += group.capacity
	check(g.groups.size() == 4 and capacity == 24, "four groups that hold exactly the 24 cards of a round")
	check(g.groups.all(func(group: CutlineGroup) -> bool: return group.capacity >= 4 and group.capacity <= 8), "each holds 4 to 8 cards")
	var fixed := game_for({"limits": "fixed"})
	check(fixed.groups.map(func(group: CutlineGroup) -> Array: return [group.limit, group.capacity]) == [[23, 8], [19, 7], [14, 5], [11, 4]], "'Same every round' uses the fixed board: 23/8, 19/7, 14/5, 11/4")
	var ordered := true
	var tight := true
	var hardening := true
	var first_average := 0.0
	for seed_value in 30:
		var rolled := game_for({"rounds": 4}, seed_value)
		for round_index in 4:
			var limit_sum := 0
			for index in 4:
				limit_sum += rolled.groups[index].limit
				if index > 0:
					ordered = ordered and rolled.groups[index].limit < rolled.groups[index - 1].limit and rolled.groups[index].capacity <= rolled.groups[index - 1].capacity
			var average := float(limit_sum) / 24.0
			tight = tight and average < 3.5 and average > 1.8
			if round_index == 0:
				first_average = average
			elif round_index == 3:
				hardening = hardening and average < first_average   # (jitter can nudge single rounds, so compare the ends)
			if round_index < 3:
				rolled.groups = rolled._roll_groups(round_index + 2)
	check(ordered, "limits and card counts always fall from A to D")
	check(tight, "limits stay tight: under 3.5 points a slot")
	check(hardening, "the last round is tighter than the first")

	print("# bidding")
	check(g.validate({"type": "place", "card": 1, "group": 0}, 0) != "", "no cards can be placed before the order is set")
	check(g.validate({"type": "bid", "player": 0, "amount": 21}, 0) != "", "can't bid more than you have")
	check(g.validate({"type": "bid", "player": 0, "amount": -1}, 0) != "", "can't bid a negative amount")
	check(g.validate({"type": "bid", "player": 1, "amount": 3}, 0) != "", "can't bid for somebody else")
	check(g.validate({"type": "bid", "player": 1, "amount": 3}, -1) == "", "...except on a shared device")
	g.execute({"type": "bid", "player": 0, "amount": 4})
	check(g.validate({"type": "bid", "player": 0, "amount": 1}, 0) != "", "one bid each")
	check(g.phase == CutlineGame.Phase.BIDDING and g.next_bidder() == 1, "the round waits for the rest")
	for seat in range(1, 8):
		g.execute({"type": "bid", "player": seat, "amount": [0, 0, 0, 6, 1, 0, 0, 2][seat]})
	check(g.phase == CutlineGame.Phase.ORDERING and g.bid_winner == 3 and g.bid_paid == 6, "the highest bid (6) wins the right to set the order")
	check(g.players[3].coins == 14 and g.players[0].coins == 20, "the winner pays their bid; nobody else pays")
	check(g.validate({"type": "set_order", "order": straight_order()}, 0) != "", "only the winner sets the order")
	check(g.validate({"type": "set_order", "order": [0, 1, 2]}, 3) != "", "the order must name everyone")
	check(g.validate({"type": "set_order", "order": [0, 0, 1, 2, 3, 4, 5, 6]}, 3) != "", "...each once")
	var chosen := [5, 0, 7, 1, 6, 2, 4, 3]
	check(g.validate({"type": "set_order", "order": chosen}, 3) == "", "a full order is accepted")
	g.execute({"type": "set_order", "order": chosen})
	check(g.phase == CutlineGame.Phase.DRAFTING and g.draft_order.size() == 16, "then the draft begins: two laps of 8")
	check(g.draft_order == [5, 0, 7, 1, 6, 2, 4, 3, 3, 4, 2, 6, 1, 7, 0, 5], "the second lap runs the other way")
	var tied := game_for({}, 7)
	bid_all(tied, [4, 4, 0, 0, 0, 0, 0, 0])
	check(tied.bid_winner in [0, 1] and tied.bid_paid == 4, "a tie is settled between the tied players")
	var nobody := game_for({}, 7)
	bid_all(nobody, [0, 0, 0, 0, 0, 0, 0, 0])
	check(nobody.phase == CutlineGame.Phase.ORDERING and nobody.bid_paid == 0, "even if everyone bids nothing somebody sets the order")

	print("# one card, then two")
	var d := game_for()
	to_draft(d)
	check(d.cards_for_step(0) == 1 and d.cards_for_step(7) == 1 and d.cards_for_step(8) == 2 and d.cards_for_step(15) == 2, "steps 1-8 place one card, steps 9-16 two")
	check(d.cards_left(0) == 3 and d.cards_left(7) == 3, "everyone places three cards a round")
	check(d.current_player_id() == 0 and d.cards_to_place_now() == 1, "the first player places one card")
	d.execute(first_legal(d))
	check(d.current_player_id() == 1, "...then the next player is up")
	for step in 7:
		d.execute(first_legal(d))
	check(d.current_player_id() == 7 and d.cards_to_place_now() == 2, "on the second lap the turn is two cards")
	d.execute(first_legal(d))
	check(d.current_player_id() == 7 and d.cards_to_place_now() == 1, "after the first of the two the same player is still up")
	check(d.cards_left(7) == 1, "...with one card left to place")
	d.execute(first_legal(d))
	check(d.current_player_id() == 6, "after the second the turn passes (backwards)")

	print("# a whole round, face down, then counted")
	var r := game_for()
	to_draft(r)
	var events := play_draft(r)
	var placed_events := events.filter(func(e: Dictionary) -> bool: return e["type"] == CutlineGame.EV_CARD_PLACED)
	check(placed_events.size() == 24, "24 cards placed in a round")
	check(r.phase == CutlineGame.Phase.ROUND_OVER, "the round is over once the last card is down")
	var total_gain := 0
	for gain in r.last_gains:
		total_gain += gain
	var total_score := 0
	for score in r.scores():
		total_score += score
	check(total_gain == total_score and total_gain > 0, "the round's points were added to the scores")
	check(r.groups.all(func(group: CutlineGroup) -> bool: return group.resolved and group.entries.size() == group.capacity), "every group is full and counted")
	check(r.groups.all(func(group: CutlineGroup) -> bool: return group.registered_total() <= group.limit), "no group counted more than its limit")
	check(r.players.all(func(p: CutlinePlayer) -> bool: return p.played.size() == 3 and p.placed.is_empty() and p.hand.size() == 9), "every card is public once counted, nine cards left")
	check(r.validate({"type": "next_round"}, 1) != "" and r.validate({"type": "next_round"}, 0) == "", "only the host starts the next round")
	r.execute({"type": "next_round"})
	check(r.round_number == 2 and r.phase == CutlineGame.Phase.BIDDING, "round 2 starts with a new bid")
	check(r.players[3].coins == 15, "coins carry over between rounds")
	check(r.players.all(func(p: CutlinePlayer) -> bool: return not p.has_bid()), "...and bids are cleared")

	print("# the other placement orders")
	var rotate := game_for({"order": "rotate"})
	check(rotate.phase == CutlineGame.Phase.DRAFTING and rotate.draft_order.slice(0, 8) == [0, 1, 2, 3, 4, 5, 6, 7], "'same order': round 1 starts with Player 1")
	play_draft(rotate)
	rotate.execute({"type": "next_round"})
	check(rotate.draft_order.slice(0, 8) == [1, 2, 3, 4, 5, 6, 7, 0], "...round 2 starts with Player 2, same order round the table")
	var shuffle := game_for({"order": "shuffle"}, 5)
	var first_order := shuffle.base_order.duplicate()
	var sorted_order := first_order.duplicate()
	sorted_order.sort()
	check(sorted_order == straight_order() and shuffle.phase == CutlineGame.Phase.DRAFTING, "'new order every round': a shuffled order of all 8, no bidding")
	play_draft(shuffle)
	shuffle.execute({"type": "next_round"})
	check(shuffle.base_order != first_order, "...and the next round has a different one")
	check(not shuffle.uses_bidding(), "no bidding in that mode")

	print("# a whole match")
	var m := game_for({"rounds": 2})
	for round_index in 2:
		to_draft(m)
		play_draft(m)
		if round_index == 0:
			m.execute({"type": "next_round"})
	check(m.is_match_over() and not m.winner_ids.is_empty(), "the match ends after its last round")
	check(m.history.size() == 2, "both rounds are in the history")

	print("# secrets: what a limited copy may know")
	var host := game_for()
	var viewer := CutlineGame.new()
	viewer.set_viewer(2)
	var start := host.groups.size()
	viewer.start_match(TestSettings.of(&"cutline"), 1)
	check(viewer.groups.map(func(group: CutlineGroup) -> int: return group.limit) == host.groups.map(func(group: CutlineGroup) -> int: return group.limit), "the same seed gives the viewer the same public groups")
	var all_events: Array = []
	var bids := [3, 9, 6, 2, 0, 1, 4, 5]
	for seat in 8:
		var bid_events := host.execute({"type": "bid", "player": seat, "amount": bids[seat]})
		var seen := host.events_for_player(bid_events, 2)
		var placed_event: Dictionary = seen[0]
		check(int(placed_event["amount"]) == (bids[seat] if seat == 2 else CutlinePlayer.BID_HIDDEN), "seat %d's bid reaches seat 2 as %s" % [seat, "its own amount" if seat == 2 else "'hidden'"])
		viewer.apply_events(seen)
	check(viewer.phase == CutlineGame.Phase.ORDERING and viewer.bid_winner == 1 and viewer.bid_paid == 9, "after the reveal the viewer knows the winner and what they paid")
	check(viewer.players[4].bid == 0 and viewer.players[1].bid == 9, "...and everyone's bid (they are public now)")
	var set_events := host.execute({"type": "set_order", "order": straight_order()})
	viewer.apply_events(host.events_for_player(set_events, 2))
	for step in 16:
		var seat := host.current_player_id()
		var move := first_legal(host)
		var drafted := host.execute(move)
		viewer.apply_events(host.events_for_player(drafted, 2))
		if host.phase != CutlineGame.Phase.DRAFTING:
			break
		if step == 10:
			var unknown_ok := true
			for group in viewer.groups:
				for entry in group.entries:
					if int(entry["seat"]) != 2 and int(entry["value"]) != CutlinePlayer.UNKNOWN:
						unknown_ok = false
			check(unknown_ok, "mid-round the viewer's copy holds no number of anyone else's placed card")
			check(viewer.players[5].placed.all(func(v: int) -> bool: return v == CutlinePlayer.UNKNOWN) and viewer.players[5].placed.size() == host.players[5].placed.size(), "...only how many each of them has placed")
			var mine_known := viewer.players[2].placed == host.players[2].placed
			check(mine_known, "...but it knows its own face-down cards")
			var snap := host.snapshot_for_player(2)
			var leaked := false
			for group_data in snap["groups"]:
				for entry in group_data["entries"]:
					if int(entry["seat"]) != 2 and int(entry["value"]) != 0:
						leaked = true
			for seat_index in 8:
				if seat_index != 2 and (snap["players"][seat_index]["placed"] as Array).any(func(v: int) -> bool: return v != 0):
					leaked = true
			check(not leaked, "a snapshot for seat 2 holds nobody else's numbers")
	host_finish(host, viewer)

	print("# snapshots")
	var snapshot_game := game_for()
	to_draft(snapshot_game)
	for step in 5:
		snapshot_game.execute(first_legal(snapshot_game))
	var copy := CutlineGame.new()
	copy.start_match(TestSettings.of(&"cutline"), 1)
	copy.from_dict(snapshot_game.to_dict())
	check(copy.to_dict() == snapshot_game.to_dict(), "a snapshot restores the same state")
	check(copy.current_player_id() == snapshot_game.current_player_id(), "...including whose turn it is")

	print("# the options")
	check(game_for({"rounds": 3}).rounds_total == 3, "the rounds option works")
	check(game_for({"order": "nonsense"}).order_mode() == "bidding", "an unknown order mode falls back to bidding")
	check(game_for().player_count == 8, "player_count is always 8")

	print("")
	print("FAILURES: %d" % failures)
	quit(failures)

## The host and a limited copy end up agreeing on everything public once the round is counted.
func host_finish(host: CutlineGame, viewer: CutlineGame) -> void:
	while host.phase == CutlineGame.Phase.DRAFTING:
		viewer.apply_events(host.events_for_player(host.execute(first_legal(host)), 2))
	check(viewer.phase == CutlineGame.Phase.ROUND_OVER, "the copy sees the round end too")
	check(viewer.scores() == host.scores(), "...with the same scores")
	var same := true
	for index in host.groups.size():
		same = same and viewer.groups[index].entries == host.groups[index].entries
	check(same, "...and every card turned over, as on the host")
	check(viewer.players.all(func(p: CutlinePlayer) -> bool: return p.played.size() == 3 and p.hand.size() == 9), "...the cards played are public and the hands add up")
