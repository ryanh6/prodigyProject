extends SceneTree
## PlayingCard: the one card every game's cards are made from. Pins down that the cards of every game share its
## shape, hover pop, selected outline, flip and travel, and that no screen shows text on hover.
##   godot --headless --path . --script tests/test_playing_card.gd

const CARD_GAMES: Array[StringName] = [&"card_chess", &"middle_race", &"cutline", &"gem_market_exchange"]

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _init() -> void:
	run.call_deferred()

func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	await _test_shape_and_pop()
	await _test_flip()
	await _test_travel()
	for game_id in CARD_GAMES:
		await _test_game(game_id)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _test_shape_and_pop() -> void:
	print("# one shape, one pop, one outline")
	var host := Control.new()
	root.add_child(host)
	var card := PlayingCard.new()
	host.add_child(card)
	card.set_card_height(170.0)
	card.show_face(null, "7")
	await process_frame
	check(card.card_global_rect().size == PlayingCard.size_for(170.0) and PlayingCard.size_for(170.0) == Vector2(120, 170), "a card is ASPECT wide for its height (120 x 170)")
	check(PlayingCard.lift_for(170.0) == LiftButton.LIFT and PlayingCard.lift_for(52.0) == LiftButton.LIFT and PlayingCard.lift_for(27.0) < LiftButton.LIFT and PlayingCard.lift_for(10.0) == PlayingCard.MIN_LIFT, "how far a card pops follows its size, within limits")
	check(card.caption_label.visible and card.caption_label.text == "7", "a face with no artwork is a plain card showing its caption")
	card._set_hovered(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(absf(card.lift - card.lift_height * LiftButton.HOVER_FRACTION) < 1.0, "hovering pops it up a little (%.0f px)" % card.lift)
	card.disabled = true
	card._set_hovered(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(card.lift < 0.5 and card.mouse_default_cursor_shape == Control.CURSOR_ARROW and card.mouse_filter == Control.MOUSE_FILTER_PASS, "a card that can't be clicked doesn't pop, has no hand cursor, and lets clicks through")
	card.disabled = false
	card._set_hovered(true)
	check(card.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND and card.mouse_filter == Control.MOUSE_FILTER_STOP, "a clickable card shows the hand cursor and keeps the click")
	card.set_selected(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(card.lift > card.lift_height * 0.9 and card.art.scale.y > 1.07, "selecting raises it all the way and it grows")
	check(card.outline.visible and (card.outline.get_theme_stylebox("panel") as StyleBoxFlat).border_color == PlayingCard.SELECTED_COLOR, "with the gold outline")
	card.set_selected(false)
	card._set_hovered(false)
	await wait(Motion.LIFT_TIME + 0.1)
	check(card.lift < 0.5 and not card.outline.visible, "deselected and left, it settles back")
	var headroom := PlayingCard.headroom_for_height(170.0)
	check(not card._has_point(Vector2(10, headroom * 0.5)) and card._has_point(Vector2(10, headroom + 5.0)), "the mouse counts over the card, never over its empty head-room")
	card.show_empty()
	card._set_hovered(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(card.lift < 0.5 and card.plate.visible, "an empty slot never pops")
	card._set_hovered(false)
	card.set_pickable(true)
	card.show_back()
	check(card.plate.material != null and card._picture_pulse != null and not card.disabled, "a pickable card is clickable and pulses")
	card.set_pickable(false)
	check(card.plate.material == null and card._picture_pulse == null and card.disabled, "...and stops when it is not")
	check(card.picture.material != null and float(card.picture.material.get_shader_parameter("corner")) > 0.0, "the artwork is always cut to rounded corners")
	var flat := PlayingCard.new()
	flat.reserve_headroom = false
	host.add_child(flat)
	flat.set_card_height(100.0)
	check(flat.custom_minimum_size == PlayingCard.size_for(100.0), "without head-room a card is exactly its size (it rises out of it)")
	check(CardView.new() is PlayingCard and CutlineChip.new() is PlayingCard and GemMarketCardView.new() is PlayingCard \
		and load("res://games/middle_race/scenes/move_card.tscn").instantiate() is PlayingCard, "every game's card class is a PlayingCard")
	host.queue_free()


func _test_flip() -> void:
	print("# one flip")
	var host := Control.new()
	root.add_child(host)
	var card := PlayingCard.new()
	host.add_child(card)
	card.set_card_height(100.0)
	card.show_back()
	var face := PlaceholderTexture2D.new()
	var t0 := Time.get_ticks_msec()
	card.flip_to_face(face)
	await wait(Motion.CARD_FLIP_TIME * 0.25)
	check(card.flip_squash < 0.9 and card.side == PlayingCard.CardSide.BACK, "the card squashes toward its edge before it changes")
	await wait(Motion.CARD_FLIP_TIME * 0.5)
	check(card.side == PlayingCard.CardSide.FACE and card.picture.texture == face, "...shows its new side at the edge")
	await card.flip_to_back()
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	check(card.flip_squash == 1.0 and card.side == PlayingCard.CardSide.BACK, "a second flip finishes the first and turns it back over")
	check(took < Motion.CARD_FLIP_TIME * 2.0 + 0.3, "flips take Motion.CARD_FLIP_TIME (%.2fs for one and a half)" % took)
	host.queue_free()


func _test_travel() -> void:
	print("# one way to travel")
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var from := PlayingCard.new()
	var to := PlayingCard.new()
	for card: PlayingCard in [from, to]:
		host.add_child(card)
		card.set_card_height(80.0)
	from.position = Vector2(20, 20)
	to.position = Vector2(400, 300)
	from.show_face(null, "3")
	await process_frame
	var ghost := from.make_ghost(host)
	check(ghost.side == from.side and ghost.caption == "3" and ghost.mouse_filter == Control.MOUSE_FILTER_IGNORE and not ghost.lift_enabled, "a flying copy looks like the card, ignores the mouse and never rises")
	check(ghost.get_global_rect().is_equal_approx(from.card_global_rect()), "...and starts exactly on the card")
	var target := to.card_global_rect()
	var t0 := Time.get_ticks_msec()
	PlayingCard.fly_ghosts(host, [[ghost, target]])
	await wait(Motion.CARD_MOVE_TIME * 0.5)
	var halfway := ghost.get_global_rect().position
	check(halfway.distance_to(target.position) > 20.0 and halfway.distance_to(from.card_global_rect().position) > 20.0, "it crosses the table")
	await wait(Motion.CARD_MOVE_TIME * 0.45)
	check(ghost.get_global_rect().position.distance_to(target.position) < 12.0, "it is landing on the target by Motion.CARD_MOVE_TIME")
	await wait(0.2)
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	check(not is_instance_valid(ghost), "...and is gone once it has landed (%.2fs)" % took)
	host.queue_free()


## A game's screen, built the way a local match builds it.
func _open_game(game_id: StringName) -> Array:
	var descriptor := GameRegistry.find(game_id)
	var controller := LocalController.new()
	controller.descriptor = descriptor
	root.add_child(controller)
	var holder: Array = []
	controller.match_started.connect(func() -> void:
		var built := descriptor.instantiate_screen()
		root.add_child(built)
		built.bind(controller)
		holder.append(built))
	controller.start_match(GameSettings.create(descriptor.settings_schema()))
	for i in 10:
		await process_frame
	return [holder[0], controller]


func _test_game(game_id: StringName) -> void:
	print("# %s: every card is a PlayingCard, and nothing shows text on hover" % game_id)
	var opened: Array = await _open_game(game_id)
	var screen: Control = opened[0]
	if screen is MiddleRaceScreen:   # the race starts with everyone choosing a role; then the hands are dealt
		var race := screen as MiddleRaceScreen
		for attempt in 40:
			if not race._race.drafting:
				break
			for square in race._role_squares.values():
				if is_instance_valid(square) and not square.taken and not square.placeholder:
					square.pressed.emit()
					break
			await process_frame
		for i in 10:
			await process_frame
	var cards: Array[PlayingCard] = []
	var tooltips: Array[String] = []
	_collect(screen, cards, tooltips)
	check(cards.size() >= 2, "%d cards on the screen" % cards.size())
	var shaped := true
	var lifted := true
	var bad := ""
	for card in cards:
		if card.card_height <= 0.0 or not card.lift_enabled:
			continue
		var local_size := Vector2(card.size.x, card.size.y - maxf(card._headroom, 0.0))
		if absf(local_size.x - PlayingCard.width_for(card.card_height)) > 1.0 or absf(local_size.y - card.card_height) > 1.0:
			shaped = false
			bad = "%s is %s for height %.0f" % [card.get_path(), str(local_size), card.card_height]
		if absf(card.lift_height - PlayingCard.lift_for(card.card_height)) > 0.01:
			lifted = false
	check(shaped, "every card has the shared shape %s" % bad)
	check(lifted, "every card pops by the shared amount for its size")
	check(tooltips.is_empty(), "no hover text anywhere %s" % str(tooltips))
	screen.queue_free()
	opened[1].queue_free()
	await process_frame


func _collect(node: Node, cards: Array[PlayingCard], tooltips: Array[String]) -> void:
	if node is PlayingCard:
		cards.append(node)
	if node is Control and (node as Control).tooltip_text != "":
		tooltips.append("%s: %s" % [node.name, (node as Control).tooltip_text])
	for child in node.get_children():
		_collect(child, cards, tooltips)
