extends SceneTree
## The turn timer in every turn-based game (SettingsSchema.add_turn_timer, GameLogic.turn_clock_serial /
## check_timeout, TurnClock): the option, the timeout rule, online agreement, replays, and the clock on screen.
##   godot --headless --path . --script tests/test_turn_timer_all.gd

## Every turn-based game. Equation Tower is real-time (its phases have clocks of their own) and has no turn timer.
const GAMES: Array[StringName] = [&"card_chess", &"black_and_white", &"middle_race", &"heavy_load_13", &"cutline",
	&"gem_market_exchange", &"otrio"]
## Games where a timeout can't decide the match by itself (Card Chess: a skipped turn moves no piece).
const ENDLESS_ON_TIMEOUTS: Array[StringName] = [&"card_chess"]
const SEED := 4242
const GUEST := 1

var failures := 0


func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)


func _init() -> void:
	run.call_deferred()


func settings_for(descriptor: GameDescriptor, values: Dictionary) -> GameSettings:
	var settings := GameSettings.create(descriptor.settings_schema())
	for key in values:
		settings.set_value(key, values[key])
	return settings


func wait_until(condition: Callable, limit: int = 3000) -> bool:
	var frames := 0
	while not condition.call() and frames < limit:
		frames += 1
		await process_frame
	return condition.call()


## The command that moves a game on when nobody is on the clock (between rounds, before Gem Market's first deal).
func next_round(step: int) -> Dictionary:
	return {"type": "next_round", "deal_seed": 100 + step}


## Plays a whole match on the host's clock alone: every decision times out. Returns every batch of events, and
## checks along the way that a guest copy (fed the guest's share of the events, as online) keeps the same clock.
func play_on_timeouts(descriptor: GameDescriptor, settings: GameSettings, limit: int, with_guest: bool) -> Array:
	var host := descriptor.create_logic()
	var batches: Array = [host.start_match(settings, SEED)]
	var guest: GameLogic = null
	if with_guest:
		guest = descriptor.create_logic()
		guest.set_viewer(GUEST)
		guest.start_match(settings, SEED)
	var agreed := true
	var all_timed_out := true
	var all_moved_on := true
	for step in limit:
		if host.is_match_over():
			break
		var command: Dictionary
		var serial := host.turn_clock_serial()
		if serial < 0:
			command = next_round(step)
		else:
			command = {"type": "timeout", "serial": serial}
		if host.validate(command, 0) != "":
			check(false, "%s: the host accepts %s (%s)" % [descriptor.id, command, host.validate(command, 0)])
			break
		var events := host.execute(command)
		batches.append(events)
		if serial >= 0:
			all_timed_out = all_timed_out and events.any(func(e: Dictionary) -> bool: return StringName(e["type"]) == GameLogic.EV_TIMED_OUT)
			all_moved_on = all_moved_on and host.turn_clock_serial() != serial
		if guest != null:
			if host.uses_event_sync():
				guest.apply_events(host.events_for_player(events, GUEST))
			else:
				guest.execute(command)
			agreed = agreed and guest.turn_clock_serial() == host.turn_clock_serial() and guest.turn_seconds() == host.turn_seconds()
	if with_guest:
		check(all_timed_out, "%s: every timeout reports who ran out of time (timed_out event)" % descriptor.id)
		check(all_moved_on, "%s: every timeout ends that decision (a new one is on the clock)" % descriptor.id)
		check(agreed, "%s: online, the guest's clock always names the same decision as the host's" % descriptor.id)
		if not ENDLESS_ON_TIMEOUTS.has(descriptor.id):
			check(host.is_match_over(), "%s: a whole match can be played by the clock alone (%d commands)" % [descriptor.id, batches.size() - 1])
	return batches


