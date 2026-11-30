extends SceneTree
## Bots, headless:
##   godot --headless --path . --script tests/test_bots.gd
##
## Every game with bots plays whole matches with all seats bots, at each difficulty, through the
## same validate/execute the real controllers use. Then the real plumbing: a solo BotController
## (the screen is told only what seat 0 may know) and a hosted room with a bot seat. Last, a
## strength check: Hard should not lose to Easy at Black and White.

var failures := 0
const STEP_LIMIT := 6000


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
	print("# the framework")
	check(BotBrain.level_from_name("hard") == BotBrain.Level.HARD and BotBrain.level_from_name("nonsense") == BotBrain.Level.MEDIUM, "levels are read from their names")
	for game_id in [&"black_and_white", &"card_chess", &"heavy_load_13", &"middle_race"]:
		var game: GameDescriptor = GameRegistry.find(game_id)
		check(game != null and game.supports_bots(), "%s has bots" % game_id)
		check(game.settings_schema().has_key(SettingsSchema.BOT_LEVEL_KEY), "...and a bot difficulty option")
	var template: GameDescriptor = GameRegistry.find(&"template_game")
	check(template == null or not template.supports_bots(), "a game without a bot_path offers none")

	for game_id in [&"black_and_white", &"card_chess", &"heavy_load_13", &"middle_race"]:
		for level_name in BotBrain.LEVEL_NAMES:
			print("# %s: whole matches, %s bots" % [game_id, level_name])
			_full_match(GameRegistry.find(game_id), level_name, 1000 + hash(level_name) % 1000)

	print("# solo against bots (BotController)")
	await _solo_case()
	print("# a room with a bot seat")
	await _room_case()
	print("# strength")
	_strength()
	print("# Middle Race: first and last lose")
	_middle_race_strength()

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _settings_for(game: GameDescriptor, level_name: String) -> GameSettings:
	var settings := GameSettings.create(game.settings_schema())
	settings.set_value(SettingsSchema.BOT_LEVEL_KEY, level_name)
	if game.id == &"middle_race":
		settings.set_value(SettingsSchema.PLAYERS_KEY, 8)   # a smaller race keeps the test quick
	return settings


## All seats are bots of one level. Plays until the match ends.
func _full_match(game: GameDescriptor, level_name: String, match_seed: int) -> void:
	var settings := _settings_for(game, level_name)
	var logic := game.create_logic()
	logic.start_match(settings, match_seed)
	var brain := BotBrain.for_descriptor(game, level_name)
	var seats: Array = range(settings.player_count)
	var steps := 0
	var rejected := 0
	while not logic.is_match_over() and steps < STEP_LIMIT:
		steps += 1
		var seat: int = brain.next_actor(logic, seats)
		var command: Dictionary
		var actor := seat
		if seat < 0:
			command = {"type": "next_round"}   # the people close the round summary
			actor = -1
		else:
			command = brain.choose(logic, seat)
		if command.is_empty() or logic.validate(command, actor) != "":
			rejected += 1
			print("    rejected: ", command, " ", logic.validate(command, actor) if not command.is_empty() else "empty")
			break
		logic.execute(command)
	check(rejected == 0, "every bot command was legal")
	check(logic.is_match_over(), "the match finished (%d steps)" % steps)


func _controller(game: GameDescriptor, kind: GDScript) -> GameController:
	var controller := kind.new() as GameController
	controller.name = "GameController"
	controller.descriptor = game
	root.add_child(controller)
	return controller


func _solo_case() -> void:
	var game: GameDescriptor = GameRegistry.find(&"black_and_white")
	var controller := _controller(game, BotController)
	var leaked := [false]
	controller.events_received.connect(func(events: Array) -> void:
		for event in events:
			if StringName(event.get("type", "")) == BlackWhiteGame.EV_TILE_PLACED and int(event["player_id"]) == 1 and int(event["tile"]) != BlackWhiteGame.NO_TILE:
				leaked[0] = true)
	controller.start_match(_settings_for(game, "medium"))
	check(controller.local_player_id == 0 and controller.bot_seats.size() == 1 and controller.bot_seats[0] == 1, "this device is seat 0 and seat 1 is a bot")
	check(PlayerInfo.display_name(1) == "Bot 2" and PlayerInfo.display_name(0) == "Player 1", "bots are named as bots")
	var human := BotBrain.for_descriptor(game, "easy")
	var waited := 0.0
	while not controller.logic.is_match_over() and waited < 60.0:
		var logic := controller.logic as BlackWhiteGame
		if human.next_actor(logic, [0]) == 0:
			controller.submit(human.choose(logic, 0))
		elif logic.phase == BlackWhiteGame.Phase.ROUND_OVER:
			controller.submit({"type": "next_round"})
		else:
			await create_timer(0.02).timeout
			waited += 0.02
	check(controller.logic.is_match_over(), "the bot answered every move until the match was over")
	check(not leaked[0], "the screen was never told the bot's tile numbers")
	controller.shutdown()
	check(PlayerInfo.display_name(1) == "Player 2", "names go back to normal afterwards")
	controller.queue_free()


