extends SceneTree
## Equation Tower online with 4 players: real ENet peers in one process, each with its own MultiplayerAPI, playing a
## whole match through their own seats. Only the host (seat 0) may end a phase on the clock:
##   godot --headless --path . --script games/equation_tower/tests/test_online.gd

const PORT := 24680
const COUNT := 4

var failures: int = 0
var controllers: Array[NetworkController] = []
var seats: Dictionary = {}


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition


func _ready_up(peers: Array[NetworkController]) -> void:
	await create_timer(0.5).timeout
	for peer in peers:
		for _i in 100:
			if peer.is_host or peer.lobby_slot >= 0:
				break
			await create_timer(0.05).timeout
		peer.set_ready(true)
	for _i in 100:
		if peers[0].can_start_now():
			break
		await create_timer(0.05).timeout
	check(peers[0].can_start_now(), "the host can start once all are ready")
	peers[0].start_now()


## Sends `command` from `seat` and waits until the host has run something (or a moment has passed).
func send(seat: int, command: Dictionary) -> void:
	var host := controllers[0].logic
	var before := host.sequence
	seats[seat].submit(command)
	var waited := 0.0
	while host.sequence == before and waited < 1.0:
		await create_timer(0.01).timeout
		waited += 0.01
	await create_timer(0.04).timeout


func run() -> void:
	MatchHistory.recording_enabled = false
	var descriptor := GameRegistry.find(&"equation_tower")
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, COUNT)
	settings.set_value(&"target_score", 3)
	for index in COUNT:
		var branch := Node.new()
		branch.name = "Peer%d" % index
		root.add_child(branch)
		set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
		var controller := NetworkController.new()
		controller.name = "GameController"
		controller.descriptor = descriptor if index == 0 else GameRegistry.find(&"card_chess")
		branch.add_child(controller)
		controllers.append(controller)
		var error := controller.host(PORT, settings) if index == 0 else controller.join("127.0.0.1", PORT)
		if not check(error == OK, "create peer %d" % index):
			return _finish()
	await _ready_up(controllers)
	await create_timer(1.0).timeout
	for controller in controllers:
		if not check(controller.logic is EquationTowerGame and controller.logic.player_count == COUNT, "peer plays Equation Tower with 4 players"):
			return _finish()
		seats[controller.local_player_id] = controller
	check(seats.size() == COUNT, "four distinct seats")
	var host := controllers[0].logic as EquationTowerGame
	var same_round := true
	for seat in COUNT:
		var copy := seats[seat].logic as EquationTowerGame
		same_round = same_round and copy.stands == host.stands and copy.target == host.target and copy.height == host.height
	check(same_round, "every peer rolled the same stands, target and height from the shared seed")

	await send(2, {"type": "buzz", "player": 3})
	check(host.phase == EquationTowerGame.Phase.OPEN, "a seat can't buzz for another seat")
	await send(2, {"type": "timeout", "serial": host.clock_serial})
	check(host.phase == EquationTowerGame.Phase.OPEN, "a guest can't end a phase on the clock")

	var steps := 0
	while not host.is_match_over() and steps < 400:
		steps += 1
		match host.phase:
			EquationTowerGame.Phase.OPEN:
				await send(1 + host.round_number % 3, {"type": "buzz", "player": 1 + host.round_number % 3})
			EquationTowerGame.Phase.DECLARING:
				var plan: Array = EquationTowerSolver.best_plan(host.stands, host.height, host.target, host.numbers, 2)
				await send(host.declaring_player, {"type": "declare", "player": host.declaring_player, "moves": clampi(plan.size(), 0, host.max_declaration())})
			EquationTowerGame.Phase.BIDDING:
				await send(0, {"type": "timeout", "serial": host.clock_serial})   # the host's clock runs out
			EquationTowerGame.Phase.SOLVING:
				var plan: Variant = EquationTowerSolver.best_plan(host.stands, host.height, host.target, host.numbers, 2)
				var step: Dictionary = (plan as Array)[0].duplicate() if plan != null and not (plan as Array).is_empty() else {"type": "give_up"}
				step["player"] = host.solver
				await send(host.solver, step)
			_:
				await send(0, {"type": "next_round"})
	check(host.is_match_over(), "a whole match played over the network in %d commands (%d rounds)" % [steps, host.round_number])
	await create_timer(0.3).timeout
	for seat in COUNT:
		var copy := seats[seat].logic as EquationTowerGame
		check(copy.to_dict().hash() == host.to_dict().hash(), "seat %d ended with exactly the host's game" % seat)
	_finish()


func _finish() -> void:
	for controller in controllers:
		var branch := controller.get_parent()
		controller.shutdown()
		set_multiplayer(null, branch.get_path())
		branch.queue_free()
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
