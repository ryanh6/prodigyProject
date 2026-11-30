class_name MiddleRaceGame
extends GameLogic
## Match coordinator. Owns turn order and ability resolution.
## Board owns racers, spatial queries, movement and finish positions.
## Racer owns hand mutations. Reaction owns pending decisions.
## The shared controllers validate commands before calling execute().

const Roles = preload("res://games/middle_race/logic/roles.gd")
const Reaction = preload("res://games/middle_race/logic/reaction.gd")
const Racer = preload("res://games/middle_race/logic/racer.gd")
const RaceBoard = preload("res://games/middle_race/logic/board.gd")
const GOAL := RaceBoard.GOAL
const UPDATE := "race_update"
const TURN_STANDARD := "standard"
const TURN_PLAYERS := "players"
const TURN_RANDOM := "random"

## How many racers this match has (the framework's "players" option: 8 to 13).
var player_count: int = 11
var board: RaceBoard = RaceBoard.new()
## Compatibility views; the board owns these collections.
var racers: Array[Racer]:
	get:
		return board.racers
var turn_order: Array[int] = []
var finish_order: Array[int]:
	get:
		return board.finish_order
var turn_player: int = 0
var round_number: int = 1
var drafting: bool = true
var complete: bool = false
## Active silences: the racer who cast it -> the racer whose ability it disables. A cast lasts
## until its caster's next turn, and a caster with an entry has already used their cast. Both
## Silence and a Copy that is copying Silence can cast, so there can be two.
var silences: Dictionary = {}
var reactions: Array[Reaction] = []
var last_action: String = ""
## How turns are ordered: "standard" (role order), "players" (seat order) or "random".
var turn_mode: String = TURN_STANDARD
## Random mode: the seat order, shuffled once when the match starts and kept for the whole match.
var random_seat_order: Array[int] = []
## Roles whose ability its owner may skip (a match setting; synced to every peer).
var skippable_roles: Array[int] = []
## The turn timer (option): seconds each decision may take, 0 = no timer. Kept here (and in snapshots) because
## Middle Race keeps no settings object.
var turn_timer_seconds: int = 0
## Push decisions declined as [pusher, racer, space]. A declined racer is not offered again until
## one of them leaves that space.
var push_skipped: Array = []

# Track ancestry on movement reactions so an ability cannot trigger itself
# indirectly. Separate moves can still trigger that ability independently.
var _viewer: int = -1
var _end_turn_pending: bool = false
## Racers who have already pulled with Union this turn (Union and a Copy copying Union).
var _union_used: Array[int] = []
## Offer / Copy reactions caused by a reset, queued once the move that caused it has played out.
var _pending_resets: Array[Reaction] = []
var _steps: Array[Dictionary] = []
## True while a plain card move is being resolved, so its steps are not shown as abilities.
var _card_move: bool = false
var _step_positions: Array[int] = []


static func skip_key(role: int) -> StringName:
	return StringName("skip_" + Roles.NAMES[role].to_lower())


## The framework adds the racer count (8 to 13). Middle Race adds the turn order and, for every
## role with an ability that can be left unused, whether its owner may skip it.
static func settings_schema() -> SettingsSchema:
	var schema := SettingsSchema.new()
	schema.section("Turn order")
	schema.add_choice(&"turn_order", "Order of play", [
		{"value": TURN_STANDARD, "label": "Standard (by role)"},
		{"value": TURN_PLAYERS, "label": "Player order"},
		{"value": TURN_RANDOM, "label": "Random (decided once)"},
	], TURN_STANDARD, "Standard: Gravity, Reset, Push, Delete, Offer, With, Union, One, Mirror, Copy, Jump, Silence, Quick. Player order: Player 1 goes first, and so on. Random: shuffled once at the start of the match, then fixed.")
	schema.section("Skipping abilities")
	for role in Roles.SKIPPABLE:
		schema.add_bool(skip_key(role), "%s may skip their ability" % Roles.NAMES[role], true,
			"When off, %s must use their ability whenever it applies." % Roles.NAMES[role])
	schema.section("Turn timer")
	schema.add_turn_timer(60)
	return schema


