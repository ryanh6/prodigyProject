extends SceneTree
## Black and White's model and scene components in isolation:
##   godot --headless --path . --script games/black_and_white/tests/test_components.gd

var failures: int = 0


func _init() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1


func run() -> void:
	print("# player model")
	var game := BlackWhiteGame.new()
	game.start_match(TestSettings.of(&"black_and_white"), 1)
	var player := game.players[0]
	check(game.players[1].hand.size() == 9, "player hands initialize independently")
	player.place(4, &"black")
	check(not player.hand.has(4) and player.black_left == 4, "player owns its hand and public counts")
	check(game.players[1].hand.has(4) and game.players[1].black_left == 5, "a placement cannot affect another player")
	var snapshot := game.to_dict()
	snapshot["hands"][0].clear()
	check(not player.hand.is_empty(), "a snapshot does not alias the player's hand")
	player.clear_placement()
	check(player.placed_tile == -1 and player.placed_color == &"", "clearing a placement does not refill the hand")
	var limited := BlackWhiteGame.new()
	limited.set_viewer(1)
	limited.start_match(TestSettings.of(&"black_and_white"), 1)
	check(limited.players[0].hand.is_empty() and limited.players[1].hand.size() == 9, "the model respects hidden information")

	print("# scene components")
	var panel := (load("res://games/black_and_white/scenes/player_panel.tscn") as PackedScene).instantiate() as BlackWhitePlayerPanel
	root.add_child(panel)
	panel.show_hand(game.players[0], true, true, -1)
	check(panel.hand.is_showing_faces(), "the panel composes the reusable hand and can show its numbers")
	panel.show_hand(game.players[0], false, false, -1)
	check(not panel.hand.is_showing_faces(), "the panel can hide its player's numbers")
	panel.free()

	var board := (load("res://games/black_and_white/scenes/board_view.tscn") as PackedScene).instantiate() as BlackWhiteBoardView
	root.add_child(board)
	board.show_placements(game, 0)
	check(board.my_slot.disabled == false and board.opponent_slot.disabled, "the board view owns its two slots; only the first takes input")
	board.free()

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
