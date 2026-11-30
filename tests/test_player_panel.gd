extends SceneTree
## The shared PlayerPanel: the one look every game's players have.
##   godot --headless --path . --script tests/test_player_panel.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	control._gui_input(event)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var host := Control.new()
	host.size = Vector2(600, 400)
	root.add_child(host)
	var panel := load("res://scenes/core/player_panel.tscn").instantiate() as PlayerPanel
	host.add_child(panel)
	panel.show_player(3, "Player 4", PlayerInfo.icon(3))
	var hand := ColorRect.new()
	hand.custom_minimum_size = Vector2(80, 30)
	panel.add_hand(hand)
	await process_frame
	await process_frame

	print("# layout: name on top, hand tucked under the portrait, no box")
	var name_rect := panel.name_label.get_global_rect()
	var icon_rect := panel.icon.get_global_rect()
	var hand_rect := hand.get_global_rect()
	check(name_rect.end.y <= icon_rect.position.y + 1.0, "the name sits above the portrait")
	check(absf(hand_rect.position.y - (icon_rect.end.y - roundf(icon_rect.size.y * PlayerPanel.HAND_OVERLAP))) < 1.5, "the hand overlaps the portrait's bottom edge (top %.0f, portrait ends %.0f)" % [hand_rect.position.y, icon_rect.end.y])
	check(absf(hand_rect.get_center().x - icon_rect.get_center().x) < 1.5, "the hand is centred under the portrait")
	check(hand.get_index() > panel.badge.get_index() or panel.content.get_index() > panel.badge.get_index(), "the hand draws over the portrait")
	check(not panel.has_theme_stylebox_override("panel") and panel.find_children("*", "PanelContainer", true, false).all(func(n: Node) -> bool: return n == panel.score_chip), "no frame or box (the score chip is the only panel)")
	panel.set_hand_headroom(20.0)
	await process_frame
	check(absf(hand.get_global_rect().position.y + 20.0 - (icon_rect.end.y - roundf(icon_rect.size.y * PlayerPanel.HAND_OVERLAP))) < 1.5, "a hand's lift head-room is tucked away too")
	panel.set_hand_headroom(0.0)

	print("# sizes follow the portrait")
	panel.set_icon_size(82.0)
	check(panel.name_label.get_theme_font_size("font_size") == 13, "82 px portrait: 13 px name")
	panel.set_icon_size(150.0)
	check(panel.name_label.get_theme_font_size("font_size") == 20, "150 px portrait: 20 px name")
	panel.set_icon_size(PlayerPanel.DEFAULT_ICON)

	print("# whose turn it is")
	check(panel.turn_state() == PlayerPanel.TurnState.IDLE and panel.badge.modulate == PlayerPanel.FULL_TINT, "idle: full colour")
	panel.set_active(false, false)
	check(panel.is_faded() and panel.badge.modulate == PlayerPanel.WAITING_TINT, "waiting: the portrait and name fade")
	check(hand.modulate == Color.WHITE and panel.content.modulate == Color.WHITE, "...but the hand stays readable")
	panel.set_active(true, false)
	check(panel.is_active() and panel.badge.modulate == PlayerPanel.FULL_TINT and panel.icon.scale.x > 1.0, "active: full colour, lifted")
	panel.set_idle(false)
	check(panel.icon.scale.x == 1.0 and panel.badge.modulate == PlayerPanel.FULL_TINT, "idle again: normal size, full colour")

	print("# picking a player")
	var picked: Array = []
	panel.chosen.connect(func(seat: int) -> void: picked.append(seat))
	click(panel)
	check(picked.is_empty(), "not clickable until pickable")
	panel.set_active(false, false)
	panel.set_pickable(true)
	await create_timer(PlayerPanel.LIFT_TIME + 0.05).timeout
	check(panel.icon.material != null, "a pickable portrait pulses")
	check(not panel.is_faded() and panel.badge.modulate == PlayerPanel.FULL_TINT, "a pickable player is never faded, even while waiting")
	click(panel)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	panel.icon.gui_input.emit(press)
	check(picked == [3, 3], "clicking the panel or the portrait chooses the player")
	panel.set_pickable(false)
	await create_timer(PlayerPanel.LIFT_TIME + 0.05).timeout
	check(panel.icon.material == null and panel.is_faded(), "not pickable: the pulse stops and the waiting fade returns")
	panel.set_attention(true)
	click(panel)
	check(panel.icon.material != null and picked.size() == 2, "attention pulses without taking clicks")
	panel.set_attention(false)

	print("# score, lines, marks")
	check(not panel.score_chip.visible, "no score chip until there is a score")
	panel.set_score(12)
	check(panel.score_chip.visible and panel.score_label.text == "12" and panel.score_chip.get_parent() == panel.icon, "the score sits on the portrait")
	print("# rank emblem")
	check(panel.rank_badge() == RankBadge.Kind.NONE, "no emblem until one is given")
	panel.set_rank_badge(RankBadge.Kind.GOLD)
	var emblem := panel.icon.get_node("RankEmblem") as RankEmblem
	check(panel.rank_badge() == RankBadge.Kind.GOLD and emblem.visible and emblem.get_parent() == panel.icon, "a wreath over the portrait (it lifts and fades with it)")
	check(emblem.modulate.a < 0.1, "it fades in")
	emblem.finish_fade()
	check(is_equal_approx(emblem.modulate.a, RankBadge.WREATH_ALPHA) and emblem.mouse_filter == Control.MOUSE_FILTER_IGNORE, "then sits faint and still, taking no clicks")
	check(panel.score_chip.z_index > emblem.z_index, "the score draws over it")
	panel.set_rank_badge(RankBadge.Kind.SKULL, false)
	check(panel.rank_badge() == RankBadge.Kind.SKULL and is_equal_approx(emblem.modulate.a, RankBadge.SKULL_ALPHA), "the skull (snapped in, without the fade)")
	panel.set_rank_badge(RankBadge.Kind.NONE)
	check(panel.rank_badge() == RankBadge.Kind.NONE and not emblem.visible, "NONE takes it off")
	check(not panel.lines_box.visible, "no lines until a game asks")
	panel.set_line(0, "bid is in", PlayerPanel.GOOD)
	check(panel.lines_box.visible and panel.line(0).text == "bid is in", "a line under the hand")
	var mark := ColorRect.new()
	panel.add_mark(mark)
	panel.set_portrait_hidden(true)
	check(panel.icon.self_modulate.a == 0.0 and mark.modulate.a == 0.0 and panel.score_chip.modulate.a == 0.0, "hiding the portrait takes its marks and score with it")
	panel.set_portrait_hidden(false)

	print("# movement: every panel glides the same way")
	var free_host := Control.new()
	root.add_child(free_host)
	var mover := load("res://scenes/core/player_panel.tscn").instantiate() as PlayerPanel
	free_host.add_child(mover)
	await process_frame
	mover.position = Vector2(10, 10)
	mover.scale = Vector2(0.5, 0.5)
	var arrived: Array = []
	mover.glide_to(Vector2(200, 50), func() -> void: arrived.append(true))
	check(mover.is_gliding(), "glide_to starts a glide")
	await create_timer(Motion.GLIDE_TIME * 0.5).timeout
	check(mover.position.x > 10.0 and mover.position.x < 200.0, "half way, it is between the two places")
	await create_timer(Motion.GLIDE_TIME * 0.5 + 0.1).timeout
	check(mover.position.is_equal_approx(Vector2(200, 50)) and mover.scale == Vector2.ONE and arrived == [true], "it arrives at normal size, on Motion.GLIDE_TIME")
	mover.glide_from(Vector2(0, 50))
	check(mover.position == Vector2(0, 50) and mover.is_gliding(), "glide_from steps back to the old place and glides home")
	mover.snap_to(Vector2(5, 5))
	check(not mover.is_gliding() and mover.position == Vector2(5, 5), "snap_to cancels the glide")
	check(PlayerPanel.ACTIVE_LIFT == Motion.TURN_LIFT_SCALE and PlayerPanel.LIFT_TIME == Motion.TURN_LIFT_TIME and PlayerPanel.FLASH_HALF_PERIOD == Motion.PULSE_HALF_PERIOD, "turn lift, fade and pulse take their timing from Motion")

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