func start_match(settings: GameSettings, match_seed: int) -> Array:
	player_count = settings.player_count
	board.reset(player_count)
	turn_order.clear()
	reactions.clear()
	sequence = 0
	turn_player = 0
	round_number = 1
	drafting = true
	complete = false
	silences.clear()
	_end_turn_pending = false
	_union_used.clear()
	_pending_resets.clear()
	push_skipped.clear()
	last_action = ""
	turn_mode = str(settings.get_value(&"turn_order"))
	turn_timer_seconds = settings.turn_seconds()
	skippable_roles.clear()
	for role in Roles.SKIPPABLE:
		if settings.get_bool(skip_key(role)):
			skippable_roles.append(role)
	# The random order is rolled once, from the match seed, so every peer agrees on it.
	random_seat_order.clear()
	for seat in player_count:
		random_seat_order.append(seat)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([match_seed, "middle_race_turn_order"])
	for index in range(random_seat_order.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap := random_seat_order[index]
		random_seat_order[index] = random_seat_order[other]
		random_seat_order[other] = swap
	return []


func action_player() -> int:
	return reactions[0].seat if not reactions.is_empty() else turn_player


func pending_reaction_name() -> String:
	return reactions[0].name() if not reactions.is_empty() else ""


## How a racer is named in messages: the player's own name (picked in the lobby; "Player 3" otherwise).
func racer_name(seat: int) -> String:
	return PlayerInfo.display_name(seat)


func role_name(seat: int) -> String:
	if racers[seat].role < 0:
		return "Player %d" % (seat + 1)
	return Roles.NAMES[racers[seat].role]


func _role_seat(role: int) -> int:
	for seat in racers.size():
		if racers[seat].role == role:
			return seat
	return -1


func _active(seat: int) -> bool:
	return board.is_active(seat)


func is_silenced(seat: int) -> bool:
	return silences.values().has(seat)


func _enabled(seat: int) -> bool:
	return _active(seat) and not is_silenced(seat)


## The racers in the order they move (the finish order once the race is over, seat order while drafting; see
## GameLogic.play_order).
func play_order() -> Array[int]:
	return board.finish_order.duplicate() if complete else turn_order.duplicate()


## Seats currently using `role`'s ability, in turn order: its owner, and Copy while it is
## copying that role.
func _with_ability(role: int) -> Array[int]:
	var seats: Array[int] = []
	var order: Array = range(racers.size())
	if not turn_order.is_empty():
		order = turn_order
	for seat in order:
		if _active(seat) and racers[seat].effective_role() == role:
			seats.append(seat)
	return seats


## Whether the owner of `role`'s ability may decline to use it.
func can_skip(role: int) -> bool:
	return skippable_roles.has(role)


func _others(seat: int) -> Array[int]:
	return board.others(seat)


func _at(space: int, except: int) -> Array[int]:
	return board.racers_at(space, except)


func available_actions() -> Array[Dictionary]:
	var commands: Array[Dictionary] = []
	if complete or racers.is_empty():
		return commands
	var seat := action_player()
	var racer := racers[seat]
	if drafting:
		for role in Roles.NAMES.size():
			if _role_seat(role) == -1:
				commands.append({"type": "draft", "role": role})

		return commands
	if not reactions.is_empty():
		return _reaction_actions(reactions[0])
	# Silence must cast their ability before they can play or touch any of their cards.
	var ability := racer.effective_role()
	if ability == Roles.SILENCE and _enabled(seat) and not silences.has(seat) and not _others(seat).is_empty():
		for other in _others(seat):
			commands.append({"type": "silence", "target": other})
		if can_skip(Roles.SILENCE):
			commands.append({"type": "silence", "skip": true})
		return commands
	var pulls: Array[Dictionary] = []
	for card in racer.unique_cards():
		for direction in racer.card_directions(_enabled(seat)):
			if direction == 1 and not racer.can_play_forward(_enabled(seat)):
				continue
			if card == 0 and direction == -1:
				continue
			commands.append({"type": "move", "card": card, "direction": direction})
		if ability == Roles.GRAVITY and _enabled(seat):
			for other in _others(seat):
				if racers[other].position != racer.position:
					pulls.append({"type": "gravity", "card": card, "target": other})
	# Gravity who may not skip their ability has to pull whenever there is someone to pull.
	if ability == Roles.GRAVITY and _enabled(seat) and not can_skip(Roles.GRAVITY) and not pulls.is_empty():
		return pulls
	commands.append_array(pulls)
	return commands


func _reaction_actions(reaction: Reaction) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seat := reaction.seat
	var kind := reaction.kind
	match kind:
		Reaction.Kind.PUSH, Reaction.Kind.ONE:
			# Push decides for one racer at a time (reaction.target), so each can go either way.
			for direction in [1, -1]:
				var destination: int = racers[seat].position + direction
				if destination >= 0 and destination <= GOAL:
					result.append({"type": "react", "direction": direction})
		Reaction.Kind.UNION:
			result.append({"type": "react", "use": true})
		Reaction.Kind.RESET, Reaction.Kind.DELETE, Reaction.Kind.WITH, Reaction.Kind.MIRROR, Reaction.Kind.COPY:
			for other in _others(seat):
				if kind != Reaction.Kind.DELETE or racers[other].card_count > 0:
					result.append({"type": "react", "target": other})
		Reaction.Kind.KEEP:
			for card in racers[reaction.target].unique_cards():
				result.append({"type": "react", "card": card})
		Reaction.Kind.OFFER:
			# Any card in hand, to any other racer.
			for card in racers[seat].unique_cards():
				for other in _others(seat):
					result.append({"type": "react", "card": card, "target": other})
	# Skipping is only offered when there is something to skip.
	var role := reaction.ability_role()
	if not result.is_empty() and role >= 0 and can_skip(role):
		result.append({"type": "react", "skip": true})
	return result


# --- Turn timer (GameLogic) ------------------------------------------------------------------------------------------
## Every decision is timed: drafting a role, a turn, and every ability decision (Push, Offer, Copy, ...), each by
## whoever has to make it (action_player). Out of time, the decision is made for them: the ability is skipped where
## the rules allow skipping, otherwise one of their available actions is picked at random.

func turn_seconds() -> int:
	return turn_timer_seconds


func turn_clock_serial() -> int:
	return sequence if not complete and not racers.is_empty() else -1


## What a timeout does for the player up: their "skip" if there is one, otherwise a random available action (drawn
## from the state, so every replay picks the same). {} if there is nothing to do.
func timeout_action() -> Dictionary:
	var actions := available_actions()
	if actions.is_empty():
		return {}
	for action in actions:
		if action.get("skip", false):
			return action
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sequence, action_player(), round_number, board.racer_snapshots()])
	return actions[rng.randi_range(0, actions.size() - 1)]


