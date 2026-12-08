extends SceneTree
## GameTile, GameBlock (+ GameBlockButton) and GameChip: the bases every game's tiles, blocks and chips are made from,
## as PlayingCard is for cards. Pins down their shared shape, hover, selection, flip, travel and timings, and that
## every game's tile, block and chip class is one of them.
##   godot --headless --path . --script tests/test_game_pieces.gd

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
	await _test_tile()
	await _test_tile_flip_and_travel()
	await _test_block()
	await _test_block_button()
	await _test_chip()
	_test_games_use_the_bases()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _host() -> Control:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	return host


func _test_tile() -> void:
	print("# tiles: one shape, one pop, one way to say 'selected'")
	var host := _host()
	var tile := GameTile.new()
	host.add_child(tile)
	tile.aspect = 0.8
	tile.set_tile_height(100.0)
	tile.show_face(null, "5")
	await process_frame
	check(tile.tile_global_rect().size == Vector2(80, 100) and GameTile.size_for(100.0, 0.8) == Vector2(80, 100), "a tile is `aspect` wide for its height")
	check(tile.custom_minimum_size.y == 100.0 + GameTile.headroom_for_height(100.0), "it keeps head-room above itself to rise into")
	check(tile.caption_label.visible and tile.caption_label.text == "5", "a face with no art is a plain tile showing its caption")
	check(tile.clickable() and tile.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "a live tile shows the hand cursor")
	tile._set_hovered(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(absf(tile.lift - tile.lift_height * LiftButton.HOVER_FRACTION) < 1.0, "hovering pops it up a little (%.0f px)" % tile.lift)
	tile.set_selected(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(tile.lift > tile.lift_height * 0.9 and tile.art.scale.y > 1.07, "selecting raises it all the way and it grows")
	check(not tile.outline.visible, "by default a selected tile says so by rising, without an outline")
	tile.outline_when_selected = true
	check(tile.outline.visible and (tile.outline.get_theme_stylebox("panel") as StyleBoxFlat).border_color == GameTile.SELECTED_COLOR, "...or with the cards' gold outline when the game asks for it")
	tile.set_selected(false)
	tile._set_hovered(false)
	await wait(Motion.LIFT_TIME + 0.1)
	check(tile.lift < 0.5 and not tile.outline.visible, "deselected and left, it settles back")
	check(not tile._has_point(Vector2(5, GameTile.headroom_for_height(100.0) * 0.5)) and tile._has_point(Vector2(5, GameTile.headroom_for_height(100.0) + 5.0)), "the mouse counts over the tile, never its head-room")
	tile.disabled = true
	tile._set_hovered(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(tile.lift < 0.5 and tile.mouse_filter == Control.MOUSE_FILTER_PASS, "a tile that can't be clicked stays down and lets clicks through")
	tile._set_hovered(false)
	tile.show_hidden(null, Color.BLACK)
	check(tile.side == GameTile.TileSide.HIDDEN and not tile.caption_label.visible and tile.hidden_colour == Color.BLACK, "a hidden tile shows only its colour")
	tile.set_dimmed(true)
	check(tile.is_dimmed() and tile.art.modulate == GameTile.DIMMED, "a dimmed tile is greyed")
	tile.set_dimmed(false)
	tile.set_pickable(true)
	check(not tile.disabled and tile.picture.material != null, "a pickable tile is clickable and pulses")
	tile.set_pickable(false)
	check(tile.disabled and tile.picture.material == null, "...and stops when it is not")
	tile.show_empty()
	check(tile.is_empty() and not tile.clickable(), "an empty place takes no clicks")
	var fitted := GameTile.fit_rect(Rect2(0, 0, 200, 100), 0.5)
	check(fitted.size == Vector2(50, 100) and is_equal_approx(fitted.get_center().x, 100.0), "fit_rect lays a tile in a slot, centred")
	host.queue_free()


func _test_tile_flip_and_travel() -> void:
	print("# tiles: one flip, one way to travel")
	var host := _host()
	var tile := GameTile.new()
	host.add_child(tile)
	tile.set_tile_height(80.0)
	tile.position = Vector2(30, 30)
	tile.show_face(null, "3")
	await process_frame
	var t0 := Time.get_ticks_msec()
	tile.flip_to_hidden(null, Color.WHITE)
	await wait(Motion.TILE_FLIP_TIME * 0.25)
	check(tile.flip_squash < 0.9 and tile.is_face_up(), "a tile squashes toward its edge before it turns")
	await wait(Motion.TILE_FLIP_TIME * 0.5)
	check(tile.side == GameTile.TileSide.HIDDEN, "...and shows its new side at the edge")
	await wait(Motion.TILE_FLIP_TIME * 0.5)
	check(tile.flip_squash == 1.0 and (Time.get_ticks_msec() - t0) / 1000.0 < Motion.TILE_FLIP_TIME + 0.2, "a flip takes Motion.TILE_FLIP_TIME")
	var ghost := tile.make_ghost(host)
	check(ghost.side == tile.side and ghost.mouse_filter == Control.MOUSE_FILTER_IGNORE and not ghost.lift_enabled, "a flying copy looks like the tile, ignores the mouse and never rises")
	check(ghost.get_global_rect().is_equal_approx(tile.tile_global_rect()), "...and starts exactly on the tile")
	var target := Rect2(500, 300, 40, 50)
	var flight := GameTile.fly_ghosts(host, [[ghost, target]])
	await wait(Motion.TILE_MOVE_TIME * 0.5)
	check(ghost.get_global_rect().position.distance_to(target.position) > 20.0, "it crosses the table")
	await flight.finished
	await process_frame
	check(not is_instance_valid(ghost), "it lands in Motion.TILE_MOVE_TIME and is freed")
	host.queue_free()


func _test_block() -> void:
	print("# blocks: one shape, one drop, one flip")
	var host := _host()
	var block := GameBlock.new()
	host.add_child(block)
	block.aspect = 0.5
	block.size = GameBlock.size_for(60.0, block.aspect)
	block.show_block(4, Color.RED)
	await process_frame
	check(block.size == Vector2(30, 60) and block.value == 4 and block.tint == Color.RED, "a block is `aspect` wide for its height and shows its value and owner")
	check(block.focus_mode == Control.FOCUS_NONE and block.tooltip_text == "", "no focus ring, no hover text")
	block.put_down()
	check(block.is_dropping() and block._lift > 0.0, "put down, it starts above its place")
	await wait(Motion.BLOCK_DROP_TIME + 0.1)
	check(not block.is_dropping() and block._lift == 0.0 and block.modulate.a == 1.0, "...and lands in Motion.BLOCK_DROP_TIME")
	check(GameBlock.DROP_TIME == Motion.BLOCK_DROP_TIME and HeavyLoadCube.DROP_TIME == Motion.BLOCK_DROP_TIME, "every block drops on Motion's timing")
	block.show_block(GameBlock.HIDDEN)
	block.flip_to(6)
	await wait(Motion.BLOCK_FLIP_TIME * 0.25)
	check(block.flip_squash < 0.9 and block.is_hidden(), "a hidden block squashes to its edge before it shows its value")
	await wait(Motion.BLOCK_FLIP_TIME + 0.1)
	check(block.value == 6 and block.flip_squash == 1.0, "...and opens showing it")
	block.set_dimmed(true)
	block.modulate.a = 0.0
	block.set_dimmed(false)
	check(block.modulate.a == 0.0 and block.self_modulate == Color.WHITE, "dimming doesn't fight a screen hiding the block")
	block.set_pickable(true)
	check(block.material != null, "a pickable block pulses")
	block.set_pickable(false)
	check(block.material == null, "...and stops")
	block.modulate.a = 1.0
	var ghost := block.make_ghost(host)
	check(ghost.value == block.value and ghost.get_global_rect().is_equal_approx(block.get_global_rect()), "a flying copy starts on the block, showing the same")
	await GameBlock.fly_ghosts(host, [[ghost, Rect2(400, 200, 30, 60)]]).finished
	await process_frame
	check(not is_instance_valid(ghost), "...lands and is freed")
	host.queue_free()


func _test_block_button() -> void:
	print("# block buttons rise like cards and tiles")
	var host := _host()
	var button := GameBlockButton.new()
	host.add_child(button)
	button.show_value(2)
	await process_frame
	check(button.value == 2 and button is LiftButton and button.block_height == GameBlockButton.DEFAULT_HEIGHT, "a block button shows its block at the default height")
	check(button.custom_minimum_size.y > button.block_height, "it leaves head-room for the rise")
	var heard: Array = []
	button.block_pressed.connect(func(v: int) -> void: heard.append(v))
	button.pressed.emit()
	check(heard == [2], "a click reports which block (intent only)")
	button.set_selected(true)
	await wait(Motion.LIFT_TIME + 0.1)
	check(button.lift > button.lift_height * 0.9 and button.art.scale.x > 1.07, "chosen, it pops up and grows")
	button.set_spent(true)
	check(button.disabled and button.is_spent() and not button.selected, "a spent block is disabled, dimmed and put down")
	host.queue_free()


func _test_chip() -> void:
	print("# chips: one shape, one swell, one outline")
	var host := _host()
	var chip := GameChip.new()
	host.add_child(chip)
	chip.aspect = 1.5
	chip.chip_height = 40.0
	chip.size = chip.custom_minimum_size
	chip.kind = "gold"
	await process_frame
	check(chip.custom_minimum_size == Vector2(60, 40), "a chip is `aspect` wide for its height")
	check(chip.mouse_filter == Control.MOUSE_FILTER_IGNORE, "a chip ignores the mouse until it is clickable")
	chip.mouse_entered.emit()
	await wait(Motion.CHIP_HOVER_TIME + 0.1)
	check(chip.scale.x < 1.01, "a chip that can't be clicked doesn't swell")
	chip.clickable = true
	chip.mouse_entered.emit()
	await wait(Motion.CHIP_HOVER_TIME + 0.1)
	check(absf(chip.scale.x - Motion.CHIP_HOVER_SCALE) < 0.01 and chip.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "a clickable chip swells by Motion.CHIP_HOVER_SCALE, with the hand cursor")
	chip.enabled = false
	await wait(Motion.CHIP_HOVER_TIME + 0.1)
	check(chip.scale.x < 1.01, "a spent chip settles back")
	var heard: Array = []
	chip.pressed.connect(func() -> void: heard.append(true))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	chip._gui_input(click)
	check(heard.is_empty(), "...and ignores clicks")
	chip.enabled = true
	chip._gui_input(click)
	check(heard.size() == 1, "an enabled clickable chip reports a click")
	var ring := chip._outline_points(chip._chip_rect(), 1.5)
	check(ring.size() > 8 and ring[0].is_equal_approx(ring[ring.size() - 1]), "its outline is a closed shape (a circle by default)")
	var hex := HeavyLoadCoin.new()
	check(hex._outline_points(Rect2(0, 0, 24, 20)).size() == 7, "a game gives its chip its own shape (Heavy 13's hexagon)")
	hex.free()
	chip.kind = GameChip.HIDDEN
	chip.flip_to("gold")
	await wait(Motion.CHIP_FLIP_TIME * 0.25)
	check(chip.flip_squash < 0.9 and chip.is_hidden(), "a hidden chip squashes to its edge before it is revealed")
	await wait(Motion.CHIP_FLIP_TIME + 0.1)
	check(chip.kind == "gold" and chip.flip_squash == 1.0, "...and opens showing its kind")
	chip.set_pickable(true)
	check(chip.clickable and chip.material != null, "a pickable chip is clickable and pulses")
	chip.set_pickable(false)
	check(not chip.clickable and chip.material == null, "...and stops")
	var ghost := chip.make_ghost(host)
	check(ghost.kind == chip.kind and ghost.mouse_filter == Control.MOUSE_FILTER_IGNORE, "a flying copy shows the same chip and ignores the mouse")
	await GameChip.fly_ghosts(host, [[ghost, Rect2(300, 300, 60, 40)]]).finished
	await process_frame
	check(not is_instance_valid(ghost), "...lands and is freed")
	host.queue_free()


func _test_games_use_the_bases() -> void:
	print("# every game's tiles, blocks and chips are made from the bases")
	var tile: Node = load("res://games/black_and_white/scenes/tile_view.tscn").instantiate()
	check(tile is GameTile and tile.aspect == TileArt.ASPECT, "Black and White's tile is a GameTile, at its art's shape")
	tile.free()
	var cube: Node = load("res://games/heavy_load_13/scenes/cube_view.tscn").instantiate()
	check(cube is GameBlock and cube.aspect == HeavyLoadCube.ASPECT, "Heavy 13's cube is a GameBlock, at its art's shape")
	cube.free()
	var cube_button: Node = load("res://games/heavy_load_13/scenes/cube_button.tscn").instantiate()
	check(cube_button is GameBlockButton and cube_button.art is HeavyLoadCube, "Heavy 13's cube button is a GameBlockButton carrying its cube")
	cube_button.free()
	var brick: Node = load("res://games/equation_tower/scenes/block_view.tscn").instantiate()
	check(brick is GameBlock and brick.aspect == EquationBlock.ASPECT, "Equation Tower's block is a GameBlock, long and flat")
	brick.free()
	var coin: Node = load("res://games/heavy_load_13/scenes/coin_view.tscn").instantiate()
	check(coin is GameChip and coin.aspect == HeavyLoadCoin.ASPECT, "Heavy 13's chip is a GameChip, at its art's shape")
	coin.free()
	var ring: Node = load("res://games/otrio/scenes/ring_view.tscn").instantiate()
	check(ring is GameChip and ring.aspect == OtrioRing.ASPECT, "Otrio's ring is a GameChip (drawn, round)")
	var ring_ghost: GameChip = (ring as OtrioRing).make_ghost(root)
	check(ring_ghost is OtrioRing and ring_ghost.kind == ring.kind, "...and a flying Otrio ring is the same ring")
	ring_ghost.free()
	ring.free()
	var carried: Array = []
	for part in ["cube", "coin"]:
		var loot := HeavyLoadFlyingLoot.new()
		if part == "cube":
			loot.show_cube(3)
		else:
			loot.show_coin("red")
		carried.append(loot._piece is GameBlock if part == "cube" else loot._piece is GameChip)
		loot.free()
	check(carried == [true, true], "what flies across Heavy 13's table is the same block and chip")
