extends SceneTree
## The winner screen at the end of a match: the top three, best first and biggest, with their wreaths:
##   godot --headless --path . --script tests/test_winner_screen.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func entries(scores: Array) -> Array:
	var list: Array = []
	for seat in scores.size():
		list.append({"icon": PlayerInfo.icon(seat), "score": scores[seat]})
	return list

func icon_width(screen: WinnerScreen, index: int) -> float:
	return (screen.shown[index]["icon"] as TextureRect).size.x

## Where a label's text sits: its top, its padding, then the font's ascent.
func baseline(label: Label) -> float:
	var pad := label.get_theme_stylebox("normal").content_margin_top
	return label.get_global_rect().position.y + maxf(pad, 0.0) + label.get_theme_font("font").get_ascent(label.get_theme_font_size("font_size"))

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	var screen := WinnerScreen.new()
	root.add_child(screen)
	await process_frame

	print("# five players")
	screen.show_winners(null, entries([12, 30, 7, 30 - 5, 18]), "Player 2 wins!", 4)
	await process_frame
	await process_frame
	check(screen.title_label.text == "Player 2 wins!", "the game's title")
	check(screen.shown.size() == 3, "only the top three")
	check(screen.shown.map(func(s): return s["seat"]) == [1, 3, 4], "best first: seats 2, 4, 5 (30, 25, 18)")
	check(icon_width(screen, 0) > icon_width(screen, 1) and icon_width(screen, 1) > icon_width(screen, 2), "each one smaller than the one before")
	var kinds := screen.shown.map(func(s): return s["wreath"].texture)
	check(kinds == [RankBadge.texture(RankBadge.Kind.GOLD), RankBadge.texture(RankBadge.Kind.SILVER), RankBadge.texture(RankBadge.Kind.BRONZE)], "gold, silver, bronze")
	check((screen.shown[2]["name_label"] as Label).text.ends_with("(you)"), "this device's player is marked")
	check((screen.shown[0]["place_label"] as Label).text.begins_with("1st") and (screen.shown[0]["place_label"] as Label).text.contains("30"), "place and score under each")
	var left_x := (screen.shown[0]["column"] as Control).get_global_rect().position.x
	var right_x := (screen.shown[2]["column"] as Control).get_global_rect().position.x
	check(left_x < right_x, "the winner is on the left")
	var bottoms := screen.shown.map(func(s): return (s["icon"] as TextureRect).get_global_rect().end.y)
	check(absf(bottoms[0] - bottoms[1]) < 1.0 and absf(bottoms[0] - bottoms[2]) < 1.0, "the portraits stand on one line (%s)" % str(bottoms))
	for key in ["name_label", "place_label"]:
		var sizes := screen.shown.map(func(s): return (s[key] as Label).get_theme_font_size("font_size"))
		check(sizes[0] == sizes[1] and sizes[0] == sizes[2], "the %ss are all the winner's size (%s)" % [key, str(sizes)])
		var lines := screen.shown.map(func(s): return baseline(s[key]))
		check(absf(lines[0] - lines[1]) < 1.0 and absf(lines[0] - lines[2]) < 1.0, "the %ss share a baseline (%s)" % [key, str(lines)])
	check(not screen.is_ready_to_continue(), "it is still appearing")
	await create_timer(4.0).timeout
	check(screen.is_ready_to_continue(), "then a click may leave")
	var clicked := [false]
	screen.continue_requested.connect(func() -> void: clicked[0] = true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	screen._gui_input(click)
	check(clicked[0], "and does")

	print("# ties share a place")
	screen.show_winners(null, entries([20, 20, 9, 3]), "Tie: Player 1 and Player 2", -1)
	await process_frame
	check(screen.shown[0]["place"] == 0 and screen.shown[1]["place"] == 0 and screen.shown[2]["place"] == 2, "1st, 1st, 3rd")
	check(is_equal_approx(icon_width(screen, 0), icon_width(screen, 1)), "the two winners are the same size")
	check(screen.shown[2]["wreath"].texture == RankBadge.texture(RankBadge.Kind.BRONZE), "the next one gets bronze")

	print("# two players")
	screen.show_winners(null, entries([4, 9]), "Player 2 wins!", -1)
	await process_frame
	check(screen.shown.size() == 2 and screen.shown[0]["seat"] == 1, "just the two, the winner first")

	print("# the winner alone (request_winner)")
	screen.show_winner(null, {"icon": PlayerInfo.icon(0), "detail": "1st  ·  5 - 3"}, "Player 1 wins the match!", 0, -1)
	await process_frame
	await process_frame
	check(screen.shown.size() == 1 and screen.podium.get_child_count() == 1, "only the winner")
	check(screen.shown[0]["wreath"].texture == RankBadge.texture(RankBadge.Kind.GOLD), "in the gold wreath")
	check((screen.shown[0]["place_label"] as Label).text == "1st  ·  5 - 3", "the line under the name is the game's")
	var middle: float = (screen.shown[0]["holder"] as Control).get_global_rect().get_center().x
	check(absf(middle - screen.size.x / 2.0) < 2.0, "centred (%.1f of %.1f)" % [middle, screen.size.x])
	check(screen.title_label.text == "Player 1 wins the match!", "titled by the game")
	screen.finish_now()
	check(screen.is_ready_to_continue() and is_equal_approx(screen.shown[0]["wreath"].modulate.a, WinnerScreen.WREATH_ALPHA), "finish_now shows the wreath")

	print("# a narrow window")
	root.get_window().size = Vector2i(720, 1280)
	await process_frame
	await process_frame
	screen.show_winners(null, entries([5, 4, 3]), "Player 1 wins!", -1)
	await process_frame
	await process_frame
	var podium_rect := screen.podium.get_global_rect()
	check(podium_rect.position.x >= 0.0 and podium_rect.end.x <= screen.size.x + 1.0, "the three fit across (%s)" % str(podium_rect))

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
