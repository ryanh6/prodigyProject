extends SceneTree
## The real Main scene running Middle Race at 10 racers, with real clicks where it matters:
##   godot --headless --path . --script games/middle_race/tests/test_ui.gd

const Race = preload("res://games/middle_race/logic/middle_race_game.gd")
const R = preload("res://games/middle_race/logic/roles.gd")

var failures: int = 0


func _init() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1


func settings_for(count: int) -> GameSettings:
	var settings := GameSettings.create(GameRegistry.find(&"middle_race").settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, count)
	return settings


func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SettingsStore.DEFAULT_PATH))
	root.get_window().size = Vector2i(1280, 720)
	var main: Variant = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.select_game(GameRegistry.find(&"middle_race"))
	main.settings.set_value(SettingsSchema.PLAYERS_KEY, 10)
	main._start_local_game()
	await process_frame
	var screen: Variant = main.game_screen
	screen.movement_duration = 0.03
	screen.reading_pause = 0.03
	screen.ability_intro = 0.03
	check(screen != null and screen._race.player_count == 10, "catalog launches ten-player mode")
	check(screen._role_squares.size() == 13, "every role has a square")
	check(screen._draft_row.get_child_count() == 2 and screen._draft_row.get_child(0).get_child_count() == 6 \
		and screen._draft_row.get_child(1).get_child_count() == 7, "13 squares: 6 on top, 7 below")
	screen._role_squares[R.GRAVITY].pressed.emit()
	check(screen._role_squares[R.GRAVITY].taken and screen._role_squares[R.GRAVITY].disabled, "a drafted role's square is greyed out and disabled")
	check(not screen._role_squares[R.RESET].taken and not screen._role_squares[R.RESET].disabled, "an undrafted role's square stays available")
	for role in range(1, 10):
		screen._role_squares[role].pressed.emit()
	await process_frame
	check(screen._track.visible and screen._roster.get_child_count() == 10, "draft opens track and bottom roster")
	check(screen._race.racers[0].role == R.GRAVITY, "piece click drafts role")
	check(screen._card_views.size() == 4, "Gravity shows four numbered cards")
	check(screen._buttons.get_child_count() == 0, "a card must be selected before playing")
	await process_frame
	await create_timer(0.35).timeout
	var selected := screen._card_views[1] as PlayingCard
	check(screen._panels[R.GRAVITY].promoted and screen._panels[R.GRAVITY].badge.icon.custom_minimum_size.x > 90, "turn panel grows to a larger portrait")
	check(screen._panels[R.GRAVITY].is_ancestor_of(screen._panels[R.GRAVITY].hand), "promoted panel carries its hand")
	check(screen._panels[R.RESET].badge.modulate == PlayerBadge.INACTIVE_TINT, "inactive portraits are faded")
	var mouse := InputEventMouseMotion.new()
	mouse.position = selected.get_global_rect().get_center()
	mouse.global_position = mouse.position
	root.push_input(mouse)
	await create_timer(0.2).timeout
	check(selected.lift > 1.0 and selected.lift < LiftButton.LIFT, "hover uses shared partial lift")
	var click := InputEventMouseButton.new()
	click.position = mouse.position
	click.global_position = click.position
	click.button_mask = MOUSE_BUTTON_MASK_LEFT
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	root.push_input(click)
	await process_frame
	click = click.duplicate()
	click.pressed = false
	click.button_mask = 0
	root.push_input(click)
	await create_timer(0.2).timeout
	check(selected.selected and selected.outline.visible and selected.lift > selected.lift_height * 0.9, "click selects, raises and outlines the card")
	check(screen._buttons.get_child_count() == 1, "selected card offers its legal forward move") 
	await process_frame
	await process_frame
	check(screen._roster.get_global_rect().end.y <= screen._page.get_global_rect().end.y + 1, "cards and bottom portraits fit the landscape page")

	check(screen._roster.get_global_rect().position.y >= screen._track.get_global_rect().end.y, "hands sit below the track")
	check(not (screen._page is ScrollContainer), "the page never scrolls")
	check(screen._layout.size.y <= screen._page.size.y - screen.ROSTER_RESERVE - screen.PAGE_GAP + 1, "header, track and turn area fit above the roster")
	check(absf(screen._roster.get_global_rect().end.y - screen._page.get_global_rect().end.y) < 1.0, "roster is pinned to the bottom of the page")
	screen.size = Vector2(720, 1280)
	await process_frame
	check(screen._page.size.x <= 720, "portrait track fits the frame")
	await process_frame
	var roster_rect: Rect2 = screen._roster.get_global_rect()
	var track_rect: Rect2 = screen._track.get_global_rect()
	screen._buttons.get_child(0).pressed.emit()
	check(screen._busy, "input is locked while movement plays")
	await wait_for_playback(screen)
	check(screen._race.racers[0].position == 1 and screen._race.action_player() == R.ONE, "card play immediately gives One the reaction")
	check(screen._buttons.get_child_count() == 2, "One can move forward or skip at Start")
	check(screen._stage_slots.has(R.GRAVITY) and screen._queue_panels.has(R.ONE), "turn owner stays left while One reacts on the right")
	check(screen._queue_panels[R.ONE] != screen._panels[R.ONE] and not screen._panels[R.ONE].promoted, "queued One is a copy; the real panel stays in the roster")
	check(screen._queue_panels[R.ONE].badge.icon.custom_minimum_size == screen._panels[R.GRAVITY].badge.icon.custom_minimum_size, "queue portraits match the turn portrait size")
	check(screen._panels[R.RESET].cards.size() == 4, "each player has their own visible hand")
	screen._race._queue(screen._race.Reaction.Kind.MIRROR, R.MIRROR, [R.MIRROR], 1)
	screen._controller.logic.from_dict(screen._race.to_dict())
	screen._refresh()
	await process_frame
	check(screen._queue_panels.has(R.ONE) and screen._queue_panels.has(R.MIRROR), "multiple ability owners appear in queue order")
	# Only Mirror is new on this redraw: it rises and fades in, One (already queued) stays put.
	var one_box: Control = screen._queue_panels[R.ONE].get_parent()
	var mirror_box: Control = screen._queue_panels[R.MIRROR].get_parent()
	check(mirror_box.modulate.a < 1.0 and mirror_box.position.y > 0.0, "a newly queued player starts lowered and transparent")
	check(one_box.modulate.a == 1.0 and one_box.position.y == 0.0, "a player already in the queue does not replay the entrance")
	# A redraw in the middle of the entrance must not cut it short.
	screen._refresh()
	mirror_box = screen._queue_panels[R.MIRROR].get_parent()
	check(mirror_box.modulate.a < 1.0 and mirror_box.position.y > 0.0, "a redraw mid-entrance keeps the entrance going")
	await create_timer(screen.QUEUE_RISE_TIME + 0.2).timeout
	check(is_equal_approx(mirror_box.modulate.a, 1.0) and is_zero_approx(mirror_box.position.y), "queued player finishes fully visible in place")
	check(screen._roster.get_global_rect() == roster_rect and screen._track.get_global_rect() == track_rect, "queued abilities do not move the roster or the track")
	var mirror_x_before: float = screen._queue_panels[R.MIRROR].get_parent().global_position.x
	screen._buttons.get_child(1).pressed.emit()
	await process_frame
	await process_frame
	# Mirror moves up to One's old place: it starts where it was and slides, rather than jumping.
	var mirror_box_now: Control = screen._queue_panels[R.MIRROR].get_parent()
	check(mirror_box_now.position.x > 1.0, "an entry moving up the queue starts drawn at its old place")
	check(mirror_box_now.global_position.x <= mirror_x_before + 1.0, "the sliding entry never jumps ahead of where it was")
	await create_timer(screen.QUEUE_SLIDE_TIME + 0.2).timeout
	check(is_zero_approx(mirror_box_now.position.x), "the entry finishes in its new place")
	check(not screen._queue_panels.has(R.ONE), "resolved ability leaves the queue")
	check(screen._stage_slots.has(R.GRAVITY) and screen._queue_panels.has(R.MIRROR), "turn owner remains while the next ability resolves")
	check(not screen._panels[R.ONE].promoted and screen._panels[R.ONE].badge.icon.modulate.a == 1.0, "resolved portrait returns to its roster slot")
	screen._buttons.get_child(0).pressed.emit()
	await create_timer(0.3).timeout
	check(screen._stage_slots.has(R.RESET), "next turn promotes the next owner")

	screen._race._queue(screen._race.Reaction.Kind.DELETE, R.DELETE, [R.DELETE])
	screen._race.silences[R.SILENCE] = R.JUMP
	screen._controller.logic.from_dict(screen._race.to_dict())
	screen._refresh()
	await process_frame
	check(screen._pick_commands.has(R.JUMP) and screen._panels[R.JUMP].pickable, "a selectable target flashes in its panel")
	check(not screen._panels[R.DELETE].pickable and screen._pick_commands.size() == screen._panels.size() - 1, "every other player is pickable, the chooser is not")
	check(screen._panels[R.JUMP].badge.icon.material != null and screen._panels[R.JUMP].badge.icon.mouse_filter == Control.MOUSE_FILTER_STOP, "a pickable portrait flashes and accepts clicks")
	screen._panels[R.JUMP].player_chosen.emit(R.JUMP)
	await create_timer(0.3).timeout
	check(screen._race.pending_reaction_name() == "keep" and not screen._target_panels.has(R.JUMP) and not screen._panels[R.JUMP].promoted, "Delete's target is not copied beside Delete; its hand stays in the roster")
	check(screen._panels[R.JUMP].mute_mark.visible, "silenced player displays the mute marker")
	# Every player's role token stands beside their portrait, pedestal corner on portrait corner.
	for seat in screen._panels:
		var panel: MiddleRacePlayerPanel = screen._panels[seat]
		var token := panel.role_token
		var pedestal := token.position + token.size * Vector2(MiddleRacePlayerPanel.TOKEN_PEDESTAL_RIGHT, MiddleRacePlayerPanel.TOKEN_PEDESTAL_BOTTOM)
		check(token.visible and token.texture == screen._tokens[screen._race.racers[seat].role], "seat %d shows its role token" % seat)
		check(pedestal.is_equal_approx(Vector2.ONE * panel.icon_size), "seat %d token pedestal's bottom-right is on the portrait's bottom-right" % seat)
	check(screen._card_views == screen._panels[R.JUMP].cards, "Delete chooses from the target hand")
	check(screen._roster.get_global_rect() == roster_rect and screen._track.get_global_rect() == track_rect, "ability targets do not move the roster or the track")
	var keep_number: int = screen._panels[R.JUMP].cards.keys()[0]
	check(not screen._panels[R.JUMP].cards[keep_number].disabled and screen._panels[R.JUMP].badge.icon.material != null, "the target's roster cards are clickable and its portrait flashes")
	screen._panels[R.JUMP].cards[keep_number].pressed.emit()
	check(screen._selected_card == keep_number and screen._panels[R.JUMP].cards[keep_number].selected, "choosing in the roster selects the card")
	# The turn owner's own ability: a copy goes in the queue, the real panel stays in the turn slot.
	var owner_seat: int = screen._race.turn_player
	screen._race.reactions.clear()
	screen._race._queue(screen._race.Reaction.Kind.DELETE, owner_seat, [owner_seat])
	screen._controller.logic.from_dict(screen._race.to_dict())
	screen._refresh()
	await process_frame
	await process_frame
	check(screen._stage_slots.has(owner_seat) and screen._panels[owner_seat].promoted, "turn owner keeps their real panel in the turn slot")
	check(screen._queue_panels.has(owner_seat) and screen._queue_panels[owner_seat] != screen._panels[owner_seat], "turn owner's own ability adds a copy to the queue")
	check(screen._queue_panels[owner_seat].hand.cards.keys() == screen._panels[owner_seat].hand.cards.keys(), "queue copy mirrors the real hand")
	check(not screen._queue_panels[owner_seat].hand.is_visible_in_tree() and screen._panels[owner_seat].hand.is_visible_in_tree(), "queue entries hide the player's cards; the real panel keeps them")
	# Exercise the real playback queue against an automatic Union interaction.
	var animation_race := Race.new()
	animation_race.start_match(settings_for(10), 7)
	for role in 10:
		animation_race.execute({"type": "draft", "role": role})
	animation_race.skippable_roles.erase(R.UNION)   # skipping off: Union pulls automatically
	animation_race.racers[R.UNION].position = 2
	screen._controller.logic.from_dict(animation_race.to_dict())
	screen._replace_state()
	screen.movement_duration = 0.06
	screen.reading_pause = 0.12
	screen.ability_intro = 0.03
	screen._controller.submit({"type": "move", "card": 3, "direction": 1})
	check(screen._busy and screen._race.racers[R.GRAVITY].position == 3, "presentation holds the default move before Union")
	var deadline := Time.get_ticks_msec() + 2000
	while screen._presentation_actor != R.UNION and Time.get_ticks_msec() < deadline:
		await process_frame
	check(screen._presentation_actor == R.UNION and screen._queue_panels.has(R.UNION), "automatic Union is queued in its own playback phase")
	check(screen._race.racers[R.GRAVITY].position == 2, "Union playback uses its own destination")
	await wait_for_playback(screen)
	check(screen._race.to_dict() == screen._controller.logic.to_dict(), "playback ends at the authoritative state")
	# A replacement snapshot cancels the old presentation rather than letting
	# its delayed coroutine overwrite the repaired state.
	screen._controller.submit({"type": "move", "card": 2, "direction": 1})
	check(screen._busy, "another movement starts playback")
	screen._replace_state()
	await create_timer(0.3).timeout
	check(not screen._busy and screen._race.to_dict() == screen._controller.logic.to_dict(), "snapshot replacement cancels pending animation safely")
	# Silence's ability is queued from the start of their turn, with the target beside it.
	var silence_race := Race.new()
	silence_race.start_match(settings_for(10), 7)
	for role in 10:
		silence_race.execute({"type": "draft", "role": role})
	silence_race.turn_player = R.SILENCE
	screen._controller.logic.from_dict(silence_race.to_dict())
	screen._replace_state()
	await process_frame
	await process_frame
	check(screen._stage_slots.has(R.SILENCE) and screen._queue_panels.has(R.SILENCE) and screen._queue_panels[R.SILENCE] != screen._panels[R.SILENCE], "Silence is in the ability queue at the start of their turn")
	check(screen._target_panels.is_empty() and screen._pick_commands.size() == 9 and screen._panels[R.ONE].pickable and not screen._panels[R.SILENCE].pickable, "Silence's possible targets flash in the roster instead of being previewed")
	screen._controller.submit({"type": "silence", "target": R.ONE})
	await wait_for_playback(screen)
	check(screen._race.is_silenced(R.ONE) and screen._race.turn_player == R.SILENCE and not screen._queue_panels.has(R.SILENCE), "Silence leaves the queue once the ability is used")
	# Offer: pick a card from your own hand, then the racer who gets it.
	var offer_race := Race.new()
	offer_race.start_match(settings_for(10), 7)
	var offer_roles := [0, 1, 2, 3, 4, 5, 6, 7, 11, 12]
	for role in offer_roles:
		offer_race.execute({"type": "draft", "role": role})
	var offer_seat := 8
	var copy_seat := 9
	offer_race._queue(offer_race.Reaction.Kind.OFFER, offer_seat, [])
	screen._controller.logic.from_dict(offer_race.to_dict())
	screen._replace_state()
	await process_frame
	await process_frame
	check(screen._race.pending_reaction_name() == "offer" and screen._hand_selectable and screen._hand_owner == offer_seat, "Offer chooses from their own hand")
	check(screen._pick_commands.is_empty(), "no racer can be picked before a card is chosen")
	screen._panels[offer_seat].cards[2].pressed.emit()
	check(screen._pick_commands.size() == 9 and screen._panels[0].pickable and not screen._panels[offer_seat].pickable, "choosing a card lights up the nine other racers")
	screen._panels[0].player_chosen.emit(0)
	await wait_for_playback(screen)
	check(screen._controller.logic.racers[0].cards == [1, 2, 2, 3, 4] and screen._controller.logic.racers[offer_seat].cards == [1, 3, 4], "the chosen racer receives the chosen card")
	check(screen._panels[0].hand.all_cards.size() == 5 and screen._panels[0].cards.size() == 4, "a duplicated number is drawn as two cards")
	screen._panels[0].hand.set_selected_number(2)
	check(screen._panels[0].hand.all_cards.filter(func(c: PlayingCard) -> bool: return c.selected).size() == 2, "selecting a number raises both copies")
	# Copy: the ability they are using is shown on their portrait.
	var copy_race := Race.new()
	copy_race.start_match(settings_for(10), 7)
	for role in offer_roles:
		copy_race.execute({"type": "draft", "role": role})
	copy_race.racers[copy_seat].copied = R.JUMP
	screen._controller.logic.from_dict(copy_race.to_dict())
	screen._replace_state()
	await process_frame
	check(screen._panels[copy_seat].copy_mark.visible and screen._panels[copy_seat].copy_mark.texture == screen._tokens[R.JUMP], "Copy shows the token of the ability they are copying")
	check(not screen._panels[0].copy_mark.visible and not screen._panels[offer_seat].copy_mark.visible, "nobody else shows a copied ability")
	check(screen._panels[copy_seat].role_token.texture == screen._tokens[R.COPY], "Copy keeps their own role token")
	copy_race.racers[copy_seat].copied = -1
	copy_race._queue(copy_race.Reaction.Kind.COPY, copy_seat, [])
	screen._controller.logic.from_dict(copy_race.to_dict())
	screen._replace_state()
	await process_frame
	check(screen._pick_commands.size() == 9 and screen._panels[0].pickable and not screen._panels[copy_seat].copy_mark.visible, "Copy picks among the nine other racers")
	screen._panels[R.PUSH].player_chosen.emit(R.PUSH)
	await wait_for_playback(screen)
	check(screen._controller.logic.racers[copy_seat].copied == R.PUSH and screen._panels[copy_seat].copy_mark.texture == screen._tokens[R.PUSH], "the picked ability appears on Copy's portrait")

	# Push: every racer still to be pushed waits in a line behind the one being pushed.
	var push_race := Race.new()
	push_race.start_match(settings_for(10), 7)
	for role in offer_roles:
		push_race.execute({"type": "draft", "role": role})
	for seat in [0, 1, 3, R.PUSH]:
		push_race.racers[seat].position = 5
	push_race._queue(push_race.Reaction.Kind.PUSH, R.PUSH, [R.PUSH])
	var push_reaction: MiddleRaceReaction = push_race.reactions[0]
	push_reaction.victims.assign(push_race._at(5, R.PUSH))
	push_reaction.target = push_reaction.victims[0]
	var push_line: Array[int] = push_reaction.victims.duplicate()
	screen._controller.logic.from_dict(push_race.to_dict())
	screen._replace_state()
	await process_frame
	await process_frame
	var line_ok := push_line.size() == 3
	for victim in push_line:
		line_ok = line_ok and screen._target_panels.has(victim)
	check(line_ok, "every racer Push still has to push is shown in the queue")
	var push_entries: Array[Control] = []
	for victim in push_line:
		push_entries.append(screen._target_panels[victim].get_parent().get_parent())
	check(push_entries[0].get_parent().name == "PushLine" and push_entries[1].get_parent() == push_entries[0].get_parent(), "the push line is one row")
	var step: float = push_entries[1].global_position.x - push_entries[0].global_position.x
	check(step > 0.0 and absf(step - MiddleRacePlayerPanel.TARGET_ICON * (1.0 - screen.QUEUE_OVERLAP)) < 4.0, "each waiting racer sits half behind the one ahead")
	check(push_entries[0].z_index > push_entries[1].z_index and push_entries[1].z_index > push_entries[2].z_index, "earlier in the push line is drawn in front")
	check(screen._target_panels[push_line[0]].get_parent().get_child(-1).text == "Target" and screen._target_panels[push_line[1]].get_parent().get_child(-1).text == "", "only the racer being pushed is captioned")
	screen._send({"type": "react", "direction": 1})
	await wait_for_playback(screen)
	check(not screen._target_panels.has(push_line[0]) and screen._target_panels.has(push_line[1]) and screen._target_panels.has(push_line[2]), "a pushed racer leaves the line and the others move up")

	# Pause: the dim layer must be above everything the screens draw with a z_index.
	check(main.pause_screen.z_index == RenderingServer.CANVAS_ITEM_Z_MAX, "the pause overlay is drawn above every queue entry")
	# Fade: queue nodes share one fade material that ends at the board's right edge.
	var fade_edge: float = screen._track.get_global_rect().end.x
	check(screen._queue_fade != null and screen.get_node("Page/Layout/Stage/QueueScroll").material == screen._queue_fade and screen._queue.use_parent_material and push_entries[0].use_parent_material, "the queue fades through one shared material")
	check(is_equal_approx(screen._queue_fade.get_shader_parameter("fade_end"), fade_edge - screen.QUEUE_FADE_INSET + screen.QUEUE_FADE_WIDTH), "the fade finishes just past the board's right edge")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func wait_for_playback(screen: Control) -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while screen.get("_busy") and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not screen.get("_busy"), "presentation completes")