func run() -> void:
	GameTimer.time_scale = 1.0
	for id in GAMES:
		var descriptor := GameRegistry.find(id)
		var schema := descriptor.settings_schema()
		print("# %s" % descriptor.title)

		# The option, as in every game.
		var defaults := GameSettings.create(schema)
		check(schema.has_key(&"turn_timer") and schema.has_key(&"turn_seconds"), "%s offers Turn timer and Time per turn" % id)
		check(not defaults.get_bool(&"turn_timer") and defaults.turn_seconds() == 0, "%s: off by default" % id)
		check(schema.find(&"turn_seconds").shown_when == &"turn_timer", "%s: Time per turn shows only while the timer is on" % id)
		var timed := settings_for(descriptor, {&"turn_timer": true, &"turn_seconds": 20})
		check(timed.turn_seconds() == 20, "%s: the time is adjustable (20 seconds chosen)" % id)

		# The rule's guards.
		var logic := descriptor.create_logic()
		logic.start_match(timed, SEED)
		if logic.turn_clock_serial() < 0:
			logic.execute(next_round(0))
		var serial := logic.turn_clock_serial()
		check(serial >= 0 and logic.turn_seconds() == 20, "%s: once play starts, someone is on a 20 second clock" % id)
		check(logic.validate({"type": "timeout", "serial": serial}, 0) == "", "%s: the host may time out the decision on the clock" % id)
		check(logic.validate({"type": "timeout", "serial": serial}, 2) != "", "%s: a guest may not" % id)
		check(logic.validate({"type": "timeout", "serial": serial + 7}, 0) != "", "%s: a late timeout (another decision) is refused" % id)
		check(logic.validate({"type": "timeout"}, 0) != "", "%s: a timeout must name the decision" % id)
		var untimed := descriptor.create_logic()
		untimed.start_match(settings_for(descriptor, {}), SEED)
		if untimed.turn_clock_serial() < 0:
			untimed.execute(next_round(0))
		check(untimed.turn_seconds() == 0 and untimed.validate({"type": "timeout", "serial": untimed.turn_clock_serial()}, 0) != "",
			"%s: with the timer off there are no timeouts" % id)

		# A whole match on the clock, with a guest following; then again, as a replay would: the same events.
		var first := play_on_timeouts(descriptor, timed, 3000, true)
		var again := play_on_timeouts(descriptor, timed, 3000, false)
		check(var_to_str(first) == var_to_str(again), "%s: what a timeout does comes from the game's state, so a replay repeats it (%d batches)" % [id, first.size()])

	await secrets()
	await screens()
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)


## A timeout that plays for a player keeps their secret from the others, as a move of their own would.
func secrets() -> void:
	print("# secrets stay secret")
	var bw_desc := GameRegistry.find(&"black_and_white")
	var bw := bw_desc.create_logic() as BlackWhiteGame
	bw.start_match(settings_for(bw_desc, {&"turn_timer": true, &"coin_toss_first_round": false}), SEED)
	var placer := bw.current_player_id
	var events := bw.execute({"type": "timeout", "serial": bw.turn_clock_serial()})
	var placed: Dictionary = events.filter(func(e: Dictionary) -> bool: return e["type"] == BlackWhiteGame.EV_TILE_PLACED)[0]
	var seen_by_other: Dictionary = bw.events_for_player(events, 1 - placer).filter(func(e: Dictionary) -> bool: return e["type"] == BlackWhiteGame.EV_TILE_PLACED)[0]
	check(int(placed["tile"]) >= 0 and int(seen_by_other["tile"]) == BlackWhiteGame.NO_TILE and seen_by_other["color"] == placed["color"],
		"Black and White: the tile placed for a timed-out player is hidden from the other (only its colour shows)")

	var hl_desc := GameRegistry.find(&"heavy_load_13")
	var hl := hl_desc.create_logic() as HeavyLoad13Game
	var four := settings_for(hl_desc, {&"turn_timer": true})
	four.set_value(SettingsSchema.PLAYERS_KEY, 4)
	hl.start_match(four, SEED)
	hl.execute({"type": "pick", "player": 0, "card": hl.players[0].hand[0], "coin": "red"})
	check(hl.player_count == 4, "(a four-player table)")
	events = hl.execute({"type": "timeout", "serial": hl.turn_clock_serial(), "player": 2})
	check(hl.players[2].locked and not hl.players[1].locked and not hl.players[3].locked and hl.phase == HeavyLoad13Game.Phase.PICKING,
		"Heavy 13 on a shared device: only the player picking gets a random pick, the ones still waiting keep their turn")
	var locked_for_guest: Array = hl.events_for_player(events, 1).filter(func(e: Dictionary) -> bool: return e["type"] == HeavyLoad13Game.EV_PICK_LOCKED)
	check(locked_for_guest.size() == 1 and int(locked_for_guest[0]["card"]) == HeavyLoad13Game.NO_CARD, "...and the others don't learn it")
	events = hl.execute({"type": "timeout", "serial": hl.turn_clock_serial()})
	check(hl.phase == HeavyLoad13Game.Phase.PLACING, "online, a timeout picks for everyone still choosing, and the picks are revealed")
	check(hl.validate({"type": "timeout", "serial": hl.turn_clock_serial(), "player": 1}, 0) != "", "...and nobody can be named once everyone has picked")

	var cl_desc := GameRegistry.find(&"cutline")
	var cl := cl_desc.create_logic() as CutlineGame
	cl.start_match(settings_for(cl_desc, {&"turn_timer": true}), SEED)
	check(cl.phase == CutlineGame.Phase.BIDDING, "Cutline starts with the bids")
	cl.execute({"type": "bid", "player": 0, "amount": 5})
	cl.execute({"type": "timeout", "serial": cl.turn_clock_serial(), "player": 1})
	check(cl.players[1].bid == 0 and not cl.players[2].has_bid(), "Cutline on a shared device: the one bidding bids 0, the rest still bid")
	cl.execute({"type": "timeout", "serial": cl.turn_clock_serial()})
	check(cl.phase == CutlineGame.Phase.ORDERING and cl.bid_winner == 0, "online, everyone still bidding bids 0; the top bid wins")
	cl.execute({"type": "timeout", "serial": cl.turn_clock_serial()})
	check(cl.phase == CutlineGame.Phase.DRAFTING and cl.base_order == [0, 1, 2, 3, 4, 5, 6, 7], "out of time to set the order: round the table from the winner")


