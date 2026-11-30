extends SceneTree
## Headless rules test:  godot --headless --path . --script games/card_chess/tests/test_logic.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	var game := CardChessGame.new()
	# classic: Player 2 goes second
	var settings := TestSettings.of(&"card_chess", {"best_of": 3, "board_size": 5, "coin_toss_first_round": false})

	print("# start + draft")
	var events := game.start_match(settings, 1)
	check(events[0]["type"] == CardChessGame.EV_ROUND_STARTED, "round_started event")
	check(game.phase == CardChessGame.Phase.DRAFT, "starts in draft")
	check(game.board.count_team_pieces(0) == 5 and game.board.count_team_pieces(1) == 5, "5 pieces each")
	check(game.board.piece_at(Vector2i(0, 4)).owner_id == 0, "player 0 on bottom row")

	var bad := {"type": "draft", "own_cards": ["rook", "rook"], "opponent_cards": ["bishop", "knight"]}
	check(game.validate(bad, 1) != "", "duplicate cards rejected")
	var good := {"type": "draft", "own_cards": ["rook", "bishop"], "opponent_cards": ["knight", "attacker"]}
	check(game.validate(good, 0) != "", "only the second player (Player 2) may draft")
	check(game.validate(good, 1) == "", "player 2 may draft")
	game.execute(good)
	check(game.phase == CardChessGame.Phase.PLAYING, "now playing")
	check(game.waiting_card == &"jumper", "leftover card waits")
	check(game.players[1].hand == [&"rook", &"bishop"], "chooser got own cards")
	check(game.players[0].hand == [&"knight", &"attacker"], "other player got theirs")

	print("# moves")
	# player 0 hand: knight, attacker. piece at (2,4) with attacker (index 1): forward = -y
	var attacker_moves := game.get_legal_moves(0, Vector2i(2, 4), 1)
	check(attacker_moves.has(Vector2i(2, 3)) and attacker_moves.has(Vector2i(2, 2)), "attacker steps 1 and 2 forward")
	check(attacker_moves.has(Vector2i(1, 3)) and attacker_moves.has(Vector2i(3, 3)), "attacker diagonals")
	check(game.get_legal_moves(1, Vector2i(2, 0), 0).is_empty(), "not player 1's turn")
	var knight_moves := game.get_legal_moves(0, Vector2i(2, 4), 0)
	check(knight_moves.has(Vector2i(0, 3)) and knight_moves.has(Vector2i(4, 3)), "knight L-moves")
	check(not knight_moves.has(Vector2i(1, 4)), "can't land on own piece")

	var move := {"type": "move", "from": Vector2i(2, 4), "to": Vector2i(2, 2), "card_index": 1}
	check(game.validate(move, 1) != "", "wrong player rejected")
	events = game.execute(move)
	var types := events.map(func(e): return e["type"])
	check(types == [&"piece_moved", &"cards_swapped", &"turn_changed"], "move events: %s" % str(types))
	check(game.current_player_id == 1, "turn passed")
	check(game.waiting_card == &"attacker" and game.players[0].hand[1] == &"jumper", "cards rotated")
	check(game.board.piece_by_id(events[0]["piece_id"]).position == Vector2i(2, 2), "piece id follows the piece")

	# player 1 attacker-like forward is +y; use rook (index 0) to go (2,0) -> (2,1)
	game.execute({"type": "move", "from": Vector2i(2, 0), "to": Vector2i(2, 1), "card_index": 0})
	# player 0 captures at (2,1) with attacker? hand now [knight, jumper]; use jumper: (2,2) over (2,1)?? lands (2,0)
	var jump := game.get_legal_moves(0, Vector2i(2, 2), 1)
	check(jump.has(Vector2i(2, 0)), "jumper leaps over adjacent piece to capture on far side")
	check(not jump.has(Vector2i(2, 3)), "jumper needs a piece to leap over")

	print("# snapshot")
	var snapshot := game.to_dict()
	var clone := CardChessGame.new()
	clone.from_dict(snapshot)
	check(clone.to_dict() == snapshot, "snapshot round-trips exactly")
	check(clone.get_legal_moves(0, Vector2i(2, 2), 1) == jump, "clone gives same legal moves")

	print("# throne win (hold for one opponent turn)")
	var g2 := _fresh(settings, good)
	_set_board(g2, [[0, 0, Vector2i(2, 1)], [1, 1, Vector2i(4, 0)], [2, 1, Vector2i(0, 0)]])
	# P0 hand: knight, attacker. Attacker one step forward: (2,1) -> (2,0) = P1's throne row
	events = g2.execute({"type": "move", "from": Vector2i(2, 1), "to": Vector2i(2, 0), "card_index": 1})
	var etypes := events.map(func(e): return e["type"])
	check(&"throne_claimed" in etypes and g2.phase == CardChessGame.Phase.PLAYING, "throne claimed, round continues")
	events = g2.execute({"type": "move", "from": Vector2i(4, 0), "to": Vector2i(4, 1), "card_index": 0})
	etypes = events.map(func(e): return e["type"])
	check(&"round_ended" in etypes and g2.last_winner_id == 0, "held throne -> round won")
	check(g2.phase == CardChessGame.Phase.ROUND_OVER and g2.tracker.rounds_won == [1, 0], "round over, score 1-0")
	check(g2.validate({"type": "next_round"}, 0) == "", "next_round allowed")
	g2.execute({"type": "next_round"})
	check(g2.phase == CardChessGame.Phase.DRAFT and g2.tracker.round_number == 2, "round 2 begins in draft")

	print("# throne claim is lost if dislodged")
	var g5 := _fresh(settings, good)
	_set_board(g5, [[0, 0, Vector2i(2, 1)], [3, 0, Vector2i(4, 4)], [1, 1, Vector2i(2, 2)], [2, 1, Vector2i(0, 0)]])
	g5.execute({"type": "move", "from": Vector2i(2, 1), "to": Vector2i(2, 0), "card_index": 1})  # P0 claims by capturing (x=2,y=0)? empty -> claims
	check(g5.throne_claimant_id == 0, "claimed")
	# P1 captures the throne holder with rook from (2,2)? needs line: (2,2)->(2,1) not throne. use piece at (0,0) rook along row to (2,0)? blocked? rook is single step.
	g5.board.move_piece(g5.board.piece_at(Vector2i(0, 0)), Vector2i(1, 0))
	events = g5.execute({"type": "move", "from": Vector2i(1, 0), "to": Vector2i(2, 0), "card_index": 0})
	check(g5.throne_claimant_id == -1 and g5.phase == CardChessGame.Phase.PLAYING, "capturing the holder cancels the claim")

	print("# elimination + match end (best of 1)")
	var one_round := TestSettings.of(&"card_chess", {"best_of": 1, "coin_toss_first_round": false})
	var g4 := _fresh(one_round, good)
	_set_board(g4, [[0, 0, Vector2i(2, 1)], [1, 1, Vector2i(2, 0)]])
	g4.players[0].hand.assign([&"rook", &"attacker"])
	events = g4.execute({"type": "move", "from": Vector2i(2, 1), "to": Vector2i(2, 0), "card_index": 0})
	etypes = events.map(func(e): return e["type"])
	check(&"piece_captured" in etypes and &"round_ended" in etypes and &"match_ended" in etypes, "elimination ends round and match")
	check(g4.phase == CardChessGame.Phase.MATCH_OVER, "match over")

	print("# malformed commands are rejected, not crashed on")
	var g6 := _fresh(settings, good)
	check(g6.validate({"type": "move", "from": "x", "to": 3, "card_index": "a"}, 0) != "", "bad types")
	check(g6.validate({"type": "move"}, 0) != "", "missing fields")
	check(g6.validate({"type": "explode"}, 0) != "", "unknown command")
	check(g6.validate({"type": "move", "from": Vector2i(2, 4), "to": Vector2i(2, 3), "card_index": 9}, 0) != "", "card index out of range")


	print("# turn order: coin toss")
	var toss := TestSettings.of(&"card_chess")   # coin toss is on by default
	check(toss.get_bool(&"coin_toss_first_round") and toss.get_bool(&"loser_goes_second"), "both turn-order options default to on")
	var seconds := {}
	for seed_value in 40:
		var a := CardChessGame.new()
		var b := CardChessGame.new()
		a.start_match(toss, seed_value)
		b.start_match(toss, seed_value)
		if a.second_player_id != b.second_player_id:
			check(false, "seed %d: peers disagree on the coin toss" % seed_value)
		seconds[a.second_player_id] = true
		if seed_value == 0:
			check(a.turn_order_reason == &"coin_toss", "reason recorded: coin_toss")
			check(a.current_player_id == 1 - a.second_player_id, "the other player moves first")
	check(seconds.has(0) and seconds.has(1), "over 40 seeds both players get to go second")
	var off := CardChessGame.new()
	var no_toss := TestSettings.of(&"card_chess", {"coin_toss_first_round": false})
	off.start_match(no_toss, 5)
	check(off.second_player_id == 1 and off.turn_order_reason == &"default", "coin toss off: Player 2 goes second")

	print("# turn order: loser goes second")
	var lg := CardChessGame.new()
	lg.start_match(no_toss, 1)
	lg.execute(good)
	lg._end_round(0, "test")                      # Player 1 wins round 1
	lg.execute({"type": "next_round"})
	check(lg.second_player_id == 1 and lg.turn_order_reason == &"round_loser", "P1 won, so P2 (the loser) goes second")
	check(lg.current_player_id == 0, "P1 moves first")
	var draft2 := {"type": "draft", "own_cards": ["rook", "bishop"], "opponent_cards": ["knight", "attacker"]}
	lg.execute(draft2)
	lg._end_round(1, "test")                      # Player 2 wins round 2
	lg.execute({"type": "next_round"})
	check(lg.second_player_id == 0 and lg.turn_order_reason == &"round_loser", "P2 won, so P1 (the loser) goes second")
	check(lg.current_player_id == 1, "P2 moves first")
	check(lg.validate(draft2, 1) != "" and lg.validate(draft2, 0) == "", "now Player 1 is the one who picks the cards")
	lg.execute(draft2)
	check(lg.players[0].hand == [&"rook", &"bishop"], "the new second player's picks go to their own hand")
	var snap := lg.to_dict()
	var lg2 := CardChessGame.new()
	lg2.from_dict(snap)
	check(lg2.second_player_id == 0 and lg2.turn_order_reason == &"round_loser" and lg2.to_dict() == snap, "turn order survives a snapshot")

	print("# turn order: loser-goes-second off keeps the second player")
	var keep := TestSettings.of(&"card_chess", {"coin_toss_first_round": false, "loser_goes_second": false})
	var kg := CardChessGame.new()
	kg.start_match(keep, 1)
	kg.execute(good)
	kg._end_round(1, "test")                      # even if Player 2 wins, nothing changes
	kg.execute({"type": "next_round"})
	check(kg.second_player_id == 1 and kg.turn_order_reason == &"unchanged", "second player unchanged")
	kg.execute(draft2)
	kg._end_round(0, "test")
	kg.execute({"type": "next_round"})
	check(kg.second_player_id == 1, "still unchanged after another round")
	var ct_keep := TestSettings.of(&"card_chess", {"loser_goes_second": false})   # coin toss on, loser rule off
	var ck := CardChessGame.new()
	ck.start_match(ct_keep, 3)
	var tossed := ck.second_player_id
	ck.execute({"type": "draft", "own_cards": ["rook", "bishop"], "opponent_cards": ["knight", "attacker"]})
	ck._end_round(1 - tossed, "test")
	ck.execute({"type": "next_round"})
	check(ck.second_player_id == tossed, "tossed second player stays for the whole match")

	print("# settings round-trip")
	var schema := GameRegistry.find(&"card_chess").settings_schema()
	var rt := GameSettings.from_dict(schema, {"best_of": 5, "board_size": 7, "coin_toss_first_round": false, "loser_goes_second": false})
	check(rt.get_int(&"best_of") == 5 and rt.get_int(&"board_size") == 7 and not rt.get_bool(&"coin_toss_first_round") and not rt.get_bool(&"loser_goes_second"), "dict -> settings")
	check(GameSettings.from_dict(schema, {"best_of": 3, "board_size": 5}).get_bool(&"coin_toss_first_round"), "keys missing from an old file default to on")
	check(GameSettings.from_dict(schema, {"board_size": 6, "best_of": 4}).get_int(&"board_size") == 5, "an invalid board size falls back to the default")
	check(rt.player_count == 2, "a two-player game always has player_count 2")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _fresh(match_settings: GameSettings, draft: Dictionary) -> CardChessGame:
	var g := CardChessGame.new()
	g.start_match(match_settings, 1)
	g.execute(draft)
	return g


## entries: [piece_id, owner, cell]
func _set_board(g: CardChessGame, entries: Array) -> void:
	var pieces: Array = []
	for e in entries:
		pieces.append({"id": e[0], "owner": e[1], "pos": e[2]})
	g.board.from_dict({"size": 5, "next_id": 99, "pieces": pieces})
