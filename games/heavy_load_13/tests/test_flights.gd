extends SceneTree
## The cube animations on the real screen: a placed cube flies from the turn column to its scale before it
## drops, and on a collapse the taken cubes fly to their new owner and turn into penalty points one by one.
##   godot --headless --path . --script games/heavy_load_13/tests/test_flights.gd

var failures := 0
var main: Control


func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)


func click_control(control: Control) -> void:
	var position := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event)
		await process_frame


func _init() -> void:
	run.call_deferred()


## Picks a cube and a chip for every player so the round reaches the placing phase.
func lock_everyone(s: HeavyLoad13Screen) -> void:
	var game := s.game
	while game.phase == HeavyLoad13Game.Phase.PICKING:
		if s.round_overlay.visible:
			s.round_overlay._accept_clicks_after = 0
			await click_control(s.round_overlay)
			continue
		var pick: HeavyLoadPickPanel = s.action_bar.pick_panel
		var cube: Control = null
		for button in pick.cube_buttons:
			if not button.disabled:
				cube = button
				break
		await click_control(cube)
		for kind in HeavyLoad13Game.COIN_KINDS:
			if pick.coin_views[kind][0].enabled:
				await click_control(pick.coin_views[kind][0])
				break
		await click_control(pick.lock_button)


## Plays on (picking, the round summary) until the next placing phase.
func advance_to_placing(s: HeavyLoad13Screen) -> void:
	var game := s.game
	var guard := 0
	while game.phase != HeavyLoad13Game.Phase.PLACING and game.phase != HeavyLoad13Game.Phase.MATCH_OVER and guard < 20:
		guard += 1
		while s.is_animating():
			await process_frame
		if game.phase == HeavyLoad13Game.Phase.PICKING:
			await lock_everyone(s)
		elif game.phase == HeavyLoad13Game.Phase.ROUND_OVER:
			await create_timer(HeavyLoad13Screen.SUMMARY_DELAY + 0.3).timeout
			var summary: RoundSummaryScreen = main.round_summary_screen
			if not summary.is_ready_to_continue():
				await summary.animation_finished
			await click_control(summary)
		await process_frame


