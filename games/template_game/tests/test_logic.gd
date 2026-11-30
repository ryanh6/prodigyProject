extends SceneTree
## Rules test for the template game, at several player counts:
##   godot --headless --path . --script games/template_game/tests/test_logic.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func game_for(players: int, overrides: Dictionary = {}, match_seed: int = 1) -> RaceGame:
	var settings := TestSettings.of(&"template_game", overrides)
	settings.set_value(&"player_count", players)
	var g := RaceGame.new()
	g.start_match(settings, match_seed)
	return g

func _init() -> void:
	print("# turns rotate through every player")
	for players in [2, 7, 20]:
		var g := game_for(players, {"random_first_player": false})
		check(g.player_count == players and g.current_player_id == 0, "%d players: Player 1 starts" % players)
		var seen := {}
		for turn in players:
			seen[g.current_player_id] = true
			g.execute({"type": "add", "amount": 1})
		check(seen.size() == players and g.current_player_id == 0, "%d players: each had exactly one turn, then it wraps" % players)

	print("# validation")
	var g := game_for(5, {"random_first_player": false})
	check(g.validate({"type": "add", "amount": 1}, 0) == "", "the current player may move")
	check(g.validate({"type": "add", "amount": 1}, 3) != "", "someone else may not")
	check(g.validate({"type": "add", "amount": 1}, -1) == "", "the trusted local caller (-1) may")
	check(g.validate({"type": "add", "amount": 0}, 0) != "" and g.validate({"type": "add", "amount": 4}, 0) != "", "steps outside 1..3 rejected")
	check(g.validate({"type": "add", "amount": "x"}, 0) != "" and g.validate({"type": "add"}, 0) != "" and g.validate({"type": "boom"}, 0) != "", "malformed commands rejected, not crashed on")

	print("# winning needs the exact target")
	var w := game_for(3, {"random_first_player": false, "target": 21})
	w.total = 19
	check(w.validate({"type": "add", "amount": 3}, 0) != "", "overshooting is rejected")
	var events := w.execute({"type": "add", "amount": 2})
	check(w.phase == RaceGame.Phase.MATCH_OVER and w.winner_id == 0 and events[-1]["type"] == RaceGame.EV_MATCH_ENDED, "landing on 21 wins")
	check(w.validate({"type": "add", "amount": 1}, 1) != "", "no moves after the match is over")

	print("# options are respected")
	var big := game_for(2, {"max_step": 6, "target": 50})
	check(big.validate({"type": "add", "amount": 6}, big.current_player_id) == "", "max_step 6 allows adding 6")
	check(TestSettings.of(&"template_game", {"max_step": 99}).get_int(&"max_step") == 6, "an out-of-range number is clamped")
	check(TestSettings.of(&"template_game", {"target": 7}).get_int(&"target") == 21, "a value that isn't a choice falls back to the default")
	var s := TestSettings.of(&"template_game")
	s.set_value(&"player_count", 99)
	check(s.player_count == 4, "player_count outside 2-20 falls back to the default (4)")

	print("# random first player: same seed, same answer; every seat gets a chance")
	var firsts := {}
	for seed_value in 200:
		var a := game_for(20, {}, seed_value)
		check(a.current_player_id == game_for(20, {}, seed_value).current_player_id, "seed %d agrees" % seed_value) if seed_value < 3 else null
		firsts[a.current_player_id] = true
	check(firsts.size() >= 15, "over 200 seeds, %d of 20 seats started" % firsts.size())

	print("# online contract: replicas that replay the same commands stay identical (20 players)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var diverged := 0
	var finished := 0
	for match_index in 30:
		var host := game_for(20, {"target": 100}, match_index)
		var replica := game_for(20, {"target": 100}, match_index)
		var guard := 0
		while host.phase == RaceGame.Phase.PLAYING and guard < 500:
			guard += 1
			var command := {"type": "add", "amount": 1 + rng.randi() % 3}
			var actor := host.current_player_id
			if host.validate(command, actor) != "":
				command["amount"] = 1
			host.execute(command)
			replica.execute(command)
			if replica.to_dict() != host.to_dict():
				diverged += 1
				break
		finished += 1 if host.phase == RaceGame.Phase.MATCH_OVER else 0
	check(diverged == 0 and finished == 30, "30 full 20-player matches: replicas never diverged, all finished")

	print("# snapshots")
	var mid := game_for(12, {"target": 50})
	for i in 5:
		mid.execute({"type": "add", "amount": 2})
	var restored := RaceGame.new()
	restored.from_dict(mid.to_dict())
	check(restored.to_dict() == mid.to_dict() and restored.player_count == 12, "a fresh game restored from a snapshot is identical, with 12 players")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
