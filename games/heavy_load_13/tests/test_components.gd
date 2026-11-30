extends SceneTree
## Heavy 13's models and scene components in isolation:
##   godot --headless --path . --script games/heavy_load_13/tests/test_components.gd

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
	var player := HeavyLoadPlayer.new()
	player.deal(7, {"red": 2, "rainbow": 1})
	check(player.hand.size() == 7 and player.coin_count("red") == 2, "deal gives cards 0-6 and a copy of the purse")
	player.lock(4, "red")
	check(player.locked and player.card() == 4 and player.coin() == "red", "lock records the pick")
	player.reveal({"card": 4, "coin": "red"})
	check(not player.has_card(4) and player.coin_count("red") == 1, "reveal spends the card and the coin")
	var hidden := HeavyLoadPlayer.new()
	hidden.lock(HeavyLoadPlayer.NO_CARD, "")
	check(hidden.locked and hidden.pick.is_empty(), "a copy that may not know the pick stays empty")
	player.penalize(3)
	var copy := HeavyLoadPlayer.from_dict(player.to_dict())
	check(copy.score == -3 and copy.hand == player.hand and copy.coins == player.coins, "a player round-trips through a dictionary")
	var data := player.to_dict()
	data["hand"].clear()
	check(not player.hand.is_empty(), "a snapshot does not alias the hand")
	player.start_round()
	check(not player.locked and player.pick.is_empty() and player.score == -3, "a new round clears the pick, keeps the score")

	print("# scale model")
	var scale := HeavyLoadScale.new("red")
	scale.add({"id": 1, "weight": 5, "owner": 0})
	scale.add({"id": 2, "weight": 6, "owner": 1})
	scale.add({"id": 3, "weight": 2, "owner": 2})
	check(scale.total() == 13 and scale.size() == 3, "total and size")
	var taken := scale.collapse(3)
	check(taken.size() == 2 and scale.size() == 1 and scale.total() == 2, "collapse keeps one cube and returns the rest")
	check(HeavyLoadScale.from_dict(scale.to_dict()).total() == 2, "a scale round-trips")
	scale.clear()
	check(scale.is_empty(), "clear empties it")

	print("# coordinator owns the models")
	var game := HeavyLoad13Game.new()
	game.start_match(TestSettings.of(&"heavy_load_13"), 1)
	check(game.players.size() == game.player_count and game.scale_models.size() == 3, "one player model per seat, one model per scale")
	game.players[0].penalize(2)
	check(game.scores[0] == -2, "the aggregate projections read the models")
	var projection: Array = game.hands
	projection[0].clear()
	check(not game.players[0].hand.is_empty(), "a projection is a copy")

	print("# scene components")
	var cube := (load("res://games/heavy_load_13/scenes/cube_view.tscn") as PackedScene).instantiate() as HeavyLoadCube
	root.add_child(cube)
	cube.show_cube(4, Color.RED)
	check(cube.weight == 4 and cube.tooltip_text == "", "a cube shows what it is given (and no hover text)")
	check(HeavyLoadCube.art(4) != null and HeavyLoadCube.art(HeavyLoadCube.HIDDEN) != null, "the cube art (numbers and the blank cube) loads")
	cube.free()

	var scale_view := (load("res://games/heavy_load_13/scenes/scale_view.tscn") as PackedScene).instantiate() as HeavyLoadScaleView
	root.add_child(scale_view)
	var model := HeavyLoadScale.new("red")
	model.add({"id": 1, "weight": 3, "owner": 0})
	model.add({"id": 2, "weight": 4, "owner": 1})
	scale_view.show_scale(model, 13, false)
	var first_cube: Node = scale_view.cubes_box.get_child(0)
	check(scale_view.cubes_box.get_child_count() == 2 and scale_view.tooltip_text == "", "the scale view draws one cube per cube (and no hover text)")
	model.add({"id": 3, "weight": 1, "owner": 2})
	var heard_scale: Array = []
	scale_view.chosen.connect(func(color: String) -> void: heard_scale.append(color))
	scale_view.size = Vector2(290, 260)
	scale_view.show_scale(model, 13, true)
	check(scale_view.cubes_box.get_child_count() == 3 and scale_view.cubes_box.get_child(0) == first_cube, "cube views are reused between refreshes")
	var c0: Control = scale_view.cubes_box.get_child(0)
	var c1: Control = scale_view.cubes_box.get_child(1)
	var c2: Control = scale_view.cubes_box.get_child(2)
	check(c1.position.x > c0.position.x and is_equal_approx(c1.position.y, c0.position.y) and is_equal_approx(c2.position.x, c0.position.x) and c2.position.y < c0.position.y, "cubes stack in two columns, left then right, then up")
	check(HeavyLoadScaleView.art("red") != null and HeavyLoadScaleView.art("blue") != null and HeavyLoadScaleView.art("green") != null, "the pedestal art for all three colours loads")
	var pedestal_top: float = scale_view.plate_top()
	check(c0.position.y + c0.size.y > pedestal_top and c0.position.y + c0.size.y < pedestal_top + (scale_view.size.y - pedestal_top) * 0.2, "the first cube stands on the pedestal's slab")
	check(scale_view.material != null and scale_view.clickable, "an available scale is clickable and flashes")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	scale_view._gui_input(click)
	check(heard_scale == ["red"], "clicking an available scale reports it")
	scale_view.show_scale(model, 13, false)
	scale_view._gui_input(click)
	check(heard_scale == ["red"] and scale_view.material == null, "an unavailable scale ignores clicks and stops flashing")
	scale_view.show_scale(model, 13, true)
	model.collapse(3)
	scale_view.show_scale(model, 13, false)
	await process_frame
	check(scale_view.cubes_box.get_child_count() == 1, "the scale view drops cubes that left the scale")
	scale_view.free()

	var panel := (load("res://games/heavy_load_13/scenes/player_panel.tscn") as PackedScene).instantiate() as HeavyLoadPlayerPanel
	root.add_child(panel)
	panel.show_player(2, "Player 3", PlayerInfo.icon(2))
	panel.show_status(-4, "Choosing...", HeavyLoadPlayerPanel.NO_CUBE, "", true, false, false)
	check(not panel.coin_view.visible and not panel.cube_view.visible and panel.token_mark.visible and panel.score_label.text == "-4", "an empty cube and coin stay hidden; the token and score show")
	panel.show_status(-4, "Now", 3, "rainbow", false, true, false)
	check(panel.coin_view.visible and panel.coin_view.kind == "rainbow" and panel.cube_view.visible and panel.cube_view.weight == 3 and not panel.token_mark.visible, "a cube and coin passed in are shown")
	panel.show_status(-4, "Locked in", HeavyLoadPlayerPanel.HIDDEN_CUBE, HeavyLoadPlayerPanel.HIDDEN_COIN, false, false, true)
	check(panel.cube_view.visible and panel.cube_view.weight == HeavyLoadCube.HIDDEN and panel.coin_view.visible and panel.coin_view.kind == "hidden", "a locked secret pick is a face-down cube with the black chip beside it")
	check(HeavyLoadCoin.art("hidden") != null, "the black chip has art")
	check(panel.coin_view.size.x > panel.coin_view.size.y, "a chip is a hexagon, wider than tall")
	panel.free()

	var pick := (load("res://games/heavy_load_13/scenes/pick_panel.tscn") as PackedScene).instantiate() as HeavyLoadPickPanel
	root.add_child(pick)
	var heard: Array = []
	pick.card_chosen.connect(func(number: int) -> void: heard.append(number))
	pick.coin_chosen.connect(func(kind: String) -> void: heard.append(kind))
	pick.cube_buttons[3].cube_pressed.emit(3)
	pick.coin_views["blue"][0].pressed.emit()
	check(heard == [3, "blue"], "the pick row emits intent for cubes and chips")
	var holder := HeavyLoadPlayer.new()
	holder.deal(7, {"red": 2, "blue": 0, "green": 2, "rainbow": 1})
	holder.hand.erase(5)
	pick.show_choices(holder, 2, "red")
	check(pick.cube_buttons[5].disabled and not pick.cube_buttons[2].disabled and pick.cube_buttons[2].selected, "spent cubes are disabled, the chosen cube is raised")
	check(not pick.coin_views["blue"][0].enabled and pick.coin_views["red"][0].selected and not pick.lock_button.disabled, "empty chips are disabled; a cube and a chip unlock Lock in")
	pick.show_choices(holder, -1, "red")
	check(pick.lock_button.disabled, "no card, no lock")
	pick.free()

	await _test_cube_buttons_and_chips()
	await _test_cube_button_lift()
	_test_scale_holds()
	_test_rank_badges()

	var bar := (load("res://games/heavy_load_13/scenes/action_bar.tscn") as PackedScene).instantiate() as HeavyLoadActionBar
	root.add_child(bar)
	var bar_heard: Array = []
	bar.card_chosen.connect(func(number: int) -> void: bar_heard.append(number))
	bar.pick_panel.cube_buttons[2].cube_pressed.emit(2)
	check(bar_heard == [2], "the turn panel forwards the pick row's intent")
	bar.free()

	var place := (load("res://games/heavy_load_13/scenes/place_panel.tscn") as PackedScene).instantiate() as HeavyLoadPlacePanel
	root.add_child(place)
	check(place.get_child_count() == 1 and place.get_child(0) == place.pass_button, "the place row is just Pass (scales are clicked directly)")
	place.free()

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


