extends SceneTree
## Equation Tower's bots, headless:
##   godot --headless --path . --script games/equation_tower/tests/test_bots.gd
##
## Whole matches with every seat a bot, at each difficulty, through validate/execute. Nobody else is there to keep the
## clock, so when no bot wants to act the harness plays the host's screen and sends the timeout. Then the real
## plumbing: a solo game against bots (BotController), where seat 0 never acts and the clock is kept by the screen.

var failures := 0


func check(condition: bool, label: String) -> bool:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)
	return condition


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	BotBrain.think_scale = 0.0
	MatchHistory.recording_enabled = false
	var game: GameDescriptor = GameRegistry.find(&"equation_tower")
	check(game.supports_bots() and game.settings_schema().has_key(SettingsSchema.BOT_LEVEL_KEY), "Equation Tower has bots and a difficulty option")
	var stats := {}
	for level_name in BotBrain.LEVEL_NAMES:
		print("# whole matches, %s bots" % level_name)
		stats[level_name] = _full_match(game, level_name, 300 + level_name.length())
	check(float(stats["hard"]["built"]) / maxf(stats["hard"]["tries"], 1.0) >= 0.9, "hard bots build what they declare (%d of %d)" % [stats["hard"]["built"], stats["hard"]["tries"]])
	check(float(stats["medium"]["built"]) / maxf(stats["medium"]["tries"], 1.0) >= 0.9, "medium bots build what they declare (%d of %d)" % [stats["medium"]["built"], stats["medium"]["tries"]])
	print("# the hard bot finds plans at least as short as the medium one")
	_strength(game)
	print("# solo against bots (BotController) with the real screen keeping the clock")
	await _solo_case(game)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _full_match(game: GameDescriptor, level_name: String, match_seed: int) -> Dictionary:
	var settings := GameSettings.create(game.settings_schema())
	settings.set_value(SettingsSchema.BOT_LEVEL_KEY, level_name)
	settings.set_value(SettingsSchema.PLAYERS_KEY, 4)
	settings.set_value(&"target_score", 3 if level_name == "easy" else 5)   # easy bots overreach and lose points
	var logic := game.create_logic() as EquationTowerGame
	logic.start_match(settings, match_seed)
	var brain := BotBrain.for_descriptor(game, level_name)
	brain.rng.seed = match_seed   # the same bots every run
	var seats: Array = range(4)
	var steps := 0
	var rejected := 0
	var tries := 0
	var built := 0
	while not logic.is_match_over() and steps < 4000:
		steps += 1
		var seat: int = brain.next_actor(logic, seats)
		var command: Dictionary
		var actor := seat
		if seat >= 0:
			command = brain.choose(logic, seat)
		elif logic.phase == EquationTowerGame.Phase.ROUND_OVER:
			command = {"type": "next_round"}
			actor = -1
		else:
			command = {"type": "timeout", "serial": logic.clock_serial}   # the host's clock runs out
			actor = 0
		if command.is_empty() or logic.validate(command, actor) != "":
			rejected += 1
			print("    rejected: ", command, " ", logic.validate(command, actor) if not command.is_empty() else "empty")
			break
		var events := logic.execute(command)
		for event in events:
			if StringName(event["type"]) == EquationTowerGame.EV_ROUND_ENDED and String(event["outcome"]) != EquationTowerGame.OUTCOME_NO_BUZZ:
				tries += 1
				built += 1 if String(event["outcome"]) == EquationTowerGame.OUTCOME_SOLVED else 0
	check(rejected == 0, "every bot command was legal")
	check(logic.is_match_over(), "the match finished (%d steps, %d rounds)" % [steps, logic.round_number])
	return {"tries": tries, "built": built}


func _strength(game: GameDescriptor) -> void:
	var never_worse := true
	var better := 0
	for trial in 12:
		var settings := GameSettings.create(game.settings_schema())
		var logic := game.create_logic() as EquationTowerGame
		logic.start_match(settings, 900 + trial)
		var hard := BotBrain.for_descriptor(game, "hard") as EquationTowerBot   # fresh brains: each plans once per round
		var medium := BotBrain.for_descriptor(game, "medium") as EquationTowerBot
		medium.rng.seed = trial
		var hard_plan: Array = hard._make_intent(logic)["plan"]
		var medium_plan: Array = medium._make_intent(logic)["plan"]
		var exhaustive: Variant = EquationTowerSolver.best_plan(logic.stands, logic.height, logic.target, logic.numbers, 3, 100000)
		never_worse = never_worse and hard_plan.size() <= (exhaustive as Array).size() + 1
		better += 1 if hard_plan.size() < medium_plan.size() else 0
	check(never_worse, "the hard bot's plan is within one move of the best this solver can find")
	print("    (hard beat medium's plan in %d of 12 rounds)" % better)


func _solo_case(game: GameDescriptor) -> void:
	GameTimer.time_scale = 200.0   # five minutes pass in a moment
	var controller := BotController.new()
	controller.name = "GameController"
	controller.descriptor = game
	root.add_child(controller)
	var settings := GameSettings.create(game.settings_schema())
	settings.set_value(SettingsSchema.BOT_LEVEL_KEY, "hard")
	settings.set_value(SettingsSchema.PLAYERS_KEY, 3)
	settings.set_value(&"target_score", 3)
	var holder: Array = []
	controller.match_started.connect(func() -> void:
		var screen := game.instantiate_screen()
		root.add_child(screen)
		screen.bind(controller)
		holder.append(screen))
	controller.start_match(settings)
	var screen: EquationTowerScreen = holder[0]
	check(controller.local_player_id == 0 and controller.bot_seats == [1, 2], "this device is seat 0 and seats 1 and 2 are bots")
	check(screen.buzzers[0].enabled and not screen.buzzers[1].enabled and not screen.buzzers[2].enabled, "only your own buzzer works")
	check(screen.buzzers[0].hotkey == KEY_SPACE, "...and Space hits it")
	var waited := 0.0
	var human_acted := false
	while not controller.logic.is_match_over() and waited < 120.0:
		var logic := controller.logic as EquationTowerGame
		if logic.phase == EquationTowerGame.Phase.ROUND_OVER and not screen.is_animating():
			screen.round_summary_closed()   # this device clicks through the summary
		human_acted = human_acted or logic.declarations.any(func(entry: Dictionary) -> bool: return int(entry["player"]) == 0)
		await create_timer(0.05).timeout
		waited += 0.05
	check(controller.logic.is_match_over(), "bots and the screen's clock carried the match to the end (%d rounds)" % controller.logic.round_number)
	check(not human_acted, "nobody acted for the person in seat 0")
	controller.shutdown()
	screen.queue_free()
	controller.queue_free()
	GameTimer.time_scale = 1.0
	await process_frame
