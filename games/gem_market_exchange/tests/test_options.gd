extends SceneTree
## The match options: the number of rounds, and cursed mode (the discard becomes the cursed zone):
##   godot --headless --path . --script games/gem_market_exchange/tests/test_options.gd

const AME4 := 0
const AME6 := 1
const DIA5 := 2
const DIA6 := 3
const EME5 := 4
const EME4 := 5
const SAP3 := 6
const SAP3B := 7
const SAP2 := 8
const RUB2 := 9
const RUB2B := 10
const RUB1 := 11
const RUB1B := 12

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()


func settings_with(values: Dictionary) -> GameSettings:
	var settings := GameSettings.create(GameRegistry.find(&"gem_market_exchange").settings_schema())
	for key in values:
		settings.set_value(key, values[key])
	return settings


func new_game(values: Dictionary) -> GemMarketExchangeGame:
	var game := GemMarketExchangeGame.new()
	game.start_match(settings_with(values), 1)
	return game


## Plays every turn of the current round with legal swaps (with the next player, or a common card).
func play_round(game: GemMarketExchangeGame) -> Array:
	var events: Array = []
	var guard := 0
	while game.phase == GemMarketExchangeGame.Phase.SWAPPING and guard < 100:
		guard += 1
		var seat := game.current_player_id()
		var command := {"type": "swap", "zone": "player", "index": (seat + 1) % 9}
		if guard % 2 == 0 and not game.must_swap_with_player(seat):
			command = {"type": "swap", "zone": "common", "index": guard % 3}
		if game.validate(command, -1) != "":
			command = {"type": "swap", "zone": "player", "index": (seat + 1) % 9}
		events.append_array(game.execute(command))
	return events


## Puts exactly these cards on the table and reveals at once (as if the last turn had just been played).
func reveal_with(game: GemMarketExchangeGame, player_cards: Array, common_cards: Array, discard_card: int, takes: Dictionary = {}) -> Dictionary:
	for seat in 9:
		game.players[seat].start_round(int(player_cards[seat]))
		game.players[seat].bomb_takes = int(takes.get(seat, 0))
	game.table.deal(common_cards, discard_card)
	game.turn_index = game.draft_order.size()
	var events := game._finish_if_done()
	return events[-1]


