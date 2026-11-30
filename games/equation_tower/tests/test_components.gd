extends SceneTree
## Equation Tower's scene components in isolation:
##   godot --headless --path . --script games/equation_tower/tests/test_components.gd

var failures: int = 0
const NUMS := [2, 3, 5, 7]


func _init() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition


func click_at(control: Control, local_point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = local_point
	control._gui_input(event)


func labels(ids: Array) -> Array:
	return ids.map(func(id: int) -> String: return EquationTowerSolver.label(id, NUMS))


func run() -> void:
	root.get_window().size = Vector2i(1280, 720)
	_test_block()
	await _test_stand()
	_test_panels()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func _test_block() -> void:
	print("# the block")
	var block := (load("res://games/equation_tower/scenes/block_view.tscn") as PackedScene).instantiate() as EquationBlock
	root.add_child(block)
	check(block is GameBlock, "an Equation Tower block is the project's GameBlock")
	check(block.aspect > 2.0, "long and flat like a brick (%.1f wide for its height)" % block.aspect)
	var id := EquationTowerSolver.block_id(EquationTowerSolver.Kind.MUL, 3)
	block.show_piece(id, EquationTowerSolver.label(id, NUMS))
	check(block.value == id and block.label_text == "×7" and block.kind() == EquationTowerSolver.Kind.MUL, "it shows the block it is given (×7, yellow)")
	block.size = EquationBlock.size_for_height(40)
	var ghost := block.make_ghost(root) as EquationBlock
	check(ghost != null and ghost.label_text == "×7" and ghost.value == id, "a flying copy says the same")
	ghost.free()
	block.free()


func _test_stand() -> void:
	print("# the stand")
	var stand := (load("res://games/equation_tower/scenes/stand_view.tscn") as PackedScene).instantiate() as EquationStandView
	root.add_child(stand)
	stand.size = Vector2(160, 360)
	stand.stand_index = 2
	var ids := [12, 9, 4, 3]   # bottom first: ×2, −3, +2, 7
	stand.show_stand(ids, labels(ids), "")
	await process_frame
	check(stand.blocks() == ids and stand.get_child_count() == 4, "one block view per block")
	var bottom := stand.block_view(0)
	var top := stand.block_view(3)
	check(top.position.y < bottom.position.y and is_equal_approx(bottom.position.y + bottom.size.y, stand.size.y - EquationStandView.PLATE_H), "bottom first: the first block rests on the plate, the rest above it")
	check(absf(bottom.size.x / bottom.size.y - EquationBlock.ASPECT) < 0.1, "blocks keep their brick shape")
	var heard: Array = []
	stand.block_chosen.connect(func(s: int, i: int) -> void: heard.append(["block", s, i]))
	stand.stand_chosen.connect(func(s: int) -> void: heard.append(["stand", s]))
	click_at(stand, stand.block_view(1).position + stand.block_view(1).size / 2.0)
	check(heard.is_empty(), "a stand that isn't interactive ignores clicks")
	stand.interactive = true
	click_at(stand, stand.block_view(1).position + stand.block_view(1).size / 2.0)
	check(heard == [["block", 2, 1]], "interactive: clicking a block picks it (stand 2, index 1)")
	stand.set_selected(1)
	check(not stand.block_view(0).chosen and stand.block_view(1).chosen and stand.block_view(3).chosen, "picked: that block and everything above it are outlined")
	check(stand.block_view(1).position.y < stand._rest_rect(1).position.y, "...and lifted")
	heard.clear()
	click_at(stand, Vector2(4, 4))
	check(heard == [["stand", 2]], "a click off the blocks is a click on the stand")
	stand.interactive = false
	stand.set_targetable(true)
	heard.clear()
	click_at(stand, Vector2(4, 4))
	check(heard == [["stand", 2]] and stand.material != null, "targetable: it pulses and takes a click")
	stand.set_targetable(false)
	check(stand.material == null, "not targetable: no pulse")
	print("# the flip and landings")
	var after := [12, 3, 4, 9]
	stand.play_flip(after, labels(after), 3)
	await create_timer(0.08).timeout
	check(stand.is_flipping() and stand.blocks() == ids, "while it rises the old order is still showing")
	while stand.is_flipping():
		await process_frame
	check(stand.blocks() == after and stand.block_view(1).label_text == EquationTowerSolver.label(3, NUMS), "after the flip the top three are reversed")
	check(is_equal_approx(stand.block_view(3).size.y, stand.block_height()), "...and back to full size")
	var more := after + [1, 2]
	stand.hold_blocks([1, 2])
	stand.show_stand(more, labels(more), "")
	check(stand.block_view(4).modulate.a == 0.0 and stand.block_view(5).modulate.a == 0.0, "blocks in the air are kept out of sight")
	var landing := stand.landing_rect(1)
	check(landing.has_area() and landing.position.y < stand.block_rect(1).position.y, "a landing spot is above where the block will rest")
	stand.land_blocks([1, 2])
	await create_timer(0.3).timeout
	check(stand.block_view(4).modulate.a == 1.0 and not stand.block_view(4).is_dropping(), "landed blocks are put down and show")
	stand.show_stand(more, labels(more), "25")
	check(stand._total_text == "25", "the total after the =")
	var crowded: Array = range(16)
	stand.show_stand(crowded, labels(crowded), "")
	check(stand.block_height() < EquationStandView.MAX_BLOCK_H and stand.block_view(15).position.y >= 0.0, "a crowded stand shrinks its blocks to fit")
	stand.queue_free()
	await process_frame


func _test_panels() -> void:
	print("# the panels")
	var declare := (load("res://games/equation_tower/scenes/declare_panel.tscn") as PackedScene).instantiate() as EquationDeclarePanel
	root.add_child(declare)
	var said: Array = []
	declare.declared.connect(func(moves: int) -> void: said.append(moves))
	declare.ask("Player 2", 0, 4, 9)
	check(declare.moves == 4 and declare.plus_button.disabled and not declare.minus_button.disabled, "the stepper starts inside its range")
	for i in 6:
		declare.minus_button.pressed.emit()
	check(declare.moves == 0 and declare.minus_button.disabled, "it stops at 0")
	declare.plus_button.pressed.emit()
	declare.declare_button.pressed.emit()
	check(said == [1] and declare.declare_button.text == "Declare 1 move", "Declare says the number")
	declare.free()
	var solve := (load("res://games/equation_tower/scenes/solve_panel.tscn") as PackedScene).instantiate() as EquationSolvePanel
	root.add_child(solve)
	solve.show_progress(2, 5, true, 3, "hint")
	check(solve.count_label.text == "Moves  2 / 5" and not solve.flip_button.disabled and solve.flip_button.text == "Flip top 3", "the builder's count and Flip")
	solve.show_progress(2, 5, true, 1, "")
	check(solve.flip_button.disabled, "nothing to flip: Flip is off")
	solve.show_progress(2, 5, false, 3, "")
	check(not solve.buttons.visible, "someone else's device sees the count without buttons")
	solve.free()
	var plaques := (load("res://games/equation_tower/scenes/target_panel.tscn") as PackedScene).instantiate() as EquationTargetPanel
	root.add_child(plaques)
	plaques.show_target(25, 4)
	check(plaques.target_label.text == "25" and plaques.height_label.text == "4", "the plaques show the target and the floors")
	plaques.free()