## The cubes are LiftButtons; the chips are a 2 x 3 block (a column per colour) with the rainbow alone at the end.
func _test_cube_buttons_and_chips() -> void:
	print("# pick row: cubes and chips")
	var host := Control.new()
	host.size = Vector2(420, 400)
	root.add_child(host)
	var pick := (load("res://games/heavy_load_13/scenes/pick_panel.tscn") as PackedScene).instantiate() as HeavyLoadPickPanel
	host.add_child(pick)
	pick.size = Vector2(400, 300)
	await process_frame
	await process_frame
	check(pick.cube_buttons.size() == 7 and pick.cube_buttons[0] is LiftButton, "seven cube buttons, each a LiftButton (like the cards and tiles)")
	check(pick.cube_buttons[3].art.weight == 3, "a cube button draws its cube")
	var kinds := HeavyLoad13Game.COIN_KINDS
	var chip_total := 0
	for kind in kinds:
		chip_total += pick.coin_views[kind].size()
	check(pick.coin_views["red"].size() == 2 and pick.coin_views["blue"].size() == 2 and pick.coin_views["green"].size() == 2 and pick.coin_views["rainbow"].size() == 1 and chip_total == 7, "two chips per colour and one rainbow chip: seven chips, no counters")
	check(pick.chip_grid.columns == 3, "the colours are laid out three across")
	var red_top: HeavyLoadCoin = pick.coin_views["red"][0]
	var red_low: HeavyLoadCoin = pick.coin_views["red"][1]
	var blue_top: HeavyLoadCoin = pick.coin_views["blue"][0]
	var green_top: HeavyLoadCoin = pick.coin_views["green"][0]
	var rainbow: HeavyLoadCoin = pick.coin_views["rainbow"][0]
	check(absf(red_top.global_position.x - red_low.global_position.x) < 1.0 and red_low.global_position.y > red_top.global_position.y + 20.0, "a colour's two chips are stacked in one column")
	check(red_top.global_position.x < blue_top.global_position.x and blue_top.global_position.x < green_top.global_position.x and absf(red_top.global_position.y - green_top.global_position.y) < 1.0, "the three colours sit side by side in a row")
	var grid_rect := pick.chip_grid.get_global_rect()
	check(rainbow.global_position.x >= grid_rect.end.x, "the rainbow chip stands alone at the end, beside the block")
	check(absf(rainbow.get_global_rect().get_center().y - grid_rect.get_center().y) < 3.0, "...centred against the block")
	var holder := HeavyLoadPlayer.new()
	holder.deal(7, {"red": 1, "blue": 2, "green": 0, "rainbow": 1})
	pick.show_choices(holder, 4, "blue")
	check(pick.coin_views["red"][0].enabled and not pick.coin_views["red"][1].enabled, "a colour with one chip left keeps its first chip; the second is spent")
	check(not pick.coin_views["green"][0].enabled and not pick.coin_views["green"][1].enabled, "a colour with none left has both chips spent")
	check(pick.coin_views["blue"][0].selected and not pick.coin_views["blue"][1].selected and not pick.coin_views["red"][0].selected, "only the chosen chip wears the highlight")
	var heard: Array = []
	pick.card_chosen.connect(func(number: int) -> void: heard.append(number))
	pick.coin_chosen.connect(func(kind: String) -> void: heard.append(kind))
	pick.coin_views["blue"][1].pressed.emit()
	pick.show_choices(holder, 4, "blue")
	check(heard == ["blue"] and pick.coin_views["blue"][1].selected and not pick.coin_views["blue"][0].selected, "clicking the other chip of the colour moves the highlight to it")
	pick.coin_views["blue"][1].pressed.emit()
	check(heard == ["blue", ""], "clicking the chosen chip again puts it back")
	pick.cube_buttons[4].cube_pressed.emit(4)
	check(heard.back() == -1, "clicking the chosen cube again puts it back")
	host.free()


