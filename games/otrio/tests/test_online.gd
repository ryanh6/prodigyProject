extends SceneTree
## Otrio online with 4 players: real ENet peers in one process, each with its own MultiplayerAPI, playing a whole
## match (two fixed boards) through their own seats, with the turn timer on. Only the host (seat 0) may time a turn out:
##   godot --headless --path . --script games/otrio/tests/test_online.gd

const PORT := 24690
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
	await create_timer(0.03).timeout


func run() -> void:
	MatchHistory.recording_enabled = false
	var descriptor := GameRegistry.find(&"otrio")
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, COUNT)
	settings.set_value(&"match_mode", OtrioGame.MODE_ROUNDS)
	settings.set_value(&"rounds", 2)
	settings.set_value(&"turn_timer", true)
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
		if not check(controller.logic is OtrioGame and controller.logic.player_count == COUNT, "peer plays Otrio with 4 players"):
			return _finish()
		seats[controller.local_player_id] = controller
	check(seats.size() == COUNT, "four distinct seats")
	var host := controllers[0].logic as OtrioGame
	var same := true
	for seat in COUNT:
		same = same and (seats[seat].logic as OtrioGame).current_colour() == host.current_colour()
	check(same, "every peer agrees who starts (from the shared seed)")

	var up := host.current_player()
	var other := (up + 1) % COUNT
	await send(other, {"type": "place", "player": up, "cell": 0, "size": 0})
	check(host.board.free_count() == 27, "a seat can't play for another seat")
	await send(other, {"type": "place", "player": other, "cell": 0, "size": 0})
	check(host.board.free_count() == 27, "nor out of turn")
	if up != 0:
		await send(up, {"type": "timeout", "serial": host.turn_clock_serial()})
		check(host.board.free_count() == 27, "a guest can't time a turn out")

	var steps := 0
	var timeouts := 0
	while not host.is_match_over() and steps < 200:
		steps += 1
		if host.phase == OtrioGame.Phase.ROUND_OVER:
			await send(0, {"type": "next_round"})
			continue
		if steps % 5 == 0:
			timeouts += 1
			await send(0, {"type": "timeout", "serial": host.turn_clock_serial()})   # the host's clock runs out
			continue
		var seat := host.current_player()
		var moves := host.legal_moves(host.current_colour())
		var move: Array = moves[(steps * 5) % moves.size()]
		await send(seat, {"type": "place", "player": seat, "cell": int(move[0]), "size": int(move[1])})
	check(host.is_match_over() and host.round_number == 2, "a whole match played over the network in %d commands (%d timeouts)" % [steps, timeouts])
	await create_timer(0.3).timeout
	for seat in COUNT:
		var copy := seats[seat].logic as OtrioGame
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