func run() -> void:
	var descriptor := GameRegistry.find(&"gem_market_exchange")
	var schema := descriptor.settings_schema()

	print("# the options")
	check(schema.has_key(&"rounds") and schema.has_key(&"cursed"), "the game offers Rounds and Cursed mode")
	var defaults := GameSettings.create(schema)
	check(defaults.get_int(&"rounds") == 3 and not defaults.get_bool(&"cursed"), "by default: three rounds, not cursed")
	var clamped := settings_with({&"rounds": 99})
	check(clamped.get_int(&"rounds") == GemMarketExchangeGame.MAX_ROUNDS, "Rounds can't go past %d" % GemMarketExchangeGame.MAX_ROUNDS)
	check(settings_with({&"rounds": 0}).get_int(&"rounds") == GemMarketExchangeGame.MIN_ROUNDS, "...or below %d" % GemMarketExchangeGame.MIN_ROUNDS)

	print("# scoring a cursed card")
	var common := [EME4, SAP3, SAP2]
	check(GemMarketCards.card_points(EME5, common) == 5, "not cursed: an emerald 5 with one emerald in the common zone scores 5")
	check(GemMarketCards.card_points(EME5, common, EME4) == -5, "cursed by an emerald: it scores -5 (no multiplier)")
	check(GemMarketCards.card_points(SAP3B, common, EME4) == 6, "a sapphire isn't cursed by an emerald: still 3 x 2")
	check(GemMarketCards.card_points(DIA6, common, DIA5) == -6, "a diamond 6 cursed by the other diamond scores -6")
	check(GemMarketCards.card_points(AME6, common, AME4) == 6, "an amethyst -6 cursed by the other amethyst scores +6")
	check(GemMarketCards.card_points(AME4, common, AME6) == 4, "an amethyst -4 cursed scores +4")
	check(GemMarketCards.card_points(RUB1, common, GemMarketCards.UNKNOWN) == 0, "no cursed card (normal mode): nothing is cursed")

	print("# a cursed round, end to end")
	var cursed := new_game({&"cursed": true})
	check(cursed.is_cursed_mode() and cursed.total_rounds() == 3, "cursed mode is on, three rounds")
	cursed.execute({"type": "next_round", "deal_seed": 7})
	var players_cards := [AME6, EME5, AME4, DIA6, SAP3B, RUB2, RUB2B, RUB1, RUB1B]
	var revealed := reveal_with(cursed, players_cards, [EME4, SAP3, SAP2], DIA5, {2: 1})   # Player 3 took an amethyst: +3
	var gains: Array = revealed["gains"]
	check(gains[3] == -6, "the diamond 6 is cursed by the diamond in the cursed zone: -6 (got %d)" % gains[3])
	check(gains[0] == -6, "the amethyst -6 isn't cursed by a diamond: still -6")
	check(gains[1] == 5 and gains[4] == 6, "emerald and sapphire score as usual")
	check(gains[2] == -4 + GemMarketCards.BOMB_BONUS, "the +3 for taking an amethyst still counts")
	check(cursed.last_card_points[3] == -6 and cursed.scores[3] == -6, "the reveal records the cursed points")

	var amethyst_curse := new_game({&"cursed": true})
	amethyst_curse.execute({"type": "next_round", "deal_seed": 7})
	revealed = reveal_with(amethyst_curse, [AME6, EME5, DIA5, DIA6, SAP3B, RUB2, RUB2B, RUB1, RUB1B], [EME4, SAP3, SAP2], AME4)
	check(revealed["gains"][0] == 6, "the amethyst -6, cursed by the amethyst -4: +6")

	var plain := new_game({})
	plain.execute({"type": "next_round", "deal_seed": 7})
	revealed = reveal_with(plain, players_cards, [EME4, SAP3, SAP2], DIA5)
	check(revealed["gains"][3] == 6, "without cursed mode the discard curses nothing: the diamond 6 scores 6")

	print("# the cursed card stays secret until the reveal")
	var host := new_game({&"cursed": true})
	var guest := GemMarketExchangeGame.new()
	guest.set_viewer(4)
	guest.start_match(settings_with({&"cursed": true}), 1)
	guest.apply_events(host.events_for_player(host.execute({"type": "next_round", "deal_seed": 99}), 4))
	check(guest.discard == GemMarketCards.UNKNOWN and guest.cursed_card() == GemMarketCards.UNKNOWN, "a guest doesn't know the cursed card while the round is played")
	check(guest.is_cursed_mode(), "...but knows it is cursed mode (the settings are public)")
	guest.apply_events(host.events_for_player(play_round(host), 4))
	check(guest.discard == host.discard and guest.scores == host.scores, "at the reveal the guest sees the cursed card and the same scores")

	print("# the number of rounds")
	for wanted in [1, 5]:
		var game := new_game({&"rounds": wanted})
		var rounds_played := 0
		while game.phase != GemMarketExchangeGame.Phase.MATCH_OVER and rounds_played < 20:
			game.execute({"type": "next_round", "deal_seed": 100 + rounds_played})
			play_round(game)
			rounds_played += 1
		check(rounds_played == wanted and game.history.size() == wanted, "Rounds = %d: the match ends after %d round(s) (played %d)" % [wanted, wanted, rounds_played])
	var saved := new_game({&"rounds": 6, &"cursed": true})
	var restored := GemMarketExchangeGame.new()
	restored.from_dict(saved.to_dict())
	check(restored.total_rounds() == 6 and restored.is_cursed_mode(), "a saved match keeps its options")
	var old_save := saved.to_dict()
	old_save["settings"] = {}
	var old_game := GemMarketExchangeGame.new()
	old_game.from_dict(old_save)
	check(old_game.total_rounds() == 3 and not old_game.is_cursed_mode(), "a match saved before the options existed: three rounds, not cursed")

	print("# bots in cursed mode")
	var bot_game := new_game({&"cursed": true, &"rounds": 2})
	var brains: Array = []
	for seat in 9:
		brains.append(BotBrain.for_descriptor(descriptor, ["easy", "medium", "hard"][seat % 3]))
	var illegal := 0
	var guard := 0
	while bot_game.phase != GemMarketExchangeGame.Phase.MATCH_OVER and guard < 200:
		guard += 1
		if bot_game.phase != GemMarketExchangeGame.Phase.SWAPPING:
			bot_game.execute({"type": "next_round", "deal_seed": guard})
			continue
		var seat := bot_game.current_player_id()
		var move: Dictionary = brains[seat].choose(bot_game, seat)
		if bot_game.validate(move, seat) != "":
			illegal += 1
			move = {"type": "swap", "zone": "player", "index": (seat + 1) % 9}
		bot_game.execute(move)
	check(bot_game.phase == GemMarketExchangeGame.Phase.MATCH_OVER and illegal == 0, "Easy, Medium and Hard bots finish a cursed two-round match with only legal moves")
	var hard := BotBrain.for_descriptor(descriptor, "hard")
	# One guess at the table: Player 2 holds the diamond 6 and the cursed zone holds the diamond 5.
	var layout := {"p1": DIA6, "c0": EME4, "c1": SAP3, "c2": SAP2, "d": DIA5}
	check(hard._value({"zone": "player", "index": 1}, RUB1, layout, [EME4, SAP3, SAP2], true) == -6.0, "a bot counts a cursed card as minus its number")
	check(hard._value({"zone": "discard", "index": 0}, DIA6, layout, [EME4, SAP3, SAP2], true) == -5.0, "...and knows that the card it leaves in the cursed zone is the curse")

	print("# the screen, cursed and five rounds (shared device)")
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 25.0
	var controller := LocalController.new()
	controller.descriptor = descriptor
	root.add_child(controller)
	var holder: Array = []
	controller.match_started.connect(func() -> void:
		controller.local_player_id = -1
		var built := descriptor.instantiate_screen()
		root.add_child(built)
		built.bind(controller)
		holder.append(built))
	controller.start_match(settings_with({&"cursed": true, &"rounds": 5}))
	for i in 30:
		await process_frame
	var s: GemMarketExchangeScreen = holder[0]
	var game: GemMarketExchangeGame = s.game
	check(s.round_label.text == "Round 1 of 5", "the round counter counts to five: " + s.round_label.text)
	check(s.board.cursed_label.is_visible_in_tree() and s.board.cursed_label.text == "Cursed zone", "the discard is labelled the cursed zone")
	if game.must_swap_with_player(game.current_player_id()):   # the deal is random: an amethyst must go to a player
		game.players[game.current_player_id()].card = DIA5   # (only for this check of the wording)
		s._refresh_input()
	check(s.status_label.text.contains("cursed zone") and not s.status_label.text.contains("discard"), "the status line says cursed zone: " + s.status_label.text)
	# Play the round out, then watch the reveal: the cursed zone must turn over before any player's card.
	var order_ok := [true]
	var seen_curse := [false]
	var watch := func() -> void:
		if not s._revealing:
			return
		if s.board.discard.face_up:
			seen_curse[0] = true
		elif s.card_views.any(func(v: GemMarketCardView) -> bool: return v.face_up):
			order_ok[0] = false
	process_frame.connect(watch)
	var guard2 := 0
	while game.phase == GemMarketExchangeGame.Phase.SWAPPING and guard2 < 40:
		guard2 += 1
		var seat := game.current_player_id()
		controller.submit({"type": "swap", "zone": "player", "index": (seat + 1) % 9})
	var wait := 0
	while (s._revealing or s._events.is_busy() or not seen_curse[0]) and wait < 2000:
		wait += 1
		await process_frame
	process_frame.disconnect(watch)
	check(seen_curse[0] and order_ok[0], "at the reveal the cursed zone turns over before the players' cards")
	check(s.status_label.text.contains("cursed gem: " + GemMarketCards.kind_of(game.discard)), "after the reveal the status names the cursed gem: " + s.status_label.text)

	var normal_controller := LocalController.new()
	normal_controller.descriptor = descriptor
	root.add_child(normal_controller)
	var normal_holder: Array = []
	normal_controller.match_started.connect(func() -> void:
		normal_controller.local_player_id = -1
		var built := descriptor.instantiate_screen()
		root.add_child(built)
		built.bind(normal_controller)
		normal_holder.append(built))
	normal_controller.start_match(settings_with({}))
	for i in 30:
		await process_frame
	var n: GemMarketExchangeScreen = normal_holder[0]
	if n.game.must_swap_with_player(n.game.current_player_id()):   # a random amethyst changes the wording
		n.game.players[n.game.current_player_id()].card = DIA5
		n._refresh_input()
	check(not n.board.cursed_label.visible and n.status_label.text.contains("discard") and n.round_label.text == "Round 1 of 3", "a normal match: no cursed label, 'the discard', three rounds")

	print("\nFAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
