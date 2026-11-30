extends SceneTree
## Cutline's models and scene components in isolation:
##   godot --headless --path . --script games/cutline/tests/test_components.gd

var failures: int = 0


func _init() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1


## A left click on a control, delivered straight to it.
func click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	control._gui_input(event)


func make(path: String) -> Node:
	var node: Node = load(path).instantiate()
	root.add_child(node)
	return node


func run() -> void:
	Motion.speed_scale = 50.0
	_test_group_model()
	_test_player_model()
	await _test_chip()
	_test_cards()
	await _test_seat_hand()
	await _test_group_view()
	await _test_bid_and_order_panels()
	Motion.speed_scale = 1.0
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _test_group_model() -> void:
	print("# group model")
	var group := CutlineGroup.new(2, 12, 3)
	check(group.group_name() == "C" and group.limit == 12 and group.capacity == 3 and not group.is_full() and group.free_slots() == 3, "a new group: C, limit 12, three slots")
	group.add(0, 6, 0)
	group.add(1, 5, 1)
	check(group.placed_total() == 11 and group.free_slots() == 1, "placed_total adds every card, counted or not")
	group.add(2, 3, 2)
	check(group.is_full() and group.free_slots() == 0, "full at its capacity")
	var counted := group.resolve(CutlineGame.points_for)
	check(counted.map(func(e: Dictionary) -> int: return e["value"]) == [6, 5, 3], "resolve returns the cards in counting order: highest first")
	check(group.resolved and group.entries[0]["registered"] and group.entries[1]["registered"] and not group.entries[2]["registered"], "6 + 5 = 11 counts; the 3 would make 14 over 12, so it is cut")
	check(group.registered_total() == 11 and group.entries[0]["points"] == 2 and group.entries[1]["points"] == 3 and group.entries[2]["points"] == 0, "points follow the registered cards (6 -> 2, 5 -> 3, cut -> 0)")
	var data := group.to_dict()
	var copy := CutlineGroup.from_dict(data)
	check(copy.to_dict() == data and copy.resolved and copy.limit == 12, "a group round-trips through a dictionary")
	data["entries"].clear()
	check(group.entries.size() == 3, "a snapshot does not alias the entries")
	check(CutlineGroup.new(9).group_name() == "10", "a group past D is named by its number")
	var tied := CutlineGroup.resolve_entries([{"value": 4, "order": 2}, {"value": 4, "order": 0}, {"value": 4, "order": 1}], 8)
	check(tied["registered"] == [false, true, true] and tied["order"] == [1, 2, 0], "equal values count in placement order, so the later one is cut")


func _test_player_model() -> void:
	print("# player model")
	var player := CutlinePlayer.new()
	player.deal()
	check(player.hand == ([1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6] as Array[int]) and player.played.is_empty() and player.score == 0, "dealing gives two sets of 1-6")
	check(player.coins == 20 and not player.has_bid(), "...and 20 coins, no bid")
	check(player.has_card(6) and not player.has_card(7) and player.count_of(3) == 2, "has_card and count_of")
	check(player.take_card(3) and player.count_of(3) == 1 and player.placed == ([3] as Array[int]) and player.played.is_empty(), "a placed card leaves the hand and sits face down on this round's table")
	check(player.take_card(3) and not player.take_card(3) and player.placed == ([3, 3] as Array[int]), "both copies can go; a third is refused and not recorded")
	check(player.take_card(CutlinePlayer.UNKNOWN) and player.placed.size() == 3 and player.hand.size() == 10, "an unknown card only counts as placed")
	player.reveal_round([3, 3, 5])
	check(player.played == ([3, 3, 5] as Array[int]) and player.placed.is_empty() and player.hand == CutlinePlayer.unplayed(player.played), "turning the round over makes the cards public and the hand 'twelve minus played'")
	player.bid = 7
	player.placed = [4, 2]
	player.score = 9
	var data := player.to_dict()
	var copy := CutlinePlayer.new()
	copy.from_dict(data)
	check(copy.hand == player.hand and copy.played == player.played and copy.placed == player.placed and copy.score == 9 and copy.bid == 7 and copy.coins == 20, "a player round-trips through a dictionary")
	data["hand"].clear()
	check(not player.hand.is_empty(), "a snapshot does not alias the hand")
	player.forget_secrets(true)
	check(player.placed == ([0, 0] as Array[int]) and player.bid == CutlinePlayer.BID_HIDDEN, "forgetting hides placed numbers and the bid amount")
	player.start_round()
	check(player.placed.is_empty() and not player.has_bid(), "a new round clears the table and the bid")
	player.deal()
	check(player.played.is_empty() and player.hand.size() == 12 and player.coins == 20, "dealing again starts afresh")