func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.screens.transitions_enabled = false
	await process_frame
	main.select_game(GameRegistry.find(&"heavy_load_13"))
	main._start_local_game()
	await process_frame
	await process_frame
	var s: HeavyLoad13Screen = main.game_screen
	var game := s.game
	var heard: Array = []
	main.controller.events_received.connect(func(events: Array) -> void: heard.append(events))

	var placed_checked := false
	var collapse_checked := false
	var steps := 0
	while not collapse_checked and steps < 400 and game.phase != HeavyLoad13Game.Phase.MATCH_OVER:
		steps += 1
		while s.is_animating():
			await process_frame
		if game.phase == HeavyLoad13Game.Phase.PICKING:
			await lock_everyone(s)
			await process_frame
			continue
		if game.phase == HeavyLoad13Game.Phase.ROUND_OVER:
			await create_timer(HeavyLoad13Screen.SUMMARY_DELAY + 0.3).timeout
			var summary: RoundSummaryScreen = main.round_summary_screen
			if not summary.is_ready_to_continue():
				await summary.animation_finished
			await click_control(summary)
			await process_frame
			continue
		if game.phase != HeavyLoad13Game.Phase.PLACING:
			break
		# choose a scale: prefer one that is about to collapse so we get to see it
		var actor := game.current_actor()
		var legal := game.legal_scales(actor)
		if legal.is_empty():
			break
		var color: String = legal[0]
		var coin := game.coin_of(actor)
		var weight := game.card_of(actor)
		var would_collapse := false
		for candidate in legal:
			if game.scale_total(candidate) + weight >= HeavyLoad13Game.LIMIT and not game.scale_models[candidate].is_empty():
				color = candidate
				would_collapse = true
				break
		if coin != HeavyLoad13Game.RAINBOW and not legal.has(color):
			color = legal[0]
		var before_scores: Array = game.scores.duplicate()
		var before_cubes: Array = game.scale_models[color].cubes.duplicate(true)
		var view: HeavyLoadScaleView = s.scale_views[color]
		var start_rect: Rect2 = s.action_bar.turn_cube.get_global_rect()
		var cube_up := s.action_bar.turn_cube.modulate.a > 0.5
		heard.clear()
		await click_control(view)
		if heard.is_empty():
			continue
		var events: Array = heard[0]
		var placed_id := -1
		for event in events:
			if StringName(event["type"]) == HeavyLoad13Game.EV_PLACED:
				placed_id = int(event["cube_id"])
		var collapsed := events.any(func(event) -> bool: return StringName(event["type"]) == HeavyLoad13Game.EV_COLLAPSED)

		if not collapsed and not placed_checked and cube_up:
			placed_checked = true
			print("# a placed cube flies in from the turn column")
			check(s.is_animating(), "the table is locked while the cube is on its way")
			check(view.cube_rect(placed_id).has_area(), "the cube's place on the scale is reserved")
			var hidden_now: bool = view.cubes_box.get_child(view.cubes_box.get_child_count() - 1).modulate.a == 0.0
			check(hidden_now, "...but the cube is not drawn there yet")
			await process_frame
			await process_frame
			check(s._cube_flyers.size() == 1 and s._cube_flyers[0].in_the_air(), "one cube is in the air")
			var flyer: HeavyLoadFlyingLoot = s._cube_flyers[0]
			check(cube_up and start_rect.has_area(), "it set off from the turn column, where the player's cube was")
			await create_timer(Motion.TRAVEL_TIME * 0.5).timeout
			var mid := flyer.get_global_rect().get_center()
			var target := view.landing_rect(placed_id).get_center()
			check(mid.distance_to(target) > 5.0 and mid.distance_to(start_rect.get_center()) > 5.0, "half way through it is between the turn column and the scale")
			await s.cube_animations_finished
			check(not s.is_animating() and s._cube_flyers.is_empty(), "when it has landed everything is free again")
			var last: Control = view.cubes_box.get_child(view.cubes_box.get_child_count() - 1)
			check(last.modulate.a == 1.0, "the cube is visible on the scale")
			check(view.is_inside_tree() and s.scale_views[color].cubes_box.get_child_count() == game.scale_models[color].size(), "the scale shows what the model holds")
		elif collapsed:
			collapse_checked = true
			print("# a collapse: the stack is shown, then the taken cubes fly to the player")
			var seat := int(events[0]["player_id"])
			var taken := before_cubes.size()
			var final_score: int = game.players[seat].score
			check(taken >= 1 and final_score == before_scores[seat] - taken, "the model has already moved on (%d cubes taken)" % taken)
			check(s.is_animating() and s._held_models.has(color), "but the screen holds the stack as it was")
			check(view.cubes_box.get_child_count() == taken + 1, "the stack shows the %d old cubes and the one that tipped it" % taken)
			check(s.panels[seat].score_label.text == str(before_scores[seat]), "the score box still shows the old score")
			# Wait until the taken cubes are in the air.
			var waited := 0.0
			while s._cube_flyers.size() < 1 and waited < 3.0:
				await process_frame
				waited += 0.016
			check(s._cube_flyers.size() >= 1, "taken cubes fly out")
			var lowest := int(before_scores[seat])
			var ticks := 0
			var last_text := s.panels[seat].score_label.text
			var guard := 0
			while s.is_animating() and guard < 3000:
				guard += 1
				await process_frame
				var text := s.panels[seat].score_label.text
				if text != last_text:
					ticks += 1
					last_text = text
			check(ticks == taken, "the score ticked once per cube that arrived (%d of %d)" % [ticks, taken])
			check(s.panels[seat].score_label.text == str(final_score), "...ending on the new score")
			check(s._held_models.is_empty() and s._pending_penalty.get(seat, 0) == 0 and s._cube_flyers.is_empty(), "nothing is held back afterwards")
			check(view.cubes_box.get_child_count() == 1 and view.cubes_box.get_child(0).modulate.a == 1.0, "only the cube that tipped the scale is left, and it is visible")
			var panel_rect: Rect2 = s.panels[seat].badge.icon.get_global_rect()
			check(panel_rect.size.x > 0.0, "the player's portrait is on screen to receive them")
		# otherwise carry on placing
		if not collapse_checked:
			while s.is_animating():
				await process_frame
	check(placed_checked, "a plain placement was observed")
	check(collapse_checked, "a collapse was observed")

	print("# a replaced state cancels everything in flight")
	await advance_to_placing(s)
	if game.phase == HeavyLoad13Game.Phase.PLACING:
		var actor := game.current_actor()
		var color: String = game.legal_scales(actor)[0]
		await click_control(s.scale_views[color])
		check(s.is_animating(), "a cube is flying")
		s._on_state_replaced()
		check(not s.is_animating() and s._cube_flyers.is_empty() and s._held_models.is_empty(), "a resync stops it and clears the holds")
		await create_timer(1.0).timeout
		check(not s.is_animating(), "...and nothing resumes afterwards")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
