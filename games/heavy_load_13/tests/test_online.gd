extends SceneTree
## Heavy 13 online with 7 players: real ENet peers in one process, each with its own
## MultiplayerAPI, playing a whole match through their own seats:
##   godot --headless --path . --script games/heavy_load_13/tests/test_online.gd

const PORT := 24640
const COUNT := 7

var failures: int = 0
var controllers: Array[NetworkController] = []
var seats: Dictionary = {}
var leaked: bool = false


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> bool:
	if condition:
		print("  ok   ", description)
	else:
		print("  FAIL ", description)
		failures += 1
	return condition


## Nothing starts by itself: everyone presses Ready, then the host presses Start.
func _ready_up(peers: Array[NetworkController], count: int) -> void:
	await create_timer(0.5).timeout
	check(peers[0].logic == null and peers[0].connected_count() == count, "all %d joined, and the match has not started by itself" % count)
	check(not peers[0].can_start_now(), "the host can't start while nobody is ready")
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


func run() -> void:
	var descriptor := GameRegistry.find(&"heavy_load_13")
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, COUNT)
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
		if index == COUNT - 2:
			await create_timer(0.25).timeout
	await _ready_up(controllers, COUNT)
	await create_timer(1.0).timeout
	for controller in controllers:
		if not check(controller.logic is HeavyLoad13Game and controller.logic.player_count == COUNT, "peer joins the right game with 7 players"):
			return _finish()
		seats[controller.local_player_id] = controller
	check(seats.size() == COUNT, "seven distinct seats")
	var host := controllers[0].logic as HeavyLoad13Game

	# A seat can't act for another seat.
	seats[2].submit({"type": "pick", "player": 3, "card": 6, "coin": "red"})
	await create_timer(0.2).timeout
	check(not host.locked[3], "player 3 can't be made to pick by player 2")

	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var steps := 0
	while host.phase != HeavyLoad13Game.Phase.MATCH_OVER and steps < 800:
		steps += 1
		var command: Dictionary
		var sender := 0
		match host.phase:
			HeavyLoad13Game.Phase.PICKING:
				for player in COUNT:
					if not host.locked[player]:
						sender = player
						break
				var kinds: Array = []
				for kind in HeavyLoad13Game.COIN_KINDS:
					if host.coins[sender][kind] > 0:
						kinds.append(kind)
				command = {"type": "pick", "player": sender, "card": host.hands[sender].pick_random(), "coin": kinds.pick_random()}
			HeavyLoad13Game.Phase.PLACING:
				sender = host.current_actor()
				if host.can_pass(sender) and rng.randf() < 0.25:
					command = {"type": "pass", "player": sender}
				else:
					command = {"type": "place", "player": sender, "scale": host.legal_scales(sender).pick_random()}
			_:
				sender = 3
				command = {"type": "next_round"}
		var before := host.sequence
		seats[sender].submit(command)
		var waited := 0.0
		while host.sequence == before and waited < 2.0:
			await create_timer(0.01).timeout
			waited += 0.01
		await create_timer(0.03).timeout
		if host.phase == HeavyLoad13Game.Phase.PICKING:
			for seat in range(1, COUNT):   # the host (seat 0) runs the rules, so it must know everything
				var copy := seats[seat].logic as HeavyLoad13Game
				for other in COUNT:
					if other != seat and not copy.picks[other].is_empty():
						leaked = true
	check(host.phase == HeavyLoad13Game.Phase.MATCH_OVER and host.round_number == 14, "a whole 14-round match played over the network in %d commands" % steps)
	check(not leaked, "no guest ever held another player's secret pick (checked after every command)")
	await create_timer(0.3).timeout
	for seat in COUNT:
		var copy := seats[seat].logic as HeavyLoad13Game
		var same: bool = copy.scales == host.scales and copy.scores == host.scores and copy.history == host.history \
			and copy.winner_ids == host.winner_ids and copy.hands == host.hands and copy.coins == host.coins
		check(same, "seat %d ended with the same public state as the host" % seat)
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