func validate(command: Dictionary, actor_id: int) -> String:
	if is_timeout(command):
		var problem := check_timeout(command, actor_id)
		return problem if problem != "" or not timeout_action().is_empty() else "There is nothing to time out."
	if actor_id != -1 and actor_id != action_player():
		return "Wait for your action."
	return "" if available_actions().has(command) else "That action is unavailable."


func execute(command: Dictionary) -> Array:
	if is_timeout(command):
		var seat := action_player()
		var chosen := timeout_action()
		var note := "A random role was picked for them." if drafting else (
				"They skipped their ability." if chosen.get("skip", false) else "A random move was made for them.")
		var events := execute(chosen)   # the update comes first: the screen reads it from the front
		events.append(timed_out_event([seat], note))
		return events
	_steps = []
	_pending_resets.clear()
	_step_positions.clear()
	for racer in racers:
		_step_positions.append(racer.position)
	var seat := action_player()
	var racer := racers[seat]
	match command["type"]:
		"draft":
			_draft(seat, command["role"])
		"silence":
			if command.get("skip", false):
				# -1 silences nobody but marks the cast as used for this turn.
				silences[seat] = -1
				last_action = "%s did not silence anyone." % racer_name(seat)
				_record_step(seat, last_action)
			else:
				silences[seat] = command["target"]
				last_action = "%s silenced %s." % [racer_name(seat), racer_name(command["target"])]
				_record_step(seat, last_action, command["target"])
		"move":
			_play_card(seat, command["card"], command["direction"])
		"gravity":
			var other: int = command["target"]
			_spend_card(seat, command["card"])
			last_action = "Gravity pulled %s." % racer_name(other)
			var next_space := racer.position + signi(racers[other].position - racer.position)
			_move(other, next_space, true, [Roles.GRAVITY], seat)
			_queue_resets()
			_end_turn_pending = true
		"react":
			_resolve_reaction(command)
	_settle()
	sequence += 1
	return [{"type": UPDATE, "state": to_dict(), "steps": _steps}]