## Every game's screen: the line runs along the bottom once play starts, and when it runs out the turn is timed out
## and a "Time's up" notice says so.
func screens() -> void:
	root.get_window().size = Vector2i(1280, 720)
	Motion.speed_scale = 25.0
	for id in GAMES:
		var descriptor := GameRegistry.find(id)
		print("# %s on screen (shared device)" % descriptor.title)
		var controller := LocalController.new()
		controller.descriptor = descriptor
		root.add_child(controller)
		var holder: Array = []
		controller.match_started.connect(func() -> void:
			var built := descriptor.instantiate_screen()
			root.add_child(built)
			built.bind(controller)
			holder.append(built))
		controller.start_match(settings_for(descriptor, {&"turn_timer": true, &"turn_seconds": 20}))
		await process_frame
		var screen: Control = holder[0]
		var clock: TurnClock = screen.get_node("TurnClock")
		var logic := controller.logic
		check(await wait_until(func(): return clock.bar.visible and clock.timer.is_counting()), "%s: once play starts the clock runs and the line shows" % id)
		var screen_width := screen.size.x
		check(clock.bar.bar_rect().size.x > screen_width * 0.95, "%s: a fresh decision starts with the full line (%.0f of %.0f px)" % [id, clock.bar.bar_rect().size.x, screen_width])
		check(clock.serial == logic.turn_clock_serial(), "%s: it counts the decision the rules are waiting for" % id)
		var before := logic.turn_clock_serial()
		GameTimer.time_scale = 40.0
		check(await wait_until(func(): return logic.turn_clock_serial() != before), "%s: when the time runs out the decision is made for the player" % id)
		GameTimer.time_scale = 1.0
		if clock.show_notices:
			check(clock.notice.visible and clock.notice_label.text.begins_with("Time's up"), "%s: a notice says so: \"%s\"" % [id, clock.notice_label.text])
		if logic.turn_clock_serial() >= 0:
			check(await wait_until(func(): return clock.serial == logic.turn_clock_serial() and clock.timer.fraction_left() > 0.95),
				"%s: the next decision gets the full time" % id)
		controller.shutdown()
		screen.queue_free()
		controller.queue_free()
		await process_frame

	print("# no timer, no line")
	var plain := LocalController.new()
	var bw := GameRegistry.find(&"black_and_white")
	plain.descriptor = bw
	root.add_child(plain)
	var held: Array = []
	plain.match_started.connect(func() -> void:
		var built := bw.instantiate_screen()
		root.add_child(built)
		built.bind(plain)
		held.append(built))
	plain.start_match(settings_for(bw, {}))
	for frame in 30:
		await process_frame
	var plain_clock: TurnClock = held[0].get_node("TurnClock")
	check(not plain_clock.bar.visible and not plain_clock.timer.is_running(), "without the timer there is no clock and no line")
	Motion.speed_scale = 1.0
