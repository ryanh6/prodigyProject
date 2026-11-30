extends SceneTree
## Middle Race's board model and scene components in isolation:
##   godot --headless --path . --script games/middle_race/tests/test_components.gd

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
	print("# board model")
	var board := MiddleRaceBoard.new()
	board.reset(3)
	check(board.racers.size() == 3 and board.racers[2].avatar == 2, "the board owns racer initialization")
	check(board.move_racer(0, 5) == 5, "movement reports the actual displacement")
	board.move_racer(1, 5)
	check(board.racers_at(5, 0) == [1], "the board answers occupancy queries")
	check(board.jump_destination(2, 5, 1) == 6, "a jump skips an occupied space")
	check(board.move_racer(0, -100) == -5 and board.racers[0].position == 0, "the start boundary clamps movement")
	board.move_racer(0, 100)
	check(board.finish_order == [0] and not board.is_active(0), "a finish is recorded once")
	check(board.move_racer(0, 2) == 0 and board.finish_order == [0], "a finished racer cannot re-enter the track")
	check(not board.place_remaining_last(), "the last racer is not placed while two are still running")
	board.move_racer(1, 100)
	check(board.place_remaining_last() and board.finish_order == [0, 1, 2], "the last racer is placed automatically")
	var copy := MiddleRaceBoard.new()
	copy.restore_racers(board.racer_snapshots(), board.finish_order)
	check(copy.racer_snapshots() == board.racer_snapshots(), "the board restores its racers")
	copy.racers[1].position = 9
	check(board.racers[1].position == 30, "a restored board does not alias live racers")

	print("# scene components")
	var panel := (load("res://games/middle_race/scenes/player_panel.tscn") as PackedScene).instantiate() as MiddleRacePlayerPanel
	root.add_child(panel)
	check(panel.hand is MiddleRaceHandView, "the panel composes a dedicated hand scene")
	panel.free()

	var descriptor := GameRegistry.find(&"middle_race")
	var race := descriptor.create_logic() as MiddleRaceGame
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, 10)
	race.start_match(settings, 1)
	check(race.racers.size() == 10 and race.racers == race.board.racers, "the game's racer list is the board's, not a copy")
	for role in 10:
		race.execute({"type": "draft", "role": role})
	var track := (load("res://games/middle_race/scenes/track_view.tscn") as PackedScene).instantiate() as MiddleRaceTrackView
	root.add_child(track)
	track.race = race
	var token := load("res://games/middle_race/assets/tokens/with.png") as Texture2D
	for role in MiddleRaceRoles.NAMES.size():
		track.tokens.append(token)
	track.refresh()
	check(track.get_child_count() == 10, "the track creates one piece scene per racer")
	var first_piece := track.get_child(0)
	race.board.move_racer(0, 3)
	track.refresh()
	check(first_piece in track.get_children() and track.get_child_count() == 10, "movement reuses the existing piece views")
	# The board art has START, spaces 1..29 and GOAL baked in; pieces must sit over those cells.
	track.size = Vector2(1000, 400)
	var boxes := track.piece_boxes()
	var start_cell := track._cell_rect(0)
	var cell_one := track._cell_rect(1)
	var cell_last := track._cell_rect(MiddleRaceTrackView.Rules.GOAL - 1)
	var goal_cell := track._cell_rect(MiddleRaceTrackView.Rules.GOAL)
	check(is_equal_approx(start_cell.end.x, cell_one.position.x), "START ends where space 1 begins")
	check(is_equal_approx(cell_last.end.x, goal_cell.position.x), "the last space ends where GOAL begins")
	check(absf(cell_one.size.x - cell_last.size.x) < 0.01 and cell_one.size.x > 0, "the 29 numbered cells are evenly sized")
	check(start_cell.size.x < cell_one.size.x and goal_cell.size.x < cell_one.size.x, "START and GOAL are narrow end cells (sideways lettering), narrower than a numbered space")
	var spaces_wide := (goal_cell.position.x - cell_one.position.x) / cell_one.size.x
	check(absf(spaces_wide - (MiddleRaceTrackView.Rules.GOAL - 1)) < 0.01, "the board has exactly GOAL-1 numbered cells between START and GOAL")
	var piece_box: Rect2 = boxes[0]
	var cell_of_piece := track._cell_rect(race.racers[0].position)
	check(absf(piece_box.get_center().x - cell_of_piece.get_center().x) < 20.0, "a piece is centred over its board cell")
	check(track.get_combined_minimum_size().y > 0, "the track's layout height follows the board's aspect ratio")
	var drawn_height := track.size.x * track.BOARD_SRC.size.y / track.BOARD_SRC.size.x
	check(drawn_height > track.get_combined_minimum_size().y + 50.0, "the full arc is drawn below the layout height so the turn area can overlap it")
	# Tokens are portrait art. A piece box has the art's proportions and the piece is never squashed.
	check(piece_box.size.x < piece_box.size.y and is_equal_approx(piece_box.size.x / piece_box.size.y, MiddleRacePieceView.ASPECT), "a piece box is portrait, with the token art's proportions")
	track.refresh()
	var shown: MiddleRacePieceView = track._pieces[0]
	check(is_equal_approx(shown.size.x / shown.size.y, token.get_width() / float(token.get_height())), "a piece shows its token at the art's own proportions")
	check(is_equal_approx(shown.position.y + shown.size.y, piece_box.end.y), "a piece stands on the bottom edge of its box")
	var square := ImageTexture.create_from_image(Image.create(100, 100, false, Image.FORMAT_RGBA8))
	shown.present(square, Rect2(10, 20, 40, 60), true)
	check(shown.size == Vector2(40, 40) and shown.position == Vector2(10, 40), "art with another shape is letterboxed onto the box's bottom edge, not stretched")
	for role in MiddleRaceRoles.NAMES.size():
		var face := load("res://games/middle_race/assets/tokens/%s.png" % MiddleRaceRoles.NAMES[role].to_lower()) as Texture2D
		check(face != null and is_equal_approx(face.get_width() / float(face.get_height()), MiddleRacePieceView.ASPECT), "%s's token is drawn on the shared portrait canvas" % MiddleRaceRoles.NAMES[role])
	# Every pedestal is the same size and stands on the same baseline, so tokens line up side by side.
	var bases: Array[int] = []
	for role in MiddleRaceRoles.NAMES.size():
		var image := (load("res://games/middle_race/assets/tokens/%s.png" % MiddleRaceRoles.NAMES[role].to_lower()) as Texture2D).get_image()
		var foot := 0
		var base := -1
		for y in range(image.get_height() - 40, image.get_height()):
			var first := -1
			var last := -1
			for x in image.get_width():
				if image.get_pixel(x, y).a > 0.5:
					if first < 0:
						first = x
					last = x
			if first >= 0:
				foot = maxi(foot, last - first + 1)
				base = y
		bases.append(base)
		check(absi(foot - 104) <= 2, "%s's pedestal foot is the shared size (104 px, got %d)" % [MiddleRaceRoles.NAMES[role], foot])
	check(bases.min() >= 274 and bases.max() - bases.min() <= 1, "every token's pedestal stands on the bottom edge, on the same baseline (rows %d to %d)" % [bases.min(), bases.max()])
	track.free()

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