func _draft(seat: int, role: int) -> void:
	racers[seat].role = role
	racers[seat].refill_hand()
	if seat + 1 < player_count:
		turn_player += 1
		return
	drafting = false
	turn_order.clear()
	match turn_mode:
		TURN_PLAYERS:
			for each in player_count:
				turn_order.append(each)
		TURN_RANDOM:
			turn_order.assign(random_seat_order)
		_:
			for candidate in Roles.STANDARD_ORDER:
				var owner := _role_seat(candidate)
				if owner >= 0:
					turn_order.append(owner)
	turn_player = turn_order[0]
	last_action = "The race has started."


func _play_card(seat: int, card: int, direction: int) -> void:
	var racer := racers[seat]
	var enabled := _enabled(seat)
	var ability := racer.effective_role()
	var with_last := ability == Roles.WITH and enabled and racer.card_count == 1
	var start := racer.position
	var destination := start + card * direction
	if enabled and ability == Roles.QUICK:
		destination = start + card * direction * 2
	if ability == Roles.QUICK and direction > 0:
		racer.forward_used += 1
	if enabled and ability == Roles.JUMP:
		destination = board.jump_destination(seat, card, direction)
	_spend_card(seat, card)
	last_action = "%s played %d %s." % [racer_name(seat), card, "forward" if direction > 0 else "back"]
	_card_move = true
	var distance := _move(seat, destination, false, [])
	if distance == 0:
		_record_step(seat, last_action)
	_card_move = false
	if with_last and distance != 0:
		_queue(Reaction.Kind.WITH, seat, [Roles.WITH], distance)
	if card == 1:
		for one in _with_ability(Roles.ONE):
			if one != seat and _enabled(one):
				_queue(Reaction.Kind.ONE, one, [Roles.ONE])
	_queue_resets()
	_end_turn_pending = true


## Spends a card, and resets the hand if that leaves it low enough.
func _spend_card(seat: int, card: int) -> void:
	var enabled := _enabled(seat)
	if racers[seat].spend_card(card, enabled):
		_reset_hand(seat, enabled)


## A racer's cards are reset: they are dealt a fresh hand, and Offer / Copy react to it.
## Whoever holds Offer's ability (Offer, or Copy copying it) gives a card first; then Copy
## picks the ability they will use until the next reset. Copy's old ability ends here, but it
## still reacts to this reset. The new one does not. Silenced racers get no reaction. The
## reactions wait in _pending_resets until _queue_resets, so they resolve after the move that
## caused the reset.
func _reset_hand(seat: int, enabled: bool) -> void:
	var racer := racers[seat]
	var held := racer.effective_role()
	if racer.role == Roles.COPY:
		racer.copied = -1
	racer.refill_hand()
	if enabled and held == Roles.OFFER:
		_pending_resets.append(Reaction.new(Reaction.Kind.OFFER, seat, []))
	if enabled and racer.role == Roles.COPY:
		_pending_resets.append(Reaction.new(Reaction.Kind.COPY, seat, []))


func _queue_resets() -> void:
	for reaction in _pending_resets:
		# A racer who finished with that very move has nothing left to give or copy.
		if _active(reaction.seat):
			reactions.append(reaction)
	_pending_resets.clear()


func _move(seat: int, destination: int, forced: bool, chain: Array, source: int = -1, record: bool = true) -> int:
	if not _active(seat):
		return 0
	var racer := racers[seat]
	var distance: int = board.move_racer(seat, destination)
	if distance == 0:
		return 0
	if racer.position == GOAL:
		# Finishing ends any silence this racer cast.
		silences.erase(seat)
	var ability := racer.effective_role()
	if not is_silenced(seat) and not chain.has(ability):
		var next_chain := chain + [ability]
		match ability:
			Roles.RESET:
				# Only when another racer's ability moves them back, never their own move.
				if forced and distance < 0:
					_queue(Reaction.Kind.RESET, seat, next_chain)
			Roles.DELETE:
				if forced:
					_queue(Reaction.Kind.DELETE, seat, next_chain)
			Roles.MIRROR:
				if forced:
					_queue(Reaction.Kind.MIRROR, seat, next_chain, -distance)
	if record:
		# A move another racer caused (Gravity, With, Mirror) targets the racer who was moved.
		_record_step(source if source >= 0 else seat, last_action, seat if source >= 0 and source != seat else -1)
	return distance


## `target` is the racer the actor's ability was used on (-1 when it was not used on anyone), so
## the screen can keep showing them beside the actor while the step plays.
func _record_step(actor: int, description: String, target: int = -1) -> void:
	var moved: Array[int] = []
	for seat in racers.size():
		if _step_positions[seat] != racers[seat].position:
			moved.append(seat)
		_step_positions[seat] = racers[seat].position
	_steps.append({"actor": actor, "description": description, "state": to_dict(), "moved": moved, "card": _card_move, "target": target})


