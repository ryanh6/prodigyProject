extends SceneTree
## Checks the framework, and runs generic conformance checks against EVERY game
## in res://games/ (so a new game is tested as soon as its folder exists):
##   godot --headless --path . --script tests/test_framework.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var everything := GameRegistry.all_including_unlisted()

	print("# lazy loading: finding the games loads none of their code or art")
	for game in everything:
		check(not ResourceLoader.has_cached(game.screen_path), "%s: screen scene not loaded by the registry" % game.id)
	var piece_art := "res://games/card_chess/assets/whitePiece.png"
	check(not ResourceLoader.has_cached(piece_art), "Card Chess's artwork is not in memory at startup")
	check(not ResourceLoader.has_cached("res://games/card_chess/ui/game_screen.gd"), "Card Chess's UI scripts are not loaded at startup")
	check(not ResourceLoader.has_cached("res://games/middle_race/assets/tokens/gravity.png") and not ResourceLoader.has_cached("res://games/middle_race/ui/middle_race_screen.gd"), "Middle Race's artwork and UI are not loaded at startup")

	print("# registry")
	check(everything.size() >= 3, "found %d games" % everything.size())
	var listed := GameRegistry.all()
	check(listed.all(func(g: GameDescriptor) -> bool: return g.listed) and GameRegistry.find(&"template_game") != null and not listed.any(func(g: GameDescriptor) -> bool: return g.id == &"template_game"), "unlisted games are findable but not in the picker list")
	var orders := listed.map(func(g: GameDescriptor) -> int: return g.sort_order)
	var sorted_orders := orders.duplicate()
	sorted_orders.sort()
	check(orders == sorted_orders, "listed games come back in sort_order")
	check(GameRegistry.search("chess").size() == 1 and GameRegistry.search("CHESS")[0].id == &"card_chess", "search by title, case-insensitive")
	var hidden := GameRegistry.search("hidden information").map(func(g: GameDescriptor) -> StringName: return g.id)
	check(hidden.size() == 3 and hidden.has(&"black_and_white") and hidden.has(&"gradation") and hidden.has(&"heavy_load_13"), "search matches tags, and multi-word queries")
	check(GameRegistry.search("zzz").is_empty() and GameRegistry.search("").size() == listed.size(), "no match / empty query")
	var two_player := GameRegistry.search("", 2)
	var racers := GameRegistry.search("", 10)
	var only_for_many := [&"middle_race", &"heavy_load_13", &"cutline", &"gem_market_exchange"]
	check(two_player.size() == listed.size() - 4 and not two_player.any(func(g: GameDescriptor) -> bool: return only_for_many.has(g.id)), "players filter: Middle Race (8-13), Heavy 13 (3-7), Cutline (8) and Gem Market Exchange (9) are not offered for 2 players")
	var seven := GameRegistry.search("", 7)
	var eight := GameRegistry.search("", 8)
	var eight_ids := eight.map(func(g: GameDescriptor) -> StringName: return g.id)
	check(racers.size() == 1 and racers[0].id == &"middle_race" and GameRegistry.search("", 11).size() == 1 and GameRegistry.search("", 13).size() == 1 and GameRegistry.search("", 14).is_empty(), "players filter: only Middle Race takes 10, 11 or 13 players, and nothing takes 14")
	var three_ids := GameRegistry.search("", 3).map(func(g: GameDescriptor) -> StringName: return g.id)
	check(seven.size() == 1 and seven[0].id == &"heavy_load_13", "players filter: only Heavy 13 takes 7 players")
	check(three_ids.size() == 5 and three_ids.has(&"heavy_load_13") and three_ids.has(&"equation_tower") and three_ids.has(&"black_and_white") and three_ids.has(&"gradation") and three_ids.has(&"otrio"),
		"players filter: Heavy 13 (3-7), Equation Tower (2-6), Otrio (2-4), Black and White and Gradation (2-3) take 3 players")
	check(eight.size() == 2 and eight_ids.has(&"middle_race") and eight_ids.has(&"cutline"), "players filter: Middle Race and Cutline take 8 players")
	var nine_ids := GameRegistry.search("", 9).map(func(g: GameDescriptor) -> StringName: return g.id)
	check(nine_ids.size() == 2 and nine_ids.has(&"middle_race") and nine_ids.has(&"gem_market_exchange"), "players filter: Middle Race and Gem Market Exchange take 9 players")
	check(GameRegistry.find(&"nope") == null, "unknown id finds nothing")
	var ids := {}
	for game in everything:
		ids[game.id] = true
	check(ids.size() == everything.size(), "ids are unique")

	print("# every game is set up correctly")
	for game in everything:
		var problems := game.problems()
		check(problems.is_empty(), "%s: descriptor ok %s" % [game.id, ", ".join(problems)])
		check(game.description != "" and game.tags.size() > 0, "%s: has a description and tags for the picker" % game.id)
		if game.listed:
			check(game.thumbnail != null, "%s: has a thumbnail" % game.id)
			check(game.thumbnail == null or (game.thumbnail.get_width() <= 400 and game.thumbnail.get_height() <= 300), "%s: thumbnail is small (%s)" % [game.id, str(game.thumbnail.get_size()) if game.thumbnail else "-"])
		var schema := game.settings_schema()
		check(schema.has_key(SettingsSchema.PLAYERS_KEY), "%s: schema has the framework's player_count" % game.id)
		for def in schema.entries:
			check(def.sanitize(def.default) == def.default, "%s: default of '%s' is itself valid" % [game.id, def.key])

	print("# every game can start and survive a snapshot, at its smallest and largest size")
	for game in everything:
		var counts := [game.min_players, game.max_players]
		for count in counts:
			var settings := GameSettings.create(game.settings_schema())
			settings.set_value(SettingsSchema.PLAYERS_KEY, count)
			var logic := game.create_logic()
			var events := logic.start_match(settings, 12345)
			check(events is Array and logic.sequence == 0, "%s with %d players: starts, sequence 0" % [game.id, count])
			var snapshot := logic.to_dict()
			var other := game.create_logic()
			other.from_dict(snapshot)
			check(other.to_dict() == snapshot, "%s with %d players: snapshot round-trips" % [game.id, count])

	print("# every game's screen builds, binds, and frees")
	var window := root.get_window()
	window.size = Vector2i(1280, 720)
	for game in everything:
		var controller := LocalController.new()
		controller.descriptor = game
		root.add_child(controller)
		var settings := GameSettings.create(game.settings_schema())
		var holder: Array = []   # (lambdas capture variables by value, so share through an array)
		controller.match_started.connect(func() -> void:
			var built := game.instantiate_screen()
			root.add_child(built)
			built.bind(controller)
			holder.append(built))
		controller.start_match(settings)
		await process_frame
		await process_frame
		var screen: GameScreenBase = holder[0] if not holder.is_empty() else null
		check(screen != null and screen.is_inside_tree(), "%s: screen instantiated and bound" % game.id)
		if screen != null:
			screen.queue_free()
		controller.queue_free()
		await process_frame
		await process_frame
		await process_frame

	print("# ...and playing is what loads a game's art")
	check(ResourceLoader.has_cached(piece_art), "Card Chess's textures are in memory once it has been played")

	print("# settings validation")
	var schema := SettingsSchema.new().add_bool(&"flag", "Flag", true).add_choice(&"mode", "Mode", ["a", "b"], "a").add_int(&"n", "N", 2, 10, 4, "", 2)
	var s := GameSettings.create(schema, {"flag": "yes", "mode": "z", "n": 999, "stray": 1})
	check(s.get_bool(&"flag") and s.get_value(&"mode") == "a" and s.get_int(&"n") == 10 and not s.values.has("stray"), "garbage in a saved file becomes defaults / clamped, unknown keys dropped")
	s.set_value(&"n", 5)
	check(s.get_int(&"n") == 6 or s.get_int(&"n") == 4, "ints snap to the step (got %d)" % s.get_int(&"n"))
	check(GameSettings.from_dict(schema, {"n": 3.0}).get_int(&"n") in [2, 4], "a float from the network is accepted as an int")
	var copy := s.copy()
	copy.set_value(&"mode", "b")
	check(s.get_value(&"mode") == "a" and copy.get_value(&"mode") == "b", "copy() is independent")

	print("# per-game persistence")
	var path := "user://test_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var store := SettingsStore.new(path)
	var cc := GameRegistry.find(&"card_chess")
	var bw := GameRegistry.find(&"black_and_white")
	store.settings_for(cc).set_value(&"board_size", 9)
	store.settings_for(bw).set_value(&"show_round_history", false)
	store.set_last_game(&"black_and_white")
	store.save()
	var reloaded := SettingsStore.new(path)
	check(reloaded.settings_for(cc).get_int(&"board_size") == 9, "Card Chess's board size survives a restart")
	check(not reloaded.settings_for(bw).get_bool(&"show_round_history"), "Black and White's history toggle survives a restart")
	check(reloaded.settings_for(cc).get_int(&"board_size") == 9 and not reloaded.settings_for(cc).values.has(&"show_round_history"), "each game only has its own keys")
	check(reloaded.last_game() == &"black_and_white", "last played game is remembered")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("this is [not a valid config")
	f.close()
	check(SettingsStore.new(path).settings_for(cc).get_int(&"board_size") == 5, "a damaged settings file just means defaults")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
