extends SceneTree
## CardDeck (a deck in the rules) and CardDeckView (a deck on the table: shuffle, deal, collect):
##   godot --headless --path . --script tests/test_card_deck.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()


## Gem Market Exchange's shuffle exactly as it was written before CardDeck existed: replays depend on it.
func old_gem_shuffle(deal_seed: int, count: int) -> Array[int]:
	var shuffler := RandomNumberGenerator.new()
	shuffler.seed = deal_seed
	var deck: Array[int] = []
	for card in count:
		deck.append(card)
	for position in range(deck.size() - 1, 0, -1):
		var other := shuffler.randi() % (position + 1)
		var kept := deck[position]
		deck[position] = deck[other]
		deck[other] = kept
	return deck


func run() -> void:
	print("# CardDeck: the rules' deck")
	var deck := CardDeck.numbered(5)
	check(deck.cards == [0, 1, 2, 3, 4] and deck.size() == 5, "numbered(5) is 0..4, 0 on top")
	check(CardDeck.of([7, 8]).cards == [7, 8], "of() keeps the order given")
	var same := true
	for deal_seed in [0, 1, 42, 12345, -9, 987654321]:
		same = same and CardDeck.numbered(13).shuffle_with_seed(deal_seed).cards == old_gem_shuffle(deal_seed, 13)
	check(same, "shuffle_with_seed shuffles exactly as Gem Market always has (old replays deal the same cards)")
	check(CardDeck.numbered(20).shuffle_with_seed(5).cards != CardDeck.numbered(20).shuffle_with_seed(6).cards, "different seeds, different orders")
	var shuffled := CardDeck.numbered(20).shuffle_with_seed(3)
	var sorted := shuffled.cards.duplicate()
	sorted.sort()
	check(sorted == CardDeck.numbered(20).cards, "a shuffle keeps every card exactly once")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	check(CardDeck.numbered(10).shuffle(rng).size() == 10, "shuffle(rng) takes a game's own generator")

	deck = CardDeck.numbered(6)
	check(deck.draw(2) == [0, 1] and deck.cards == [2, 3, 4, 5], "draw takes from the top")
	check(deck.draw_one() == 2 and deck.peek(2) == [3, 4] and deck.size() == 3, "draw_one and peek")
	check(deck.draw(10) == [3, 4, 5] and deck.is_empty(), "drawing more than is left takes what is left")
	check(deck.draw_one() == -1 and deck.draw_one(99) == 99, "an empty deck gives the 'empty' value")
	deck.put_on_top([8, 9])
	deck.put_on_bottom([1])
	check(deck.cards == [8, 9, 1], "put_on_top / put_on_bottom")

	var hands := CardDeck.numbered(7).deal_hands(3, 2)
	check(hands == [[0, 3], [1, 4], [2, 5]], "deal_hands deals round the table, one card at a time")
	check(CardDeck.numbered(7).deal_hands(3, 2, false) == [[0, 1], [2, 3], [4, 5]], "...or a hand at a time")
	check(CardDeck.numbered(4).deal_hands(3, 2) == [[0, 3], [1], [2]], "a deck that runs out leaves the last hands short")
	check(CardDeck.deal_order(3, 2) == [0, 1, 2, 0, 1, 2], "deal_order: where each dealt card goes")
	var restored := CardDeck.from_dict(shuffled.to_dict())
	check(restored.cards == shuffled.cards and restored != shuffled, "to_dict / from_dict round-trip")
	check(shuffled.copy().cards == shuffled.cards, "copy")

	print("# Gem Market Exchange deals from a CardDeck")
	var dealt := GemMarketCards.deal_from_seed(777, 9)
	var expected := old_gem_shuffle(777, 13)
	check(dealt["holdings"] == expected.slice(0, 9) and dealt["common"] == expected.slice(9, 12) and dealt["discard"] == expected[12], "the same cards in the same places as before")
	check((dealt["left_over"] as Array).is_empty() and GemMarketCards.cards_left_over(9) == GemMarketCards.card_count() - 13, "with 13 cards nothing is left over; extra cards would stay in the deck")
	check(GemMarketCards.card_count() == GemMarketCards.CARDS.size(), "the deck is every card in the list (add a card there and it is in the deck)")

	print("# CardDeckView: the deck on the table")
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 20.0
	var host := Control.new()
	host.size = Vector2(1280, 720)
	root.add_child(host)
	var view := CardDeckView.new()
	view.show_count = true
	host.add_child(view)
	view.set_card_height(120.0)
	view.position = Vector2(600, 300)
	view.set_count(30)
	await process_frame
	var layers := view.get_children().filter(func(n: Node) -> bool: return n is PlayingCard)
	check(view.count == 30 and layers.size() == CardDeckView.MAX_LAYERS, "30 cards: the count is kept, %d layers are drawn" % CardDeckView.MAX_LAYERS)
	check(layers.all(func(c: PlayingCard) -> bool: return not c.is_face_up() and not c.is_empty()), "every layer is face down")
	check(view._count_label.visible and view._count_label.text == "30", "the count is written under the stack")
	check(view.size == PlayingCard.size_for(120.0), "the control is one card big")

	var shuffle_seen := [false]
	var spread_seen := [false]
	var watch_shuffle := func() -> void:
		if view.activity == &"shuffle":
			shuffle_seen[0] = true
			for c in layers:
				if absf((c as Control).position.x) > 20.0:
					spread_seen[0] = true
	process_frame.connect(watch_shuffle)
	await view.shuffle()
	process_frame.disconnect(watch_shuffle)
	check(shuffle_seen[0] and spread_seen[0], "shuffle: the deck splits (cards slide apart)...")
	layers = view.get_children().filter(func(n: Node) -> bool: return n is PlayingCard)
	var at_rest := true
	for index in view._layers.size():
		at_rest = at_rest and view._layers[index].position.is_equal_approx(view._layer_offset(index)) and is_zero_approx(view._layers[index].rotation)
	check(at_rest and view.count == 30 and view.activity == &"", "...and comes back together: squared up, same count, not busy")

	var targets: Array = []
	for index in 5:
		targets.append(Rect2(Vector2(100 + index * 150, 40), PlayingCard.size_for(80.0)))
	var landed: Array = []
	var ghosts_seen := [0]
	var watch_deal := func() -> void:
		var flying := host.get_children().filter(func(n: Node) -> bool: return n is PlayingCard)
		ghosts_seen[0] = maxi(ghosts_seen[0], flying.size())
		for g in flying:
			if (g as PlayingCard).is_face_up():
				ghosts_seen[0] = -999   # a dealt card must fly face down
	process_frame.connect(watch_deal)
	await view.deal(targets, host, func(index: int) -> void: landed.append(index))
	process_frame.disconnect(watch_deal)
	check(landed == [0, 1, 2, 3, 4], "deal: each card lands in turn, and on_land says where")
	check(view.count == 25 and view._count_label.text == "25", "the deck shrinks by one per card dealt")
	check(ghosts_seen[0] > 1, "cards fly face down, several in the air at once (%d)" % ghosts_seen[0])
	await process_frame
	check(host.get_children().filter(func(n: Node) -> bool: return n is PlayingCard and not n.is_queued_for_deletion()).is_empty(), "the flying copies are gone once they land")

	var small := CardDeckView.new()
	host.add_child(small)
	small.set_card_height(80.0)
	small.set_count(2)
	var small_landed: Array = []
	await small.deal(targets, host, func(index: int) -> void: small_landed.append(index))
	check(small_landed == [0, 1] and small.is_empty() and small._layers.is_empty(), "a deck that runs out deals what it has and is empty")

	var on_table: Array = []
	for index in 3:
		var card := PlayingCard.new()
		host.add_child(card)
		card.set_card_height(80.0)
		card.position = Vector2(100 + index * 120, 500)
		card.show_face(null, "%d" % index)
		on_table.append(card)
	await process_frame
	var left: Array = []
	var collect_seen := [false]
	var watch_collect := func() -> void:
		if view.activity == &"collect":
			collect_seen[0] = true
	process_frame.connect(watch_collect)
	await view.collect(on_table, host, func(index: int) -> void:
		left.append(index)
		(on_table[index] as PlayingCard).show_empty())
	process_frame.disconnect(watch_collect)
	check(collect_seen[0] and left == [0, 1, 2] and view.count == 28, "collect: the cards fly back in and the deck grows (%d)" % view.count)
	check(on_table.all(func(c: PlayingCard) -> bool: return c.is_empty()), "on_leave emptied each place as its card left")

	var themed := CardDeckView.new()
	themed.card_factory = func() -> PlayingCard:
		var gem := GemMarketCardView.new()
		gem.show_back()
		return gem
	host.add_child(themed)
	themed.set_count(3)
	check(themed._layers.all(func(c: PlayingCard) -> bool: return c is GemMarketCardView and c.back_texture == GemMarketArt.back()), "card_factory: a game's own card backs (Gem Market's)")
	Motion.speed_scale = 1.0

	print("\nFAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