func _queue(kind: Reaction.Kind, seat: int, chain: Array, delta: int = 0) -> void:
	reactions.append(Reaction.new(kind, seat, chain, delta))


func _resolve_reaction(command: Dictionary) -> void:
	var reaction: Reaction = reactions.pop_front()
	if command.get("skip", false):
		if reaction.kind == Reaction.Kind.PUSH:
			# Skipping leaves this racer where they are; the others on the space are still asked.
			push_skipped.append([reaction.seat, reaction.target, racers[reaction.seat].position])
			last_action = "Push leaves %s alone." % racer_name(reaction.target)
			_advance_push(reaction)
		return
	var seat := reaction.seat
	var other: int = command.get("target", -1)
	var chain: Array = reaction.chain
	last_action = "%s used their ability." % racer_name(seat)
	match reaction.kind:
		Reaction.Kind.RESET:
			_reset_hand(other, _enabled(other))
			last_action = "Reset refills %s's hand." % racer_name(other)
			_record_step(seat, last_action, other)
			_queue_resets()
		Reaction.Kind.OFFER:
			var card: int = command["card"]
			racers[seat].give_card(card)
			racers[other].receive_card(card)
			last_action = "%s gives %s a %d card." % [racer_name(seat), racer_name(other), card]
			_record_step(seat, last_action, other)
		Reaction.Kind.COPY:
			racers[seat].copied = racers[other].role
			last_action = "Copy copies %s." % racer_name(other)
			_record_step(seat, last_action, other)
		Reaction.Kind.DELETE:
			reaction.kind = Reaction.Kind.KEEP
			reaction.target = other
			reactions.push_front(reaction)
		Reaction.Kind.KEEP:
			var target: Racer = racers[reaction.target]
			target.keep_card(command["card"])
			last_action = "Delete leaves %s with card %d." % [racer_name(reaction.target), command["card"]]
			_record_step(seat, last_action, reaction.target)
		Reaction.Kind.WITH, Reaction.Kind.MIRROR:
			_move(other, racers[other].position + reaction.delta, true, chain, seat)
		Reaction.Kind.ONE:
			_move(seat, racers[seat].position + command["direction"], false, chain)
		Reaction.Kind.PUSH:
			# Push treats every racer on their space individually: this decision moves only
			# the current target, and the reaction stays up front until each has been pushed.
			var pushed: int = reaction.target
			var direction: int = command["direction"]
			_move(pushed, racers[seat].position + direction, true, chain, seat, false)
			last_action = "Push sends %s %s." % [racer_name(pushed), "forward" if direction > 0 else "back"]
			_record_step(seat, last_action, pushed)
			_advance_push(reaction)
		Reaction.Kind.UNION:
			_pull_with_union(seat)


## After one racer has been dealt with, moves a Push on to the next racer still on its space.
func _advance_push(reaction: Reaction) -> void:
	reaction.victims.pop_front()
	while not reaction.victims.is_empty() and not _can_be_pushed(reaction.seat, reaction.victims[0]):
		reaction.victims.pop_front()
	if not reaction.victims.is_empty():
		reaction.target = reaction.victims[0]
		reactions.push_front(reaction)


func _push_declined(pusher: int, victim: int) -> bool:
	var space: int = racers[pusher].position
	return push_skipped.any(func(entry: Array) -> bool:
		return entry[0] == pusher and entry[1] == victim and entry[2] == space and racers[victim].position == space)


func _can_be_pushed(pusher: int, seat: int) -> bool:
	return _active(seat) and racers[seat].position == racers[pusher].position


func _settle() -> void:
	if drafting:
		return
	while true:
		while not reactions.is_empty():
			if not _reaction_actions(reactions[0]).is_empty():
				return
			reactions.pop_front()
		if _finish_if_decided():
			return
		if _queue_push_if_needed():
			return
		if not _end_turn_pending:
			return
		if _pull_union_if_needed():
			continue
		_end_turn_pending = false
		_advance()
		_union_used.clear()
		# A silence ends when its caster's next turn comes round.
		if silences.erase(turn_player):
			continue
		return


func _finish_if_decided() -> bool:
	if not board.place_remaining_last():
		return false
	complete = true
	return true