func _test_cube_button_lift() -> void:
	print("# cube buttons lift like the cards")
	var host := Control.new()
	host.size = Vector2(400, 200)
	root.add_child(host)
	var button := (load("res://games/heavy_load_13/scenes/cube_button.tscn") as PackedScene).instantiate() as HeavyLoadCubeButton
	host.add_child(button)
	button.show_number(5)
	await process_frame
	check(button.custom_minimum_size.y > HeavyLoadCubeButton.CUBE_HEIGHT, "the button leaves head-room above the cube for it to rise into")
	button.set_selected(true)
	await create_timer(0.3).timeout
	check(button.lift > button.lift_height * 0.9 and button.art.scale.x > 1.07, "a chosen cube pops up and grows (%.0f px)" % button.lift)
	button.set_selected(false)
	await create_timer(0.3).timeout
	check(button.lift < 1.0 and button.art.scale.x < 1.01, "...and goes back down")
	button.mouse_entered.emit()
	await create_timer(0.3).timeout
	check(button.lift > 2.0 and button.lift < button.lift_height * 0.8, "hovering raises it a little (%.0f px)" % button.lift)
	button.mouse_exited.emit()
	button.set_spent(true)
	check(button.disabled and button.art.is_dimmed() and button.art.self_modulate.a < 0.5, "a spent cube is disabled and dimmed")
	button.mouse_entered.emit()
	await create_timer(0.3).timeout
	check(button.lift < 1.0, "a spent cube does not rise under the mouse")
	host.free()


