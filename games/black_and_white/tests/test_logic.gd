extends SceneTree
## Headless rules test for Black and White:
##   godot --headless --path . --script games/black_and_white/tests/test_logic.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func classic() -> GameSettings:
	return TestSettings.of(&"black_and_white", {"coin_toss_first_round": false})   # Player 2 places second

func new_game(settings: GameSettings = null, match_seed: int = 1, viewer: int = -1) -> BlackWhiteGame:
	var g := BlackWhiteGame.new()
	g.set_viewer(viewer)
	g.start_match(settings if settings != null else classic(), match_seed)
	return g

## Plays one round. `first` and `second` are the tiles placed by whoever places first / second.
func play_round(g: BlackWhiteGame, first_tile: int, second_tile: int) -> Array:
	var events := g.execute({"type": "place", "tile": first_tile})
	events.append_array(g.execute({"type": "place", "tile": second_tile}))
	return events

func types(events: Array) -> Array:
	return events.map(func(e): return e["type"])

func _init() -> void:
	print("# start")
	var g := new_game()
	check(g.phase == BlackWhiteGame.Phase.PLACING and g.round_number == 1, "round 1, placing")
	check(g.hands[0] == [0, 1, 2, 3, 4, 5, 6, 7, 8] and g.hands[1] == [0, 1, 2, 3, 4, 5, 6, 7, 8], "both hold tiles 0-8")
	check(g.black_left == [5, 5] and g.white_left == [4, 4], "5 black (even) and 4 white (odd) each")
	check(BlackWhiteGame.color_of(0) == &"black" and BlackWhiteGame.color_of(7) == &"white" and BlackWhiteGame.color_of(8) == &"black", "even = black, odd = white")
	check(g.second_player_id == 1 and g.current_player_id == 0 and g.turn_order_reason == &"default", "coin toss off: Player 2 places second")
	check(BlackWhiteGame.wins_needed() == 5, "a majority of 9 rounds is 5")

	print("# validation")
	check(g.validate({"type": "place", "tile": 3}, 1) != "", "not Player 2's turn")
	check(g.validate({"type": "place", "tile": 3}, 0) == "", "Player 1 may place tile 3")
	check(g.validate({"type": "place", "tile": 9}, 0) != "", "tile 9 doesn't exist")
	check(g.validate({"type": "place", "tile": "x"}, 0) != "" and g.validate({"type": "place"}, 0) != "", "malformed tile rejected")
	check(g.validate({"type": "next_round"}, 0) != "", "can't skip ahead mid-round")
	check(g.validate({"type": "bogus"}, 0) != "", "unknown command rejected")

	print("# placing: the second player sees the colour")
	var events := g.execute({"type": "place", "tile": 3})
	check(types(events) == [&"tile_placed", &"turn_changed"], "first placement events: %s" % str(types(events)))
	check(g.placed_color == [&"white", &""] and g.current_player_id == 1, "Player 2 now answers")
	check(g.colour_to_respond_to() == &"white", "Player 2 can see a white tile was placed")
	check(g.white_left == [3, 4] and g.black_left == [5, 5] and not g.hands[0].has(3), "tile 3 left Player 1's hand")
	check(g.validate({"type": "place", "tile": 5}, 0) != "", "Player 1 can't place twice")
	events = g.execute({"type": "place", "tile": 6})
	check(types(events) == [&"tile_placed", &"round_resolved"], "second placement resolves the round: %s" % str(types(events)))
	check(g.wins == [0, 1] and g.last_winner_id == 1 and g.phase == BlackWhiteGame.Phase.ROUND_OVER, "6 beats 3: Player 2 wins")
	check(g.placed_color == [&"white", &"black"], "colours stay visible until the next round")
	check(g.history.size() == 1 and g.history[0]["tiles"] == [3, 6] and g.history[0]["winner_id"] == 1, "round recorded in the history")

	print("# turn order: loser places second")
	g.execute({"type": "next_round"})
	check(g.round_number == 2 and g.second_player_id == 0 and g.current_player_id == 1 and g.turn_order_reason == &"round_loser", "Player 1 lost, so Player 1 places second; Player 2 first")
	check(g.placed_color == [&"", &""] and g.phase == BlackWhiteGame.Phase.PLACING, "round 2 starts clean")

	print("# ties")
	var t := new_game()
	play_round(t, 4, 4)
	check(t.ties == 1 and t.wins == [0, 0] and t.last_winner_id == -1, "equal numbers tie")
	t.execute({"type": "next_round"})
	check(t.second_player_id == 1 and t.turn_order_reason == &"unchanged", "a tie leaves the order alone")

	print("# turn order options")
	var keep := classic()
	keep.set_value(&"loser_goes_second", false)
	var k := new_game(keep)
	play_round(k, 0, 8)
	k.execute({"type": "next_round"})
	check(k.second_player_id == 1 and k.turn_order_reason == &"unchanged", "loser-goes-second off: order never changes")
	var toss := TestSettings.of(&"black_and_white")
	var seconds := {}
	for seed_value in 40:
		var a := new_game(toss, seed_value)
		var b := new_game(toss, seed_value)
		if a.second_player_id != b.second_player_id:
			check(false, "seed %d: the same seed gave two different tosses" % seed_value)
		seconds[a.second_player_id] = true
		if seed_value == 0:
			check(a.turn_order_reason == &"coin_toss" and a.current_player_id == 1 - a.second_player_id, "coin toss recorded, other player first")
	check(seconds.has(0) and seconds.has(1), "over 40 seeds both players get to place second")

	print("# winning the match")
	var w := new_game()
	for round_index in 5:
		# Player 1 always plays higher than Player 2, regardless of who places first
		var p1 := round_index + 1
		var p2 := round_index
		var first_is_p1 := w.current_player_id == 0
		play_round(w, p1 if first_is_p1 else p2, p2 if first_is_p1 else p1)
		if round_index < 4:
			w.execute({"type": "next_round"})
	check(w.wins == [5, 0] and w.phase == BlackWhiteGame.Phase.MATCH_OVER and w.match_winner_id == 0, "5 wins in a row clinches the match after 5 rounds")
	check(w.validate({"type": "next_round"}, -1) != "" and w.validate({"type": "place", "tile": 1}, -1) != "", "nothing more can be done after the match")

	print("# a full 9 rounds")
	var full := new_game()
	# Player 1 wins rounds 1-4, Player 2 wins rounds 5-8, round 9 ties: 4-4-1 is a draw
	var plan := [[8, 0], [7, 1], [6, 2], [5, 3], [0, 8], [1, 7], [2, 6], [3, 5], [4, 4]]
	for r in 9:
		var first_is_p1 := full.current_player_id == 0
		var pair: Array = plan[r]
		play_round(full, pair[0] if first_is_p1 else pair[1], pair[1] if first_is_p1 else pair[0])
		if r < 8:
			full.execute({"type": "next_round"})
	check(full.wins == [4, 4] and full.ties == 1 and full.round_number == 9, "4-4 with one tie after nine rounds")
	check(full.phase == BlackWhiteGame.Phase.MATCH_OVER and full.match_winner_id == -1, "equal wins is a draw")
	var more := new_game()
	var plan3 := [[8, 0], [7, 1], [6, 2], [5, 3], [0, 8], [1, 7], [2, 6], [3, 3], [4, 4]]   # P1 4, P2 3, 2 ties
	for r in 9:
		var first_is_p1 := more.current_player_id == 0
		var pair: Array = plan3[r]
		play_round(more, pair[0] if first_is_p1 else pair[1], pair[1] if first_is_p1 else pair[0])
		if r < 8:
			more.execute({"type": "next_round"})
	check(more.wins == [4, 3] and more.ties == 2 and more.match_winner_id == 0, "4-3 with two ties: more wins takes the match")

	print("# hidden information: copies of the game")
	var host := new_game(classic(), 7, -1)
	var guest := new_game(classic(), 7, 1)
	check(guest.hands[1].size() == 9 and guest.hands[0].is_empty(), "the guest's copy only holds its own hand")
	var shown := host.events_for_player(host.execute({"type": "place", "tile": 5}), 1)
	check(shown[0]["tile"] == BlackWhiteGame.NO_TILE and shown[0]["color"] == &"white", "the opponent's placement loses its number but keeps its colour")
	var own := host.events_for_player([{"type": "tile_placed", "player_id": 1, "color": &"black", "tile": 4}], 1)
	check(own[0]["tile"] == 4, "a player's own placement keeps its number")
	var original := {"type": "tile_placed", "player_id": 0, "color": &"white", "tile": 5}
	host.events_for_player([original], 1)
	check(original["tile"] == 5, "redacting doesn't change the host's own events")

	print("# randomized: hidden copies stay in sync without learning secrets")
	var games_ok := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for game_index in 120:
		var settings := TestSettings.of(&"black_and_white", {
			"coin_toss_first_round": rng.randi() % 2 == 0,
			"loser_goes_second": rng.randi() % 2 == 0,
		})
		var seed_value := rng.randi()
		var h := new_game(settings, seed_value, -1)
		var views := [new_game(settings, seed_value, 0), new_game(settings, seed_value, 1)]
		var in_sync := true
		var leaked := false
		var guard := 0
		while h.phase != BlackWhiteGame.Phase.MATCH_OVER and guard < 100:
			guard += 1
			var command: Dictionary
			if h.phase == BlackWhiteGame.Phase.ROUND_OVER:
				command = {"type": "next_round"}
			else:
				var hand: Array = h.hands[h.current_player_id]
				command = {"type": "place", "tile": hand[rng.randi() % hand.size()]}
			if h.validate(command, h.current_player_id) != "":
				in_sync = false
				break
			var produced := h.execute(command)
			for v in 2:
				views[v].apply_events(h.events_for_player(produced, v))
			for v in 2:
				var view: BlackWhiteGame = views[v]
				var other := 1 - v
				# public state is identical
				if view.phase != h.phase or view.round_number != h.round_number or view.current_player_id != h.current_player_id \
						or view.second_player_id != h.second_player_id or view.wins != h.wins or view.ties != h.ties \
						or view.black_left != h.black_left or view.white_left != h.white_left or view.placed_color != h.placed_color \
						or view.match_winner_id != h.match_winner_id or view.sequence != h.sequence or view.history.size() != h.history.size():
					in_sync = false
				# own secrets are known, the other player's never are
				if view.hands[v] != h.hands[v] or view.placed_tile[v] != h.placed_tile[v]:
					in_sync = false
				if not view.hands[other].is_empty() or view.placed_tile[other] != BlackWhiteGame.NO_TILE:
					leaked = true
				for entry in view.history:
					if entry["tiles"][other] != BlackWhiteGame.NO_TILE:
						leaked = true
		if in_sync and not leaked and h.phase == BlackWhiteGame.Phase.MATCH_OVER:
			games_ok += 1
	check(games_ok == 120, "120 random games: both players' copies matched the host and never saw the other's numbers (%d ok)" % games_ok)

	print("# snapshots")
	var mid := new_game(classic(), 3)
	play_round(mid, 7, 2)
	mid.execute({"type": "next_round"})
	mid.execute({"type": "place", "tile": 5})
	var full_snap := mid.to_dict()
	var restored := BlackWhiteGame.new()
	restored.from_dict(full_snap)
	check(restored.to_dict() == full_snap, "a full snapshot round-trips exactly")
	var snap1 := mid.snapshot_for_player(1)
	check(snap1["hands"][0].is_empty() and snap1["placed_tile"][0] == BlackWhiteGame.NO_TILE and snap1["history"][0]["tiles"][0] == BlackWhiteGame.NO_TILE, "a player's snapshot carries no opponent numbers")
	var guest_copy := BlackWhiteGame.new()
	guest_copy.from_dict(snap1)
	check(guest_copy.viewer_id == 1 and guest_copy.hands[1] == mid.hands[1] and guest_copy.placed_color == mid.placed_color and guest_copy.wins == mid.wins, "restored copy is a viewer-limited copy with the right public state")
	check(full_snap["history"][0]["tiles"] == [7, 2] or full_snap["history"][0]["tiles"] == [2, 7], "(the host's own snapshot still has everything)")
	var again := guest_copy.to_dict()
	check(again["hands"][0].is_empty() and again["history"][0]["tiles"][0] == BlackWhiteGame.NO_TILE, "round-tripping a limited snapshot doesn't resurrect secrets")

	print("# spectators see everything")
	var spec_host := new_game(classic(), 11, -1)
	var spec := new_game(classic(), 11, GameController.SPECTATOR_ID)
	check(spec.hands[0].size() == 9 and spec.hands[1].size() == 9, "a spectator's copy starts with both hands")
	var spec_events := spec_host.execute({"type": "place", "tile": 5})
	var spec_shown := spec_host.events_for_player(spec_events, GameController.SPECTATOR_ID)
	check(spec_shown[0]["tile"] == 5, "a spectator is told the number a player placed")
	spec.apply_events(spec_shown)
	check(spec.placed_tile[0] == 5 and not spec.hands[0].has(5), "...and removes it from that player's hand")
	spec.apply_events(spec_host.events_for_player(spec_host.execute({"type": "place", "tile": 2}), GameController.SPECTATOR_ID))
	check(spec.history.size() == 1 and spec.history[0]["tiles"] == [5, 2] and spec.hands[1] == spec_host.hands[1], "both numbers are in a spectator's history and hands match the host's")
	var spec_snap := spec_host.snapshot_for_player(GameController.SPECTATOR_ID)
	var spec_copy := BlackWhiteGame.new()
	spec_copy.from_dict(spec_snap)
	check(spec_copy.viewer_id == GameController.SPECTATOR_ID and spec_copy.hands == spec_host.hands and spec_copy.history[0]["tiles"] == [5, 2], "a spectator's snapshot carries every number")
	var seat_event := spec_host.events_for_player([{"type": "tile_placed", "player_id": 0, "color": &"white", "tile": 5}], 1)
	check(seat_event[0]["tile"] == BlackWhiteGame.NO_TILE, "a seated player still doesn't learn the opponent's number")

	print("# settings")
	var schema := GameRegistry.find(&"black_and_white").settings_schema()
	check(GameSettings.from_dict(schema, {"best_of": 3, "board_size": 5}).get_bool(&"show_round_history"), "round history defaults to on (old settings files have no such key)")
	var hs := TestSettings.of(&"black_and_white", {"show_round_history": false})
	check(not GameSettings.from_dict(schema, hs.to_dict()).get_bool(&"show_round_history"), "turning it off survives to_dict / from_dict (this is how the host's choice reaches the guest)")
	var hg := new_game(hs)
	check(not hg.settings.get_bool(&"show_round_history"), "and the game keeps it")
	check(not schema.has_key(&"best_of") and not schema.has_key(&"board_size"), "this game doesn't carry Card Chess's options")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