func _test_chip() -> void:
	print("# placed-card chip")
	var chip := make("res://games/cutline/scenes/chip.tscn") as CutlineChip
	await process_frame
	check(chip.state == CutlineChip.State.EMPTY and chip.order == -1 and not chip.owner_icon.visible, "starts as an empty slot")
	var entry := {"seat": 2, "value": 5, "order": 7, "registered": true, "points": 2}
	chip.show_card(entry, null, CutlineChip.State.PLACED)
	check(chip.value_label.text == "5" and chip.order == 7 and chip.status_label.text == "" and chip.owner_icon.visible, "a placed card shows its number and no verdict")
	chip.show_card(entry, null, CutlineChip.State.REGISTERED)
	check(chip.status_label.text == "+2", "a counted card shows what it earned")
	chip.show_card(entry, null, CutlineChip.State.CUT)
	check(chip.status_label.text == "cut" and chip.modulate.a < 1.0, "a cut card says so and is faded")
	chip.show_hidden(entry, null)
	check(chip.is_hidden() and chip.value_label.text == "?" and chip.status_label.text == "" and chip.order == 7, "a face-down card hides its number")
	chip.show_hidden(entry, null, 5)
	check(chip.is_hidden() and chip.value_label.text == "5" and chip.status_label.text == "" and not chip.status_label.visible, "...unless its owner is allowed to peek (just the number, centred: no tag)")
	chip.show_empty()
	check(chip.state == CutlineChip.State.EMPTY and chip.value_label.text == "" and chip.modulate == Color.WHITE, "it can be emptied again")
	chip.show_card(entry, null, CutlineChip.State.PLACED)
	check(chip.picture.texture == CutlineCards.face(2, 5) and chip.picture.texture != null, "a face-up card is drawn with its artwork")
	chip.show_hidden(entry, null)
	check(chip.picture.texture == CutlineCards.back(2), "a face-down card shows its owner's back")
	chip.show_empty()
	check(chip.picture.texture == null, "an empty slot has no artwork")
	chip.queue_free()


func _test_cards() -> void:
	print("# card artwork")
	var every_card := true
	for seat in 8:
		every_card = every_card and CutlineCards.back(seat) != null
		for value in CutlinePlayer.VALUES:
			every_card = every_card and CutlineCards.face(seat, value) != null
	check(every_card, "every seat has a back and a face for 1-6")
	check(CutlineCards.face(0, 0) == null and CutlineCards.face(0, 7) == null, "values outside 1-6 have no card")
	check(CutlineCards.face(1, 3) != CutlineCards.face(2, 3) and CutlineCards.back(1) != CutlineCards.back(2), "seats get different colours")
	check(CutlineCards.back(8) == CutlineCards.back(0), "colours wrap round after eight seats")