func _queue_push_if_needed() -> bool:
	for push in _with_ability(Roles.PUSH):
		if not _enabled(push) or racers[push].position == 0:
			continue
		if _at(racers[push].position, push).is_empty():
			continue
		var victims: Array[int] = []
		for victim in _at(racers[push].position, push):
			if not _push_declined(push, victim):
				victims.append(victim)
		if victims.is_empty():
			continue
		var reaction := Reaction.new(Reaction.Kind.PUSH, push, [Roles.PUSH])
		victims.sort_custom(func(a: int, b: int) -> bool: return racers[a].role < racers[b].role)
		reaction.victims.assign(victims)
		reaction.target = reaction.victims[0]
		reactions.append(reaction)
		return true
	return false


func _pull_union_if_needed() -> bool:
	for union in _with_ability(Roles.UNION):
		if _union_used.has(union) or not _enabled(union) or racers[union].position == 0:
			continue
		var space := racers[union].position
		var targets := _at(space + 1, union)
		if targets.is_empty():
			continue
		_union_used.append(union)
		if can_skip(Roles.UNION):
			# Union chooses whether to pull; skipping uses up this turn's pull.
			reactions.append(Reaction.new(Reaction.Kind.UNION, union, [Roles.UNION]))
			return true
		_pull_with_union(union)
		return true
	return false


func _pull_with_union(union: int) -> void:
	var space: int = racers[union].position
	last_action = "Union pulls adjacent racers back one space."
	for target in _at(space + 1, union):
		_move(target, space, true, [Roles.UNION], union, false)
	_record_step(union, last_action)


func _advance() -> void:
	var index := turn_order.find(turn_player)
	for offset in turn_order.size():
		index += 1
		if index == turn_order.size():
			index = 0
			round_number += 1
		if _active(turn_order[index]):
			turn_player = turn_order[index]
			return
	assert(false, "A continuing race must have an active racer.")


func uses_event_sync() -> bool:
	return true


func set_viewer(viewer: int) -> void:
	_viewer = viewer


func events_for_player(events: Array, viewer: int) -> Array:
	var steps: Array = []
	if not events.is_empty():
		steps = events[0].get("steps", []).duplicate(true)
	return [{"type": UPDATE, "state": snapshot_for_player(viewer), "steps": steps}]


func apply_events(events: Array) -> void:
	from_dict(events[0]["state"])


func is_match_over() -> bool:
	return complete


func to_dict() -> Dictionary:
	return snapshot_for_player(_viewer)


func snapshot_for_player(_viewer_id: int) -> Dictionary:
	# Middle Race uses open hands, including online snapshots.
	var states: Array = board.racer_snapshots()
	return {
		"racers": states, "turn_order": turn_order.duplicate(), "finish_order": finish_order.duplicate(),
		"turn_player": turn_player, "round_number": round_number, "drafting": drafting,
		"complete": complete, "silences": silences.duplicate(),
		"reactions": _reaction_snapshots(), "last_action": last_action,
		"end_turn_pending": _end_turn_pending, "union_used": _union_used.duplicate(), "sequence": sequence,
		"turn_mode": turn_mode, "random_seat_order": random_seat_order.duplicate(),
		"skippable_roles": skippable_roles.duplicate(), "push_skipped": push_skipped.duplicate(true),
		"turn_timer_seconds": turn_timer_seconds,
	}


func _reaction_snapshots() -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	for reaction in reactions:
		states.append(reaction.snapshot())
	return states


func from_dict(data: Dictionary) -> void:
	board.restore_racers(data["racers"], data["finish_order"])
	player_count = racers.size()
	turn_order.assign(data["turn_order"])
	reactions.clear()
	for reaction in data["reactions"]:
		reactions.append(Reaction.restore(reaction))
	turn_player = data["turn_player"]
	round_number = data["round_number"]
	drafting = data["drafting"]
	complete = data["complete"]
	silences = data["silences"].duplicate()
	last_action = data["last_action"]
	_end_turn_pending = data["end_turn_pending"]
	_union_used.assign(data["union_used"])
	sequence = data["sequence"]
	turn_mode = data.get("turn_mode", TURN_STANDARD)
	random_seat_order.assign(data.get("random_seat_order", []))
	skippable_roles.assign(data.get("skippable_roles", [Roles.RESET, Roles.MIRROR, Roles.ONE]))
	push_skipped = data.get("push_skipped", []).duplicate(true)
	turn_timer_seconds = int(data.get("turn_timer_seconds", 0))   # older snapshots: no timer
