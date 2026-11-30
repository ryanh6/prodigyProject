extends SceneTree
## Middle Race online with 10 and 11 players: real ENet peers in one process, each
## with its own MultiplayerAPI:
##   godot --headless --path . --script games/middle_race/tests/test_online.gd

const Race = preload("res://games/middle_race/logic/middle_race_game.gd")
const R = preload("res://games/middle_race/logic/roles.gd")

var failures: int = 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition


func run() -> void:
	await run_match(10, 24630)
	await run_match(11, 24631)
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


## Nothing starts by itself: everyone presses Ready, then the host presses Start.
func _ready_up(peers: Array[NetworkController], count: int) -> void:
	await create_timer(0.5).timeout
	check(peers[0].logic == null and peers[0].connected_count() == count, "all %d joined, and the match has not started by itself" % count)
	for peer in peers:
		for _i in 100:   # a guest can only press Ready once the host has given it a seat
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


func run_match(count: int, port: int) -> void:
	var controllers: Array[NetworkController] = []
	var descriptor := GameRegistry.find(&"middle_race")
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, count)
	for index in count:
		var branch := Node.new()
		branch.name = "Race%dPeer%d" % [count, index]
		root.add_child(branch)
		set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
		var controller := NetworkController.new()
		controller.name = "GameController"
		controller.descriptor = descriptor if index == 0 else GameRegistry.find(&"card_chess")
		branch.add_child(controller)
		controllers.append(controller)
		var error := controller.host(port, settings) if index == 0 else controller.join("127.0.0.1", port)
		if not check(error == OK, "create peer %d of %d" % [index, count]):
			_cleanup(controllers)
			return
		if index == count - 2:
			await create_timer(0.25).timeout
			check(controllers[0].logic == null, "wait for final seat in %d-player lobby" % count)
	await _ready_up(controllers, count)
	await create_timer(1.0).timeout
	var seats: Dictionary[int, NetworkController] = {}
	for controller in controllers:
		if not check(controller.logic is Race and controller.logic.player_count == count, "peer joins correct game and roster size"):
			_cleanup(controllers)
			return
		check(not seats.has(controller.local_player_id), "seat assigned once")
		seats[controller.local_player_id] = controller
	var host := controllers[0].logic as Race
	# Move role ownership away from the default seat order, including Gravity.
	for seat in count:
		seats[seat].submit({"type": "draft", "role": count - 1 - seat})
		await create_timer(0.08).timeout
		if not check(host.sequence == seat + 1, "draft accepted from seat %d" % seat):
			_cleanup(controllers)
			return

	var gravity := count - 1
	seats[gravity].submit({"type": "move", "card": 1, "direction": 1})
	await create_timer(0.15).timeout
	var one := count - 1 - R.ONE
	check(host.action_player() == one, "card 1 hands the action to One")
	seats[one].submit({"type": "react", "direction": 1})
	await create_timer(0.15).timeout
	check(host.sequence == count + 2 and host.racers[one].position == 1, "remote reaction resolves")
	for seat in seats:
		if seat != 0:
			var copy := seats[seat].logic as Race
			check(copy.to_dict() == host.snapshot_for_player(seat), "seat %d gets its filtered state" % seat)
			check(copy.racers[0].cards == host.racers[0].cards, "all peers see the host hand")
	_cleanup(controllers)


func _cleanup(controllers: Array[NetworkController]) -> void:
	for controller in controllers:
		var branch := controller.get_parent()
		controller.shutdown()
		set_multiplayer(null, branch.get_path())
		branch.queue_free()