func _test_seat_hand() -> void:
	print("# seat hand (the hand under a player's portrait)")
	var hand := CutlineSeatHand.new()
	root.add_child(hand)
	await process_frame
	var chosen: Array = []
	hand.card_chosen.connect(func(value: int) -> void: chosen.append(value))
	hand.set_owner_name("Player 3")
	check(hand.get_child_count() == 12 and hand.columns == 6 and hand.card_count() == 0, "twelve slots, six across, none filled yet")

	hand.show_open(CutlinePlayer.full_set(), true)
	check(hand.card_count() == 12 and hand.is_open() and hand.open_values() == ([1, 2, 3, 4, 5, 6, 1, 2, 3, 4, 5, 6] as Array[int]), "a full hand fills the twelve slots, a column per value")
	check(hand.button_for(4).caption == "4" and hand.button_for(4).tooltip_text == "", "a card shows its number (and no hover text)")
	check(hand.button_for(1) is PlayingCard, "every card in the hand is the shared PlayingCard")

	hand.show_open([1, 3, 3, 6], true)
	check(hand.card_count() == 4 and hand.button_for(3) != null and hand.button_for(2) == null, "four cards shown; no card for a value not held")
	check(hand.open_values() == ([1, 3, 6, 3] as Array[int]), "a second copy sits in the second row, under the first")
	var third_slot := hand.get_child(2) as PlayingCard
	hand.show_open([3, 6], true)
	check(hand.get_child(2) == third_slot and hand.card_count() == 2, "a card that is played leaves its slot empty; nothing slides along")

	hand.show_open([1, 1, 3, 6], true)
	hand.button_for(3).pressed.emit()
	check(hand.selected_value == 3 and chosen == [3], "choosing a card selects it")
	hand.button_for(3).pressed.emit()
	check(hand.selected_value == 0 and chosen == [3, 0], "choosing it again puts it back")
	hand.button_for(6).pressed.emit()
	hand.show_open([1, 1, 3, 6], true)
	check(hand.selected_value == 6, "the selection survives a redraw while the card is still held")
	hand.show_open([1, 1, 3], true)
	check(hand.selected_value == 0 and chosen[-1] == 0, "the selection is dropped when that card is gone")

	hand.show_open(CutlinePlayer.full_set(), true)
	var top_four := hand.get_child(3) as PlayingCard
	var bottom_four := hand.get_child(CutlineSeatHand.COLUMNS_COUNT + 3) as PlayingCard
	bottom_four.pressed.emit()
	check(hand.selected_value == 4 and bottom_four.selected and not top_four.selected, "a card in the second row rises itself, not its twin in the first row")
	top_four.pressed.emit()
	check(hand.selected_value == 4 and top_four.selected and not bottom_four.selected, "clicking the twin moves the raise to it (still a 4)")
	top_four.pressed.emit()
	check(hand.selected_value == 0 and not top_four.selected, "clicking the raised card again puts it back")
	bottom_four.pressed.emit()
	hand.clear_selection()   # what the screen does just before it plays the card
	hand.show_open(CutlinePlayer.full_set(), true)   # the redraw before the move arrives changes nothing
	var played := CutlinePlayer.full_set()
	played.erase(4)
	hand.show_open(played, true)
	check(bottom_four.is_empty() and not top_four.is_empty() and hand.slot_played_from(4) == bottom_four, "playing the second-row 4 empties that slot; the first-row 4 stays where it is")

	hand.show_open([1, 1, 3], true)
	hand.button_for(3).pressed.emit()
	hand.show_open([1, 1, 3], false)
	check(hand.selected_value == 0 and not hand.is_playable(), "when the hand stops being playable, nothing stays selected")
	hand.button_for(3).pressed.emit()
	check(hand.selected_value == 0, "and a hand that can't be played ignores presses")
	hand.button_for(3)._refresh_mouse()
	check(hand.button_for(3).mouse_filter == Control.MOUSE_FILTER_PASS, "...and lets the click through to the seat (to pick it in the order)")
	hand.show_open([1, 1, 3], true)
	hand.button_for(3)._refresh_mouse()
	check(hand.button_for(3).mouse_filter == Control.MOUSE_FILTER_STOP, "a playable card takes clicks")

	hand.show_hidden(7, Color.RED)
	check(hand.card_count() == 7 and not hand.is_open() and hand.open_values().is_empty(), "a face-down hand shows how many cards, never which")
	check(hand.button_for(1) == null and (hand.get_child(0) as PlayingCard).caption == "", "...and has no numbers to click")
	check((hand.get_child(0) as PlayingCard).side == PlayingCard.CardSide.BACK and (hand.get_child(0) as PlayingCard).tooltip_text == "", "...face-down cards, with no hover text")
	hand.show_hidden(0, Color.RED)
	check(hand.card_count() == 0, "an empty hand draws only empty slots")
	hand.queue_free()