func _room_case() -> void:
	var game: GameDescriptor = GameRegistry.find(&"black_and_white")
	var host := _controller(game, NetworkController) as NetworkController
	var settings := _settings_for(game, "medium")
	var port := host.host_on_free_port(settings)
	check(port > 0, "the host opens a room")
	host.set_bots(5)
	check(host.bot_count == 1 and host.connected_count() == 2, "a 2-player room takes one bot, and no more")
	host.set_ready(true)
	check(host.can_start_now(), "with a bot seated, the host can start once ready")
	host.start_now()
	check(host.bot_seats.size() == 1 and host.bot_seats[0] == 1 and host.player_count == 2, "the bot has seat 1")
	var human := BotBrain.for_descriptor(game, "easy")
	var waited := 0.0
	while not host.logic.is_match_over() and waited < 60.0:
		var logic := host.logic as BlackWhiteGame
		if human.next_actor(logic, [0]) == 0:
			host.submit(human.choose(logic, 0))
		elif logic.phase == BlackWhiteGame.Phase.ROUND_OVER:
			host.submit({"type": "next_round"})
		else:
			await create_timer(0.02).timeout
			waited += 0.02
	check(host.logic.is_match_over(), "the host's bot played the match through")
	host.shutdown()
	host.queue_free()


## Hard against Easy at Black and White, seats swapped every game.
func _strength() -> void:
	var game: GameDescriptor = GameRegistry.find(&"black_and_white")
	var hard := BotBrain.for_descriptor(game, "hard")
	var easy := BotBrain.for_descriptor(game, "easy")
	var hard_wins := 0
	var games := 60
	for index in games:
		var logic := game.create_logic() as BlackWhiteGame
		logic.start_match(GameSettings.create(game.settings_schema()), 500 + index)
		var hard_seat := index % 2
		var steps := 0
		while not logic.is_match_over() and steps < STEP_LIMIT:
			steps += 1
			var actor: int = logic.current_player_id if logic.phase == BlackWhiteGame.Phase.PLACING else -1
			if actor < 0:
				logic.execute({"type": "next_round"})
				continue
			var brain := hard if actor == hard_seat else easy
			logic.execute(brain.choose(logic, actor))
		if logic.match_winner_id == hard_seat:
			hard_wins += 1
	print("    Hard won %d of %d" % [hard_wins, games])
	check(hard_wins * 2 >= games, "Hard wins at least half its games against Easy")


## One Hard bot among Easy (random) racers, seat 0, in an 8-racer race. First and last place lose, so a
## random racer is safe about 75% of the time; Hard should do clearly better than that.
func _middle_race_strength() -> void:
	var game: GameDescriptor = GameRegistry.find(&"middle_race")
	var hard := BotBrain.for_descriptor(game, "hard")
	var easy := BotBrain.for_descriptor(game, "easy")
	var safe := 0
	var games := 12
	for index in games:
		var settings := _settings_for(game, "easy")
		var logic := game.create_logic() as MiddleRaceGame
		logic.start_match(settings, 900 + index)
		var seats: Array = range(settings.player_count)
		var steps := 0
		while not logic.is_match_over() and steps < STEP_LIMIT:
			steps += 1
			var seat: int = easy.next_actor(logic, seats)
			if seat < 0:
				break
			var brain := hard if seat == 0 else easy
			var command := brain.choose(logic, seat)
			if command.is_empty() or logic.validate(command, seat) != "":
				break
			logic.execute(command)
		var place: int = logic.finish_order.find(0)
		if logic.is_match_over() and place > 0 and place < logic.player_count - 1:
			safe += 1
	print("    Hard finished in the middle %d of %d times" % [safe, games])
	check(safe * 10 >= games * 8, "Hard finishes between first and last at least 80% of the time")
