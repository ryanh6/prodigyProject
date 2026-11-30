extends SceneTree
## The shared player strip and its seats (the roster every game draws the same way):
##   godot --headless --path . --script tests/test_player_strip.gd

var failures := 0

## A game whose play order the test sets by hand.
class OrderedGame extends GameLogic:
	var order: Array[int] = []
	func play_order() -> Array[int]:
		return order

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

## A left click delivered straight to the seat (clicks through the whole screen are covered by each game's UI test).
func click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	control._gui_input(event)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var host := Control.new()
	host.size = Vector2(1180, 300)
	root.add_child(host)

	print("# the strip builds one seat per player")
	var strip := load("res://scenes/core/player_strip.tscn").instantiate() as PlayerStrip
	host.add_child(strip)
	strip.size = Vector2(1180, 0)
	var icons: Array = []
	for seat in 9:
		icons.append(PlayerInfo.icon(seat))
	strip.setup(icons)
	await process_frame
	await process_frame
	check(strip.seats.size() == 9 and strip.get_child_count() == 9, "nine seats")
	check(strip.seats[4].seat == 4 and strip.seats[4].badge.name_label.text == "Player 5", "each knows its player and name")
	check(strip.seats[2].icon.texture == icons[2], "...and its portrait")
	check(strip.seats.all(func(s: PlayerSeat) -> bool: return is_equal_approx(s.custom_minimum_size.x, strip.seats[0].custom_minimum_size.x)), "every seat is the same width")
	check(strip.get_combined_minimum_size().x <= 1180.0, "nine seats fit the page (%.0f of 1180)" % strip.get_combined_minimum_size().x)

	print("# a crowded strip shrinks the portraits, never below the minimum")
	check(PlayerStrip.seat_width_for(1180.0, 8, 6.0) == PlayerStrip.MAX_SEAT_WIDTH, "few players: the widest seat")
	check(PlayerStrip.seat_width_for(1180.0, 13, 6.0) < PlayerStrip.MAX_SEAT_WIDTH, "13 players: narrower seats")
	check(PlayerStrip.seat_width_for(300.0, 13, 6.0) == PlayerStrip.MIN_SEAT_WIDTH, "far too many: the minimum")
	check(strip.icon_size_for(PlayerStrip.MIN_SEAT_WIDTH) < strip.max_icon_size, "a narrow seat gets a smaller portrait")
	strip.max_icon_size = 50.0
	check(strip.seats[0].icon.custom_minimum_size.x == 50.0, "a game can cap the portrait size")
	strip.max_icon_size = PlayerSeat.DEFAULT_ICON

	print("# whose turn it is")
	strip.set_active_seat(3)
	check(strip.seats[3].is_active() and strip.seats.filter(func(s: PlayerSeat) -> bool: return s.is_active()).size() == 1, "exactly one seat is active")
	await create_timer(PlayerSeat.LIFT_TIME + 0.1).timeout
	check(strip.seats[3].icon.scale.x > 1.0 and strip.seats[0].icon.scale.x == 1.0, "the active portrait lifts")
	strip.set_active_seat(-1)
	check(not strip.seats[3].is_active(), "-1: nobody's turn")

	print("# clicking a player")
	var picked: Array = []
	strip.seat_chosen.connect(func(seat: int) -> void: picked.append(seat))
	click(strip.seats[1])
	check(picked.is_empty(), "nothing happens until a seat is made clickable")
	strip.set_targetable_seats([1, 5])
	check(strip.seats[1].is_pickable() and strip.seats[5].is_pickable() and not strip.seats[2].is_pickable(), "exactly the listed seats are clickable")
	check(strip.seats[1].icon.material != null and strip.seats[2].icon.material == null, "a clickable portrait flashes")
	click(strip.seats[5])
	check(picked == [5], "the click says which seat")
	click(strip.seats[2])
	check(picked == [5], "a seat that isn't clickable ignores the click")
	strip.clear_marks()
	check(not strip.seats[1].is_pickable() and strip.seats[1].icon.material == null, "clearing the marks stops the flash")

	print("# score and lines")
	var seat := strip.seats[0]
	check(not seat.score_chip.visible, "no score chip until there is a score")
	seat.set_score(27)
	check(seat.score_label.text == "27" and seat.score_chip.visible, "the score")
	check(seat.line(0) == null and seat.line_count() == 0, "no lines until a game asks")
	seat.set_line(1, "14 coins")
	check(seat.line_count() == 2 and seat.line(1).text == "14 coins" and seat.line(0).text == "", "a line is made when set (and the ones before it, empty)")
	seat.set_line(0, "2 to place", PlayerSeat.GOOD)
	check(seat.line(0).get_theme_color("font_color") == PlayerSeat.GOOD, "a line takes a colour")
	seat.set_line(1, "")
	check(seat.line(1).visible, "an empty line keeps its height, so the seat doesn't jump")

	print("# the score look (ScoreStyle, the same everywhere)")
	await process_frame
	var box := seat.score_chip
	var box_style := box.get_theme_stylebox("panel")
	check(box_style is StyleBoxEmpty, "no box or chip behind the number")
	check(seat.score_label.get_theme_font("font") == ScoreStyle.number_font(seat.icon_size), "the gothic score face")
	check(seat.score_label.get_theme_font_size("font_size") == ScoreStyle.font_size(seat.icon_size), "sized to the portrait")
	var icon_rect := seat.icon.get_global_rect()
	var box_rect := box.get_global_rect()
	var baseline := box_rect.position.y + ScoreStyle.ascent(seat.icon_size)
	check(absf(baseline - icon_rect.end.y) < 1.5, "the number sits on the portrait's bottom edge (%s vs %s)" % [baseline, icon_rect.end.y])
	var side := seat.icon_size
	var unit := ScoreStyle.unit_label(seat.score_label)
	var column_left := icon_rect.end.x - ScoreStyle.overlap(side)
	var column_right := column_left + ScoreStyle.digit_column(side)
	check(box_rect.position.x < column_left and box_rect.end.x > icon_rect.end.x, "the ones digit overlaps the portrait's right edge, the score hangs off it")
	check(absf(seat.icon.get_global_rect().get_center().x - seat.get_global_rect().get_center().x) < 1.0, "the portrait stays centred in the seat with a score showing")
	var unit_text := func() -> float: return unit.get_global_rect().position.x
	var column_middle := (column_left + column_right) / 2.0
	var ones_at := func() -> float: return seat.score_label.get_global_rect().position.x + ScoreStyle.ones_centre(seat.score_label.text, side)
	check(absf(ones_at.call() - column_middle) < 1.0, "the ones digit is centred on its column")
	check(absf(unit_text.call() - seat.score_label.get_global_rect().end.x - ScoreStyle.unit_offset(seat.score_label.text, side)) < 0.5, "\"pts\" follows the number")
	var small := ScoreStyle.unit_size(side)
	var unit_baseline := unit.get_global_rect().position.y + unit.get_theme_stylebox("normal").content_margin_top + ScoreStyle.font(small).get_ascent(small)
	check(absf(unit_baseline - baseline) < 1.5, "\"pts\" is a subscript: it sits on the number's baseline")
	seat.set_score(130)
	await process_frame
	check(absf(ones_at.call() - column_middle) < 1.0 and box.get_global_rect().position.x < box_rect.position.x - 1.0, "more digits grow to the left: the ones digit stays in its column")
	check(unit != null and unit.text == "pts" and unit.visible and unit.get_theme_font_size("font_size") < seat.score_label.get_theme_font_size("font_size"), "a smaller \"pts\" in the same face follows the number")
	var ones_ends := {}
	var tucks := {}
	for score in [7, 12, 17, 10, 21, 1]:
		seat.set_score(score)
		await process_frame
		ones_ends[score] = ones_at.call()
		tucks[score] = seat.score_label.get_global_rect().end.x - unit.get_global_rect().position.x
	var aligned := true
	for score in ones_ends:
		aligned = aligned and absf(ones_ends[score] - column_middle) < 1.0
	check(aligned, "every ones digit sits in the same column (7, 12, 17, 10, 21, 1)")
	check(ScoreStyle.text_width("11", side) < ScoreStyle.text_width("1", side) * 2.0, "the digits are tracked tight (not spread out in equal columns)")
	check(tucks[17] > tucks[12] and tucks[17] <= ScoreStyle.font_size(side) * ScoreStyle.MAX_TUCK_RATIO + 0.5, "\"pts\" tucks a little under the 7's arm, no more than MAX_TUCK_RATIO")
	check(seat.score_label.get_theme_constant("outline_size") > 0 and unit.get_theme_constant("outline_size") > 0, "a faint halo round the number and \"pts\"")
	seat.set_score(-4)
	await process_frame
	check(absf(ones_at.call() - column_middle) < 1.0, "a minus sign goes to the left too: the ones digit stays in its column")
	print("# mirrored: the score on the portrait's bottom-left corner")
	seat.set_score_on_left(true)
	var left_middle := icon_rect.position.x + ScoreStyle.overlap(side) - ScoreStyle.digit_column(side) / 2.0
	var mirrored_ok := true
	for score in [7, 1, 21, 17]:
		seat.set_score(score)
		await process_frame
		mirrored_ok = mirrored_ok and absf(ones_at.call() - left_middle) < 1.0
	check(mirrored_ok, "the ones digit is centred on a column reaching `overlap` over the portrait's left edge (7, 1, 21, 17)")
	check(unit.get_global_rect().position.x > icon_rect.position.x and box.get_global_rect().position.x < icon_rect.position.x, "the digits hang off the left edge, \"pts\" sits over the portrait")
	check(absf(box.get_global_rect().position.y + ScoreStyle.ascent(side) - icon_rect.end.y) < 1.5, "still on the portrait's bottom edge")
	seat.set_score_on_left(false)
	seat.set_score(-4)
	var material := seat.score_label.material as ShaderMaterial
	var tint: Color = material.get_shader_parameter(&"tint") if material != null else Color.WHITE
	check(material != null and unit.material is ShaderMaterial and tint.is_equal_approx(PlayerInfo.icon_color(seat.icon.texture)), "the ink is a gradient to the animal's colour, on the number and \"pts\"")
	seat.set_score(27)

	print("# the seats can be drawn in a game's turn order")
	check(strip.display_order() == [0, 1, 2, 3, 4, 5, 6, 7, 8], "at first: seat order")
	strip.set_display_order([3, 0, 8, 1])
	await process_frame
	check(strip.display_order() == [3, 0, 8, 1, 2, 4, 5, 6, 7], "the listed seats first; the others follow in seat order")
	check(strip.get_child(0) == strip.seats[3] and strip.get_child(2) == strip.seats[8] and strip.get_child(8) == strip.seats[7], "the seats move on screen")
	check(strip.seats[3].seat == 3 and strip.seats[8].seat == 8 and strip.seats[3].badge.name_label.text == "Player 4", "`seats` is still indexed by seat id")
	strip.set_display_order([5, 5, 99, -1, 2])
	check(strip.display_order()[0] == 5 and strip.display_order()[1] == 2 and strip.display_order().size() == 9, "repeats and unknown ids are ignored")
	strip.set_display_order([])
	await process_frame
	check(strip.display_order() == [0, 1, 2, 3, 4, 5, 6, 7, 8] and strip.get_child(0) == strip.seats[0], "an empty order is seat order again")
	strip.set_targetable_seats([4])
	strip.set_display_order([4, 3])
	await process_frame
	check(strip.seats[4].is_pickable() and not strip.seats[3].is_pickable(), "moving a seat keeps its marks")
	strip.clear_marks()
	strip.set_display_order([])

	print("# the strip follows the game's play order by itself")
	var game := OrderedGame.new()
	game.order = [2, 0, 1]
	var row := load("res://scenes/core/player_strip.tscn").instantiate() as PlayerStrip
	host.add_child(row)
	row.size = Vector2(600, 0)
	row.setup([PlayerInfo.icon(0), PlayerInfo.icon(1), PlayerInfo.icon(2)], game)
	await process_frame
	await process_frame
	check(row.display_order() == [2, 0, 1] and row.get_child(0) == row.seats[2], "from the start: left to right in play order")
	check(row.seats[2].position.x < row.seats[0].position.x and row.seats[0].position.x < row.seats[1].position.x, "...on screen too")
	var old_x := row.seats[2].position.x
	game.order = [1, 2, 0]
	row.set_active_seat(1)   # any redraw re-reads the order: no extra call from the game
	await process_frame
	await process_frame
	check(row.display_order() == [1, 2, 0], "a new play order is picked up when the screen marks the seats")
	check(row.seats[2].is_gliding(), "a seat that moves glides there (the shared panel glide)")
	await create_timer(Motion.GLIDE_TIME + 0.15).timeout
	check(row.seats[1].position.x < row.seats[2].position.x and row.seats[2].position.x < row.seats[0].position.x and not row.seats[2].is_gliding(), "...and lands in its new place")
	check(row.seats[2].position.x > old_x, "seat 3 moved right, one place")
	var custom := load("res://scenes/core/player_panel.tscn") as PackedScene
	row.setup([PlayerInfo.icon(0), PlayerInfo.icon(1)], null, custom)
	check(row.seats[0].get_script() == load("res://scripts/core/player_panel.gd"), "a game can give the strip its own PlayerPanel scene")
	row.queue_free()

	print("# a game's own control goes under the portrait")
	var extra := ColorRect.new()
	extra.custom_minimum_size = Vector2(20, 30)
	seat.add_content(extra)
	check(extra.get_parent() == seat.content, "it sits in the content slot")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