func _test_group_view() -> void:
	print("# group view")
	var view := make("res://games/cutline/scenes/group_view.tscn") as CutlineGroupView
	await process_frame
	view.setup(1, [null, null, null])
	check(view.letter_label.text == "B", "group index 1 is B")
	var group := CutlineGroup.new(1, 10, 3)
	group.add(0, 6, 0)
	group.add(1, 5, 1)
	view.show_group(group, false)
	check(view.limit_label.text == "Limit 10" and view.count_label.text == "Cards  2 / 3" and view.chip_count() == 3, "limit, card count and a chip per slot")
	check(view.chip_at(0).is_hidden() and view.chip_at(1).is_hidden() and view.chip_at(0).value_label.text == "?", "placed cards are face down: no numbers")
	check(view.sum_label.text == "", "...and nothing says what the cards add up to")
	view.show_group(group, false, 1)
	check(view.chip_at(0).value_label.text == "?" and view.chip_at(1).value_label.text == "5", "the seat that may peek sees only its own number")
	view.show_group(group, false, -1, true)
	check(view.chip_at(0).state == CutlineChip.State.PLACED and view.chip_at(0).value_label.text == "6", "an open view (a spectator) shows every number")
	view.show_group(group, false)
	check(view.chip_at(2).state == CutlineChip.State.EMPTY, "placed cards, then an empty slot")
	var chosen: Array = []
	view.chosen.connect(func(index: int) -> void: chosen.append(index))
	click(view)
	check(chosen.is_empty(), "not clickable until told so")
	view.set_targetable(true)
	click(view)
	check(chosen == [1] and view.is_targetable(), "clickable when targetable: it says which group")
	group.add(2, 1, 2)
	view.show_group(group, false)
	view.set_targetable(true)
	check(view.count_label.text.begins_with("FULL") and not view.is_targetable(), "a full group is never a target")
	group.resolve(CutlineGame.points_for)
	view.show_group(group, true)
	check(view.chip_at(0).state == CutlineChip.State.REGISTERED and view.chip_at(1).state == CutlineChip.State.CUT and view.chip_at(2).state == CutlineChip.State.REGISTERED, "counted: 6 + 1 fit under 10, the 5 would not")
	check(view.sum_label.text == "Counted 7 of 10", "the result line: " + view.sum_label.text)
	var counted_log: Array = []
	view.card_counted.connect(func(entry: Dictionary) -> void: counted_log.append(entry["value"]))
	view.show_group(group, false)
	await view.reveal(group, 0.05, func() -> bool: return false)
	check(counted_log == [6, 5, 1], "reveal turns the cards over, then announces each in counting order")
	check(view.sum_label.text == "Counted 7 of 10", "...and ends on the final total")
	var stale := {"now": false}
	counted_log.clear()
	view.show_group(group, false)
	var stopper := func() -> bool: return stale["now"]
	stale["now"] = true
	await view.reveal(group, 0.05, stopper)
	check(counted_log.is_empty(), "a stale reveal (the screen moved on) stops at once")
	view.queue_free()


func _test_bid_and_order_panels() -> void:
	print("# bid panel and order panel")
	var bid := make("res://games/cutline/scenes/bid_panel.tscn") as CutlineBidPanel
	await process_frame
	var bids: Array = []
	bid.bid_submitted.connect(func(amount: int) -> void: bids.append(amount))
	bid.show_bidding("Your bid", 12)
	check(bid.amount == 0 and bid.minus1_button.disabled and not bid.plus1_button.disabled, "starts at zero: can't go lower")
	bid.plus5_button.pressed.emit()
	bid.plus1_button.pressed.emit()
	check(bid.amount == 6 and bid.amount_label.text == "6 coins", "+5 and +1 make 6")
	bid.plus5_button.pressed.emit()
	bid.plus5_button.pressed.emit()
	check(bid.amount == 12 and bid.plus1_button.disabled, "can't bid more than the coins held")
	bid.minus5_button.pressed.emit()
	bid.minus1_button.pressed.emit()
	check(bid.amount == 6, "-5 and - go back down")
	bid.place_button.pressed.emit()
	check(bids == [6], "Place bid sends the amount")
	bid.show_waiting("Your bid is in")
	check(not bid.controls.visible, "once the bid is in the stepper is gone")
	bid.reset()
	check(bid.amount == 0, "reset starts the next bidder at zero")
	bid.queue_free()

	var order := make("res://games/cutline/scenes/order_panel.tscn") as CutlineOrderPanel
	await process_frame
	var seen: Array = []
	order.undo.connect(func() -> void: seen.append("undo"))
	order.cleared.connect(func() -> void: seen.append("clear"))
	order.confirmed.connect(func() -> void: seen.append("confirm"))
	order.show_choosing("You won", 0, 8)
	check(order.undo_button.disabled and order.confirm_button.disabled, "nothing to undo or confirm yet")
	order.show_choosing("You won", 8, 8)
	check(not order.undo_button.disabled and not order.confirm_button.disabled, "a complete order can be confirmed")
	order.undo_button.pressed.emit()
	order.clear_button.pressed.emit()
	order.confirm_button.pressed.emit()
	check(seen == ["undo", "clear", "confirm"], "the buttons say what was pressed")
	order.show_waiting("Player 2 is choosing")
	check(not order.controls.visible, "someone else choosing: no buttons")
	order.queue_free()
