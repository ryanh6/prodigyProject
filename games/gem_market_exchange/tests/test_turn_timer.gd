extends SceneTree
## The turn timer option: the setting, the "timeout" rule (out of time = no swap), the options screen, and the line
## along the bottom of the screen:
##   godot --headless --path . --script games/gem_market_exchange/tests/test_turn_timer.gd

const AME6 := 1
const DIA5 := 2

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


func dealt_game(values: Dictionary) -> GemMarketExchangeGame:
	var game := GemMarketExchangeGame.new()
	game.start_match(settings_with(values), 1)
	game.execute({"type": "next_round", "deal_seed": 21})
	return game


func wait_until(condition: Callable, limit: int = 3000) -> bool:
	var frames := 0
	while not condition.call() and frames < limit:
		frames += 1
		await process_frame
	return condition.call()


func run() -> void:
	var descriptor := GameRegistry.find(&"gem_market_exchange")
	var schema := descriptor.settings_schema()

	print("# the option")
	var defaults := GameSettings.create(schema)
	check(schema.has_key(&"turn_timer") and schema.has_key(&"turn_seconds"), "Turn timer and Time per turn are offered")
	check(not defaults.get_bool(&"turn_timer") and defaults.turn_seconds() == 0, "by default there is no timer")
	check(defaults.get_int(&"turn_seconds") == 60, "Time per turn defaults to one minute")
	check(schema.find(&"turn_seconds").shown_when == &"turn_timer", "Time per turn belongs to Turn timer (shown only while it is on)")
	check(settings_with({&"turn_timer": true}).turn_seconds() == 60, "turning the timer on: one minute per turn")
	check(settings_with({&"turn_timer": true, &"turn_seconds": 30}).turn_seconds() == 30, "...or the time chosen")
	check(settings_with({&"turn_seconds": 30}).turn_seconds() == 0, "a time chosen with the timer off is no timer")
	var labels: Array = schema.find(&"turn_seconds").choices.map(func(c: Dictionary) -> String: return c["label"])
	check(labels.has("1 minute") and labels.has("30 seconds") and labels.has("5 minutes"), "the times read as words: " + ", ".join(labels))

	print("# the rule: out of time, no swap")
	var game := dealt_game({&"turn_timer": true})
	check(game.turn_seconds() == 60, "the match has a one-minute turn timer")
	var up := game.current_player_id()
	var holdings_before := game.holdings
	var common_before := game.common
	var discard_before := game.discard
	check(game.validate({"type": "timeout", "serial": game.turn_serial()}, 3) != "", "only the host keeps the clock (a guest's timeout is refused)")
	check(game.validate({"type": "timeout", "serial": game.turn_serial() + 1}, -1) != "", "a timeout naming another turn is refused")
	check(game.validate({"type": "timeout"}, -1) != "", "a timeout must name the turn")
	var serial := game.turn_serial()
	var events := game.execute({"type": "timeout", "serial": serial})
	check(events.size() == 1 and events[0]["type"] == GemMarketExchangeGame.EV_TIMED_OUT and int(events[0]["player_id"]) == up, "a timed_out event for the player up")
	check(game.holdings == holdings_before and game.common == common_before and game.discard == discard_before, "nothing moved: everyone keeps their card")
	check(game.current_player_id() != up and game.turn_index == 1, "the turn passed to the next player")
	check(game.swap_log[-1] == {"actor": up, "zone": "timeout", "index": -1}, "the public log says the player ran out of time")
	check(game.validate({"type": "timeout", "serial": serial}, -1) != "", "the same timeout again (late) is refused")
	check(game.validate({"type": "pass"}, -1) != "", "passing is still not a move a player can make")

	var bomb := dealt_game({&"turn_timer": true})
	var bomb_seat := bomb.current_player_id()
	bomb.players[bomb_seat].card = AME6
	bomb.execute({"type": "timeout", "serial": bomb.turn_serial()})
	check(bomb.card_of(bomb_seat) == AME6, "a player holding an amethyst who runs out of time keeps it")

	var no_timer := dealt_game({})
	check(no_timer.validate({"type": "timeout", "serial": no_timer.turn_serial()}, -1) != "", "without the timer there is no timeout")

	var ending := dealt_game({&"turn_timer": true})
	while ending.turn_index < ending.draft_order.size() - 1:
		ending.execute({"type": "timeout", "serial": ending.turn_serial()})
	var last := ending.execute({"type": "timeout", "serial": ending.turn_serial()})
	check(last.size() == 2 and last[1]["type"] == GemMarketExchangeGame.EV_REVEALED and ending.is_revealed(), "the last turn running out ends the round (the reveal follows)")

	print("# online: a guest sees the timeout and stays in step")
	var host := dealt_game({&"turn_timer": true})
	var guest := GemMarketExchangeGame.new()
	guest.set_viewer(5)
	guest.start_match(settings_with({&"turn_timer": true}), 1)
	guest.from_dict(host.snapshot_for_player(5))
	guest.set_viewer(5)
	guest.apply_events(host.events_for_player(host.execute({"type": "timeout", "serial": host.turn_serial()}), 5))
	check(guest.turn_index == host.turn_index and guest.turn_serial() == host.turn_serial() and guest.swap_log == host.swap_log, "the guest's copy moved on to the same turn")
	var saved := GemMarketExchangeGame.new()
	saved.from_dict(host.to_dict())
	check(saved.turn_seconds() == 60 and saved.swap_log[-1]["zone"] == "timeout", "a saved match keeps the timer and the log")

	print("# bots read a timed-out turn as nothing moving")
	var memory_game := dealt_game({&"turn_timer": true})
	var hard := BotBrain.for_descriptor(descriptor, "hard")
	memory_game.execute({"type": "timeout", "serial": memory_game.turn_serial()})
	var move: Dictionary = hard.choose(memory_game, memory_game.current_player_id())
	check(memory_game.validate(move, memory_game.current_player_id()) == "", "a bot after a timeout still makes a legal move")

	print("# the options screen")
	root.get_window().size = Vector2i(1280, 720)
	var options: OptionScreen = load("res://scenes/core/option_screen.tscn").instantiate()
	root.add_child(options)
	var editing := GameSettings.create(schema)
	options.bind(editing, descriptor)
	await process_frame
	check(options.control_for(&"turn_timer") is CheckButton and not options.row_for(&"turn_seconds").visible, "Turn timer is a toggle, off; Time per turn is hidden")
	(options.control_for(&"turn_timer") as CheckButton).button_pressed = true
	await process_frame
	var picker := options.control_for(&"turn_seconds") as OptionButton
	check(options.row_for(&"turn_seconds").visible and picker.get_item_text(picker.selected) == "1 minute", "turning it on shows Time per turn, set to 1 minute")
	check(editing.turn_seconds() == 60, "...and the match will have one minute per turn")
	for index in picker.item_count:
		if picker.get_item_metadata(index) == 30:
			picker.select(index)
			picker.item_selected.emit(index)
	check(editing.turn_seconds() == 30, "choosing 30 seconds sets it")
	(options.control_for(&"turn_timer") as CheckButton).button_pressed = false
	await process_frame
	check(not options.row_for(&"turn_seconds").visible and editing.turn_seconds() == 0, "turning it off hides the time again: no timer")
	options.queue_free()

	print("# the screen: a line along the bottom of the screen (shared device)")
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
	controller.start_match(settings_with({&"turn_timer": true, &"turn_seconds": 60}))
	await process_frame
	var s: GemMarketExchangeScreen = holder[0]
	var g: GemMarketExchangeGame = s.game
	check(not s.timer_bar.visible, "no line while the cards are being dealt")
	await wait_until(func(): return g.phase == GemMarketExchangeGame.Phase.SWAPPING and not s._dealing and not s._events.is_busy())
	await wait_until(func(): return s.timer_bar.visible)
	var screen_rect := Rect2(Vector2.ZERO, Vector2(root.get_window().size))
	var bar_global := Rect2(s.timer_bar.global_position, s.timer_bar.size)
	check(s.timer_bar.visible and s.turn_clock.is_counting(), "once the table is still, the clock runs and the line shows")
	check(absf(bar_global.size.x - screen_rect.size.x) < 1.0 and absf(bar_global.end.y - screen_rect.end.y) < 1.0 and bar_global.position.x == 0.0, "the line hugs the bottom of the screen, left to right")
	check(s.timer_bar.bar_rect().size.x > screen_rect.size.x * 0.97, "at the start it covers the whole bottom (%.0f of %.0f px)" % [s.timer_bar.bar_rect().size.x, screen_rect.size.x])
	# Half the time gone: the line reaches halfway.
	s.turn_clock._left = s.turn_clock.duration * 0.5
	await process_frame
	check(absf(s.timer_bar.bar_rect().size.x - screen_rect.size.x * 0.5) < screen_rect.size.x * 0.02 and s.timer_bar.bar_rect().position.x == 0.0, "half the time left: from the left edge to halfway (%.0f px)" % s.timer_bar.bar_rect().size.x)
	check(not s.timer_bar.is_low(), "...still the normal colour")
	s.turn_clock._left = 8.0
	await process_frame
	check(s.timer_bar.is_low(), "in the last ten seconds it turns red")

	# Run the clock out: the host's screen sends the timeout and Player 1 keeps their card.
	var first := g.current_player_id()
	var first_card := g.card_of(first)
	var serial_before := g.turn_serial()
	GameTimer.time_scale = 50.0
	check(await wait_until(func(): return g.turn_serial() != serial_before), "when the time runs out the turn ends by itself")
	GameTimer.time_scale = 1.0
	check(g.card_of(first) == first_card and g.swap_log[-1]["zone"] == "timeout", "%s didn't swap: same card, 'timeout' in the log" % PlayerInfo.display_name(first))
	check(s.status_label.text.contains("Time's up") and s.status_label.text.contains(PlayerInfo.display_name(first)), "the status line says so: " + s.status_label.text)
	check(not s.timer_bar.visible, "the line is gone while that is shown")
	await wait_until(func(): return not s._events.is_busy() and s.timer_bar.visible)
	check(s.timer_bar.visible and s.timer_bar.bar_rect().size.x > screen_rect.size.x * 0.97, "the next player gets a fresh, full line")

	# A move in time stops the clock for that turn and starts a new one for the next.
	var serial_now := g.turn_serial()
	s._on_seat_chosen((g.current_player_id() + 2) % 9)
	check(g.turn_serial() != serial_now and g.swap_log[-1]["zone"] == "player", "a swap made in time is a normal swap")
	await wait_until(func(): return not s._events.is_busy() and s.timer_bar.visible)
	check(s._clock_serial == g.turn_serial() and s.turn_clock.fraction_left() > 0.97, "...and the next turn starts with the full time")

	print("# no timer: no line")
	var plain_controller := LocalController.new()
	plain_controller.descriptor = descriptor
	root.add_child(plain_controller)
	var plain_holder: Array = []
	plain_controller.match_started.connect(func() -> void:
		plain_controller.local_player_id = -1
		var built := descriptor.instantiate_screen()
		root.add_child(built)
		built.bind(plain_controller)
		plain_holder.append(built))
	plain_controller.start_match(settings_with({}))
	await process_frame
	var p: GemMarketExchangeScreen = plain_holder[0]
	await wait_until(func(): return p.game.phase == GemMarketExchangeGame.Phase.SWAPPING and not p._dealing and not p._events.is_busy())
	await process_frame
	check(not p.timer_bar.visible and not p.turn_clock.is_running(), "without the timer there is no clock and no line")

	print("\nFAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