## A scale keeps a cube out of sight while it is in the air, and lets it land.
func _test_scale_holds() -> void:
	print("# scale view: cubes in the air")
	var view := (load("res://games/heavy_load_13/scenes/scale_view.tscn") as PackedScene).instantiate() as HeavyLoadScaleView
	var host := Control.new()
	host.size = Vector2(300, 400)
	root.add_child(host)
	host.add_child(view)
	view.size = Vector2(300, 400)
	var model := HeavyLoadScale.new("red")
	model.add({"id": 10, "weight": 4, "owner": 0})
	view.show_scale(model, 13, false)
	view.hold_cube(11)
	model.add({"id": 11, "weight": 3, "owner": 1})
	view.show_scale(model, 13, false)
	var cubes: Array = view.cubes_box.get_children()
	check(cubes.size() == 2 and cubes[1].modulate.a == 0.0 and cubes[0].modulate.a == 1.0, "a held cube is in place but invisible")
	check(view.cube_rect(11).has_area() and not view.cube_rect(99).has_area(), "the scale says where a cube rests (and nothing for one it doesn't have)")
	check(view.landing_rect(11).position.y < view.cube_rect(11).position.y, "it lets go above its place")
	view.land_cube(11)
	check(cubes[1].modulate.a == 1.0 and cubes[1].is_dropping(), "landing makes it visible and drops it")
	view.hold_cube(10)
	check(cubes[0].modulate.a == 0.0, "a cube already there can be held back (a taken cube leaves)")
	view.release_all()
	check(cubes[0].modulate.a == 1.0, "release_all brings everything back")
	host.free()


func _test_rank_badges() -> void:
	print("# rank badges")
	var G := RankBadge.Kind.GOLD
	var S := RankBadge.Kind.SILVER
	var B := RankBadge.Kind.BRONZE
	var X := RankBadge.Kind.SKULL
	var N := RankBadge.Kind.NONE
	check(RankBadge.kinds_for([6, 5, 4, 3, 2, 1, 0]) == [G, S, B, N, N, N, X], "gold, silver, bronze for the top three, nothing in the middle, the skull for last")
	check(RankBadge.texture(G) != null and RankBadge.texture(G) != RankBadge.texture(S) and RankBadge.texture(S) != RankBadge.texture(B) and RankBadge.texture(X) != null, "four different emblems")
	check(RankBadge.is_wreath(G) and RankBadge.is_wreath(B) and not RankBadge.is_wreath(X) and not RankBadge.is_wreath(N), "wreaths and the skull")
	check(RankBadge.kinds_for([2, 1, 0]) == [G, S, X], "with three players, third is last: it gets the skull")
	check(RankBadge.kinds_for([5, 5, 3, 2, 1]) == [G, G, B, N, X], "two tied for first both get gold; the next is third (bronze)")
	check(RankBadge.kinds_for([5, 4, 1, 1, 1]) == [G, S, X, X, X], "everybody tied for last gets the skull")
	check(RankBadge.kinds_for([5, 5, 5, 0]) == [G, G, G, X], "three-way tie for first")
	check(RankBadge.kinds_for([3, 3, 3]) == [N, N, N], "everybody level: no emblems")
	check(RankBadge.kinds_for([5, 5, 0], [2, 1, -1]) == [S, G, X], "equal scores split by recency are not tied (the later penalty ranks lower)")
	check(RankBadge.kinds_for([1, 0]) == [N, N], "with two players nobody is ranked")
