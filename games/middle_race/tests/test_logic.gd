extends SceneTree
## Middle Race rules, with no screen:
##   godot --headless --path . --script games/middle_race/tests/test_logic.gd

const Race = preload("res://games/middle_race/logic/middle_race_game.gd")
const R = preload("res://games/middle_race/logic/roles.gd")

var race: Race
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
	var descriptor := GameRegistry.find(&"middle_race")
	var settings := GameSettings.create(descriptor.settings_schema())
	settings.set_value(SettingsSchema.PLAYERS_KEY, count)
	return settings


func play(command: Dictionary) -> void:
	var problem := race.validate(command, race.action_player())
	check(problem.is_empty(), "%s: %s" % [command, problem])
	if problem.is_empty():
		race.execute(command)


func setup() -> void:
	race = GameRegistry.find(&"middle_race").create_logic() as Race
	race.start_match(settings_for(11), 1)
	for role in 11:
		play({"type": "draft", "role": role})


func run() -> void:
	var descriptor := GameRegistry.find(&"middle_race")
	check(descriptor.min_players == 8 and descriptor.max_players == 13 and descriptor.effective_default_players() == 11, "8 to 13 racers, 11 by default")
	setup()
	check(race.validate({"type": "move", "card": 1, "direction": -1}, R.GRAVITY) != "", "normal movement cannot go backward")
	check(race.turn_order == range(11) and race.turn_player == R.GRAVITY, "role order")
	check(race.racers[R.JUMP].cards == [0, 1, 2, 3, 4], "Jump starts with five cards")
	check(race.validate({"type": "move", "card": 1, "direction": 1}, R.RESET) != "", "only acting seat can play")
	race.racers[R.DELETE].position = 5
	play({"type": "gravity", "card": 2, "target": R.DELETE})
	check(race.racers[R.DELETE].position == 1 and race.action_player() == R.DELETE, "Gravity moves Delete and hands it a reaction")
	play({"type": "react", "target": R.QUICK})
	var delete_view := race.snapshot_for_player(R.DELETE)
	var one_view := race.snapshot_for_player(R.ONE)
	check(delete_view["racers"][R.QUICK]["cards"] == [1, 2, 3, 4], "Delete may inspect its selected hand")
	check(one_view["racers"][R.QUICK]["cards"] == [1, 2, 3, 4], "all seats receive public hands")
	# A pending Delete decision must survive the same wire format used before
	# typed reactions, including the private hand it is permitted to inspect.
	var pending_state := race.to_dict()
	var restored := Race.new()
	restored.from_dict(pending_state)
	check(restored.to_dict() == pending_state, "pending reaction snapshot round-trips")
	check(restored.available_actions() == race.available_actions(), "restored Delete offers the same choices")
	pending_state["reactions"][0]["chain"].append(R.QUICK)
	pending_state["racers"][R.QUICK]["cards"].clear()
	check(not race.reactions[0].chain.has(R.QUICK), "snapshot ancestry cannot mutate live reactions")
	check(race.racers[R.QUICK].cards.size() == 4, "snapshot hands cannot mutate live racers")
	var delete_copy := Race.new()
	delete_copy.set_viewer(R.DELETE)
	delete_copy.from_dict(delete_view)
	check(delete_copy.available_actions() == race.available_actions(), "filtered Delete snapshot supports the private decision")
	play({"type": "react", "card": 3})
	restored.execute({"type": "react", "card": 3})
	check(restored.to_dict() == race.to_dict(), "resumed pending decision has the same outcome")
	check(race.racers[R.QUICK].cards == [3] and race.turn_player == R.RESET, "Delete leaves just the chosen card")
	race.racers[R.RESET].position = 7
	check(not race.available_actions().has({"type": "move", "card": 2, "direction": -1}), "Reset cannot play its own cards backward")
	race._move(R.RESET, 5, true, [R.GRAVITY], R.GRAVITY)
	check(race.action_player() == R.RESET and race.pending_reaction_name() == "reset", "Reset's ability triggers when another racer moves it back")
	play({"type": "react", "target": R.QUICK})
	check(race.racers[R.QUICK].cards == [1, 2, 3, 4], "Reset refills another hand")

	# Reset's own cards only go forward, whatever its position.
	setup()
	race.racers[R.RESET].position = 12
	race.turn_player = R.RESET
	for card in [1, 2, 3, 4]:
		check(race.available_actions().has({"type": "move", "card": card, "direction": 1}), "Reset can play its %d forward" % card)
		check(not race.available_actions().has({"type": "move", "card": card, "direction": -1}), "Reset cannot play its %d backward" % card)
	check(race.validate({"type": "move", "card": 4, "direction": -1}, R.RESET) != "", "a backward move from Reset is rejected")
	race._move(R.RESET, 11, false, [])
	check(race.reactions.is_empty(), "moving itself does not trigger Reset")

	setup()
	race.racers[R.PUSH].position = 2
	play({"type": "move", "card": 2, "direction": 1})
	check(race.action_player() == R.PUSH, "Push must resolve overlap")
	play({"type": "react", "direction": -1})
	check(race.racers[R.GRAVITY].position == 1, "Push moves the other racer")

	# Push decides for every racer on their space individually.
	setup()
	race.racers[R.PUSH].position = 2
	race.racers[R.RESET].position = 2
	race.racers[R.GRAVITY].position = 2
	race.turn_player = R.QUICK
	race.racers[R.QUICK].position = 5
	race._queue(MiddleRaceReaction.Kind.PUSH, R.PUSH, [R.PUSH])
	var first_push: MiddleRaceReaction = race.reactions[0]
	first_push.victims.assign(race._at(2, R.PUSH))
	first_push.target = first_push.victims[0]
	var first_victim := first_push.target
	var second_victim: int = first_push.victims[1]
	check(race.pending_reaction_name() == "push" and race.reactions[0].target == first_victim, "Push asks about one racer at a time")
	play({"type": "react", "direction": 1})
	check(race.pending_reaction_name() == "push" and race.reactions[0].target == second_victim, "Push moves on to the next racer")
	check(race.racers[first_victim].position == 3 and race.racers[second_victim].position == 2, "only the first racer has been pushed")
	play({"type": "react", "direction": -1})
	check(race.racers[second_victim].position == 1, "Push can send one racer back and another forward")

	setup()
	race.racers[R.MIRROR].position = 6
	play({"type": "gravity", "card": 2, "target": R.MIRROR})
	play({"type": "react", "target": R.QUICK})
	check(race.racers[R.QUICK].position == 5, "Mirror reverses the displacement")
	race.turn_player = R.WITH
	race.racers[R.WITH].cards.assign([3])
	race.racers[R.WITH].card_count = 1
	play({"type": "move", "card": 3, "direction": 1})
	play({"type": "react", "target": R.QUICK})
	check(race.racers[R.QUICK].position == 8 and race.racers[R.WITH].cards.size() == 4, "With copies its last card and refills")

	# Steps name the racer an ability was used on, so the screen can keep showing them.
	setup()
	race.racers[R.MIRROR].position = 6
	var gravity_steps: Array = race.execute({"type": "gravity", "card": 2, "target": R.MIRROR})[0]["steps"]
	check(gravity_steps.back()["actor"] == R.GRAVITY and gravity_steps.back()["target"] == R.MIRROR, "a Gravity step names the racer it pulled")
	var mirror_steps: Array = race.execute({"type": "react", "target": R.QUICK})[0]["steps"]
	check(mirror_steps[0]["actor"] == R.MIRROR and mirror_steps[0]["target"] == R.QUICK, "a Mirror step names the racer it moved")
	setup()
	race.turn_player = R.SILENCE
	var silence_steps: Array = race.execute({"type": "silence", "target": R.ONE})[0]["steps"]
	check(silence_steps[0]["actor"] == R.SILENCE and silence_steps[0]["target"] == R.ONE, "a Silence step names the racer it silenced")
	setup()
	var card_steps: Array = race.execute({"type": "move", "card": 1, "direction": 1})[0]["steps"]
	check(card_steps[0]["target"] == -1, "a plain card move has no target")

	setup()
	race.skippable_roles.erase(R.UNION)   # with skipping off, Union pulls automatically
	race.racers[R.UNION].position = 2
	var union_events := race.execute({"type": "move", "card": 3, "direction": 1})
	var steps: Array = union_events[0]["steps"]
	check(steps.size() == 2, "card move and automatic Union produce separate presentation steps")
	check(steps[0]["state"]["racers"][R.GRAVITY]["position"] == 3, "card movement reaches space three first")
	check(steps[1]["actor"] == R.UNION and steps[1]["state"]["racers"][R.GRAVITY]["position"] == 2, "Union is identified and pulls in a later step")
	check(race.events_for_player(union_events, R.QUICK)[0]["steps"] == steps, "online peers receive the same ordered animation steps")
	check(race.racers[R.GRAVITY].position == 2, "Union pulls from one space ahead")
	race.racers[R.UNION].position = 10
	race.turn_player = R.JUMP
	race.racers[R.JUMP].cards.assign([0, 1, 2])
	race.racers[R.JUMP].card_count = 3
	play({"type": "move", "card": 2, "direction": 1})
	check(race.racers[R.JUMP].position == 3 and race.racers[R.JUMP].cards.size() == 5, "Jump skips occupied space and refills at two")
	race.turn_player = R.SILENCE
	var gated := race.available_actions()
	check(not gated.is_empty() and gated.all(func(c: Dictionary) -> bool: return c["type"] == "silence"), "Silence must cast their ability before any card can be played")
	play({"type": "silence", "target": R.ONE})
	check(race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "move"), "Silence can play cards once the ability is cast")
	play({"type": "move", "card": 1, "direction": 1})
	check(race.reactions.is_empty() and race.is_silenced(R.ONE), "Silence suppresses One")
	race.turn_player = R.JUMP
	play({"type": "move", "card": 3, "direction": 1})
	check(race.turn_player == R.SILENCE and race.silences.is_empty(), "Silence expires at next turn")
	race.turn_player = R.QUICK
	play({"type": "move", "card": 1, "direction": 1})
	play({"type": "react", "direction": 1})
	check(race.racers[R.QUICK].position == 2 and race.racers[R.ONE].position == 1, "Quick doubles and One reacts to printed 1")
	race.turn_player = R.QUICK
	play({"type": "move", "card": 2, "direction": 1})
	race.turn_player = R.QUICK
	check(race.racers[R.QUICK].position == 6, "Quick's second forward move doubles")
	check(not race.available_actions().has({"type": "move", "card": 3, "direction": 1}), "Quick cannot play a third forward card")

	setup()
	for seat in 9:
		race.finish_order.append(seat)
		race.racers[seat].position = Race.GOAL
	race.turn_player = R.SILENCE
	race.racers[R.SILENCE].position = 29
	play({"type": "silence", "target": R.QUICK})
	play({"type": "move", "card": 2, "direction": 1})
	check(race.complete and race.finish_order == range(11), "finishing locks placements and identifies last racer")

	setup()
	for step in 1000:
		if race.complete:
			break
		var actions := race.available_actions()
		if not check_nonempty(actions):
			break
		play(actions[0])
	check(race.complete and race.finish_order.size() == 11, "a full eleven-player race reaches final standings")

	var ten := GameRegistry.find(&"middle_race").create_logic() as Race
	ten.start_match(settings_for(10), 1)
	check(ten.player_count == 10 and ten.racers.size() == 10, "a ten-racer match has ten racers")
	var ten_copy := Race.new()
	ten_copy.from_dict(ten.to_dict())
	check(ten_copy.player_count == 10, "snapshot restore retains ten-player roster size")

	run_offer_and_copy()
	run_settings()

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)


func check_nonempty(actions: Array[Dictionary]) -> bool:
	check(not actions.is_empty(), "the active racer always has an action")
	return not actions.is_empty()


## Eleven racers that include Offer and Copy (seat i holds the i-th role listed).
const WITH_OFFER_COPY := [0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 12]
## ... and one with Silence and Copy, to see two silencers at once.
const WITH_SILENCE_COPY := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 12]


func setup_roles(roles: Array) -> void:
	race = GameRegistry.find(&"middle_race").create_logic() as Race
	race.start_match(settings_for(roles.size()), 1)
	for role in roles:
		play({"type": "draft", "role": role})


func seat_of(role: int) -> int:
	for seat in race.racers.size():
		if race.racers[seat].role == role:
			return seat
	return -1


func give_hand(seat: int, cards: Array[int]) -> void:
	race.racers[seat].cards.assign(cards)
	race.racers[seat].card_count = cards.size()


func run_offer_and_copy() -> void:
	print("# offer")
	setup_roles(WITH_OFFER_COPY)
	check(R.NAMES[R.OFFER] == "Offer" and R.NAMES[R.COPY] == "Copy" and R.NAMES.size() == R.RULES.size(), "both new roles have a name and rules text")
	var offer := seat_of(R.OFFER)
	var copy := seat_of(R.COPY)
	var gravity := seat_of(R.GRAVITY)
	var jump := seat_of(R.JUMP)
	var reset := seat_of(R.RESET)
	check(race.turn_order == [gravity, reset, seat_of(R.PUSH), seat_of(R.DELETE), offer, seat_of(R.WITH), seat_of(R.UNION), seat_of(R.ONE), seat_of(R.MIRROR), copy, jump], "standard order: Gravity, Reset, Push, Delete, Offer, With, Union, One, Mirror, Copy, Jump")
	race.turn_player = offer
	give_hand(offer, [3])
	play({"type": "move", "card": 3, "direction": 1})
	check(race.action_player() == offer and race.pending_reaction_name() == "offer", "Offer must give a card when their cards are reset")
	check(race.racers[offer].cards == [1, 2, 3, 4], "Offer gives from their fresh hand")
	var offers := race.available_actions()
	check(offers.size() == 4 * 10 and not offers.any(func(c: Dictionary) -> bool: return c["target"] == offer), "any of the four cards to any of the ten other racers")
	check(race.validate({"type": "react", "skip": true}, offer) == "", "Offer may skip giving a card by default")
	race.skippable_roles.erase(R.OFFER)
	check(race.validate({"type": "react", "skip": true}, offer) != "", "giving a card is not optional when skipping is off")
	race.skippable_roles.append(R.OFFER)
	play({"type": "react", "card": 2, "target": gravity})
	check(race.racers[gravity].cards == [1, 2, 2, 3, 4] and race.racers[offer].cards == [1, 3, 4], "the card moves from Offer's hand to the other racer's, who now holds five")
	check(race.turn_player == seat_of(R.WITH) and race.reactions.is_empty(), "play moves on once the card is given")
	race.turn_player = gravity
	var twos := race.available_actions().filter(func(c: Dictionary) -> bool: return c["type"] == "move" and c["card"] == 2)
	check(twos.size() == 1, "a duplicated card is offered as a single move")
	play({"type": "move", "card": 2, "direction": 1})
	check(race.racers[gravity].cards == [1, 2, 3, 4], "playing one of two equal cards keeps the other")

	setup_roles(WITH_OFFER_COPY)
	race.silences[gravity] = offer
	race.turn_player = offer
	give_hand(offer, [3])
	play({"type": "move", "card": 3, "direction": 1})
	check(race.reactions.is_empty() and race.racers[offer].cards == [1, 2, 3, 4], "a silenced Offer gives nothing")

	setup_roles(WITH_OFFER_COPY)
	race.racers[reset].position = 7
	race.turn_player = reset
	race._move(reset, 5, true, [R.GRAVITY], R.GRAVITY)
	play({"type": "react", "target": offer})
	check(race.action_player() == offer and race.pending_reaction_name() == "offer", "another racer's Reset refill also triggers Offer")
	play({"type": "react", "card": 4, "target": jump})
	check(race.racers[jump].cards == [0, 1, 2, 3, 4, 4], "a Jump racer can end up with six cards")
	race.turn_player = jump
	play({"type": "move", "card": 4, "direction": 1})
	check(race.racers[jump].cards == [0, 1, 2, 3, 4], "one copy of the duplicate is spent")

	setup_roles(WITH_OFFER_COPY)
	race.turn_player = gravity
	give_hand(gravity, [3, 3])
	play({"type": "move", "card": 3, "direction": 1})
	check(race.racers[gravity].cards == [3], "two equal cards in hand: each play spends one")

	print("# copy")
	setup_roles(WITH_OFFER_COPY)
	check(race.racers[copy].copied == -1 and race.racers[copy].effective_role() == -1, "Copy starts with no copied ability")
	race.turn_player = copy
	give_hand(copy, [2])
	play({"type": "move", "card": 2, "direction": 1})
	check(race.action_player() == copy and race.pending_reaction_name() == "copy", "Copy picks a racer when their cards are reset")
	check(race.racers[copy].cards == [1, 2, 3, 4], "Copy has a fresh hand")
	var picks := race.available_actions()
	check(picks.size() == 10 and picks.all(func(c: Dictionary) -> bool: return c["target"] != copy), "any of the other ten racers can be copied")
	check(race.validate({"type": "react", "skip": true}, copy) == "", "Copy may skip copying by default")
	race.skippable_roles.erase(R.COPY)
	check(race.validate({"type": "react", "skip": true}, copy) != "", "copying is not optional when skipping is off")
	race.skippable_roles.append(R.COPY)
	play({"type": "react", "target": gravity})
	check(race.racers[copy].copied == R.GRAVITY, "Copy now has Gravity's ability")
	race.turn_player = copy
	check(race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "gravity"), "Copy can use the copied Gravity")
	var round_trip := Race.new()
	round_trip.from_dict(race.to_dict())
	check(round_trip.to_dict() == race.to_dict() and round_trip.racers[copy].copied == R.GRAVITY, "the copied ability survives a snapshot")
	give_hand(copy, [3])
	play({"type": "move", "card": 3, "direction": 1})
	check(race.pending_reaction_name() == "copy" and race.racers[copy].copied == -1, "the old ability ends at the next reset")
	play({"type": "react", "target": reset})
	race.turn_player = copy
	check(race.racers[copy].copied == R.RESET and not race.available_actions().has({"type": "move", "card": 2, "direction": -1}), "the new ability applies: Copy gets Reset's trigger but, like Reset, cannot play backward")

	setup_roles(WITH_OFFER_COPY)
	race.racers[copy].copied = R.OFFER
	race.turn_player = copy
	give_hand(copy, [3])
	play({"type": "move", "card": 3, "direction": 1})
	check(race.reactions.size() == 2 and race.reactions[0].name() == "offer" and race.reactions[1].name() == "copy", "a copied Offer still gives at the reset that ends it, before Copy picks again")
	play({"type": "react", "card": 1, "target": jump})
	check(race.racers[copy].cards == [2, 3, 4] and race.racers[jump].cards == [0, 1, 1, 2, 3, 4] and race.pending_reaction_name() == "copy", "Copy gave the card, then picks")

	setup_roles(WITH_OFFER_COPY)
	race.racers[copy].copied = R.GRAVITY
	race.silences[gravity] = copy
	race.turn_player = copy
	give_hand(copy, [3])
	play({"type": "move", "card": 3, "direction": 1})
	check(race.reactions.is_empty() and race.racers[copy].copied == -1, "a silenced Copy cannot pick, and the old ability still ends")

	setup_roles(WITH_OFFER_COPY)
	race.racers[copy].copied = R.JUMP
	race.racers[gravity].position = 1
	race.turn_player = copy
	play({"type": "move", "card": 2, "direction": 1})
	check(race.racers[copy].position == 3, "a copied Jump skips an occupied space")

	setup_roles(WITH_OFFER_COPY)
	race.racers[copy].copied = R.PUSH
	race.racers[copy].position = 5
	race.racers[reset].position = 5
	race.turn_player = gravity
	play({"type": "move", "card": 2, "direction": 1})
	check(race.action_player() == copy and race.pending_reaction_name() == "push", "a copied Push moves racers who share Copy's space")
	play({"type": "react", "direction": 1})
	check(race.racers[reset].position == 6, "Copy pushed the other racer")

	setup_roles(WITH_OFFER_COPY)
	race.racers[copy].copied = R.ONE
	race.turn_player = gravity
	play({"type": "move", "card": 1, "direction": 1})
	check(race.reactions.size() == 2 and race.reactions[0].seat == seat_of(R.ONE) and race.reactions[1].seat == copy, "Copy copying One reacts to a 1 alongside the real One")

	print("# two silencers")
	setup_roles(WITH_SILENCE_COPY)
	var silencer := seat_of(R.SILENCE)
	var copier := seat_of(R.COPY)
	var one := seat_of(R.ONE)
	var mirror := seat_of(R.MIRROR)
	race.racers[copier].copied = R.SILENCE
	race.turn_player = silencer
	play({"type": "silence", "target": one})
	play({"type": "move", "card": 2, "direction": 1})
	race.turn_player = copier
	var gated := race.available_actions()
	check(not gated.is_empty() and gated.all(func(c: Dictionary) -> bool: return c["type"] == "silence"), "Copy copying Silence must cast before playing a card")
	play({"type": "silence", "target": mirror})
	check(race.is_silenced(one) and race.is_silenced(mirror), "Silence and a copied Silence each disable a racer")
	play({"type": "move", "card": 2, "direction": 1})
	race.turn_player = seat_of(R.JUMP)
	play({"type": "move", "card": 3, "direction": 1})
	check(race.turn_player == silencer and not race.is_silenced(one) and race.is_silenced(mirror), "each silence ends at its own caster's next turn")

	print("# full races with both new roles")
	var unfinished := 0
	var broken := 0
	for seed_value in 25:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value + 1
		race = GameRegistry.find(&"middle_race").create_logic() as Race
		race.start_match(settings_for(11), seed_value)
		for role in WITH_OFFER_COPY:
			race.execute({"type": "draft", "role": role})
		var steps := 0
		while not race.complete and steps < 4000:
			var actions := race.available_actions()
			if actions.is_empty():
				broken += 1
				break
			race.execute(actions[rng.randi() % actions.size()])
			steps += 1
			for racer in race.racers:
				if race.board.is_active(race.racers.find(racer)) and (racer.cards.is_empty() or racer.card_count != racer.cards.size()):
					broken += 1
		if not race.complete:
			unfinished += 1
	check(unfinished == 0 and broken == 0, "25 random races finish; no racer is left without cards or without an action")


# --- Player range, order of play and skipping -------------------------------------------------

func settings_with(count: int, overrides: Dictionary = {}) -> GameSettings:
	var settings := settings_for(count)
	for key in overrides:
		settings.set_value(StringName(key), overrides[key])
	return settings


func start_with(roles: Array, overrides: Dictionary = {}, match_seed: int = 1) -> void:
	race = GameRegistry.find(&"middle_race").create_logic() as Race
	race.start_match(settings_with(roles.size(), overrides), match_seed)
	for role in roles:
		play({"type": "draft", "role": role})


func run_settings() -> void:
	print("# settings")
	var schema: SettingsSchema = Race.settings_schema()
	check(schema.find(&"turn_order").default == "standard", "standard order of play is the default")
	for role in R.NAMES.size():
		var skippable := role != R.JUMP and role != R.QUICK
		check(schema.has_key(Race.skip_key(role)) == skippable, "%s %s a skip setting" % [R.NAMES[role], "has" if skippable else "has no"])
	check(schema.find(&"skip_gravity").default == true, "skipping is allowed by default")
	var defaults := GameSettings.create(GameRegistry.find(&"middle_race").settings_schema())
	check(defaults.get_value(&"turn_order") == "standard" and defaults.get_bool(&"skip_union"), "the game's schema carries the new options")
	check(defaults.set_value(&"turn_order", "sideways") and defaults.get_value(&"turn_order") == "standard", "an unknown order falls back to standard")

	for count in [8, 9, 12, 13]:
		var all: Array = range(count)
		start_with(all)
		check(race.player_count == count and race.racers.size() == count and not race.drafting and race.turn_order.size() == count, "a %d-racer match can be drafted" % count)
	start_with(range(13))
	check(race.turn_order.map(func(seat: int) -> int: return race.racers[seat].role) == R.STANDARD_ORDER, "13 racers play in the standard role order")

	# Roles may be drafted in any seat order; standard order follows the roles, not the seats.
	start_with([R.QUICK, R.COPY, R.GRAVITY, R.OFFER, R.JUMP, R.RESET, R.SILENCE, R.PUSH])
	check(race.turn_order.map(func(seat: int) -> int: return race.racers[seat].role) == [R.GRAVITY, R.RESET, R.PUSH, R.OFFER, R.COPY, R.JUMP, R.SILENCE, R.QUICK], "standard order skips roles nobody took")
	check(race.turn_player == 2, "the first role in standard order starts")

	start_with([R.QUICK, R.COPY, R.GRAVITY, R.OFFER, R.JUMP, R.RESET, R.SILENCE, R.PUSH], {"turn_order": "players"})
	check(race.turn_order == range(8) and race.turn_player == 0, "player order: Player 1 goes first, then 2, 3, ...")
	play({"type": "move", "card": 1, "direction": 1})
	check(race.turn_player == 1, "player order advances seat by seat")

	var rolls := {}
	for match_seed in 40:
		start_with(range(10), {"turn_order": "random"}, match_seed)
		var order := race.turn_order.duplicate()
		order.sort()
		if match_seed < 3:
			check(order == range(10), "random order uses every racer once (seed %d)" % match_seed)
		rolls[str(race.turn_order)] = true
	check(rolls.size() > 20, "different seeds give different random orders")
	start_with(range(10), {"turn_order": "random"}, 7)
	var first_order := race.turn_order.duplicate()
	start_with(range(10), {"turn_order": "random"}, 7)
	check(race.turn_order == first_order, "the same seed gives the same random order")
	for round_index in 25:
		var actions := race.available_actions()
		race.execute(actions[0])
		if race.complete:
			break
	check(race.turn_order == first_order, "random order is fixed for the whole match, not reshuffled each round")
	var restored := Race.new()
	restored.from_dict(race.to_dict())
	check(restored.turn_order == first_order and restored.turn_mode == "random", "order and mode survive a snapshot")

	print("# skipping")
	start_with(range(11))
	check(race.skippable_roles.size() == 9 and not race.skippable_roles.has(R.JUMP) and not race.skippable_roles.has(R.QUICK), "every role but Jump and Quick may skip")
	restored = Race.new()
	restored.from_dict(race.to_dict())
	check(restored.skippable_roles == race.skippable_roles, "the skip settings reach online guests in the snapshot")

	# Delete, With and Push
	start_with(range(11))
	race.racers[R.DELETE].position = 5
	play({"type": "gravity", "card": 2, "target": R.DELETE})
	check(race.pending_reaction_name() == "delete" and race.available_actions().has({"type": "react", "skip": true}), "Delete may skip")
	play({"type": "react", "skip": true})
	check(race.racers[R.QUICK].cards.size() == 4 and race.turn_player == R.RESET, "a skipped Delete changes nothing and play moves on")
	start_with(range(11), {"skip_delete": false})
	race.racers[R.DELETE].position = 5
	play({"type": "gravity", "card": 2, "target": R.DELETE})
	check(not race.available_actions().has({"type": "react", "skip": true}), "Delete must use their ability when skipping is off")

	start_with(range(11))
	race.racers[R.WITH].cards.assign([3])
	race.racers[R.WITH].card_count = 1
	race.turn_player = R.WITH
	play({"type": "move", "card": 3, "direction": 1})
	check(race.pending_reaction_name() == "with" and race.available_actions().has({"type": "react", "skip": true}), "With may skip")
	play({"type": "react", "skip": true})
	check(race.racers[R.QUICK].position == 0 and race.reactions.is_empty(), "a skipped With moves nobody")

	# Push: skipping a racer leaves them alone and is not asked again while they share the space.
	start_with(range(11))
	race.racers[R.PUSH].position = 2
	play({"type": "move", "card": 2, "direction": 1})
	check(race.action_player() == R.PUSH and race.available_actions().has({"type": "react", "skip": true}), "Push may skip")
	play({"type": "react", "skip": true})
	check(race.racers[R.GRAVITY].position == 2 and race.racers[R.PUSH].position == 2, "a skipped Push leaves the racer where they are")
	check(race.pending_reaction_name() == "" and race.turn_player == R.RESET, "a declined Push is not asked again, and the turn moves on")
	var snapshot_copy := Race.new()
	snapshot_copy.from_dict(race.to_dict())
	check(snapshot_copy.push_skipped == race.push_skipped, "declined pushes survive a snapshot")
	start_with(range(11), {"skip_push": false})
	race.racers[R.PUSH].position = 2
	play({"type": "move", "card": 2, "direction": 1})
	check(not race.available_actions().has({"type": "react", "skip": true}), "Push must push when skipping is off")

	# Push asks about each racer separately, so one can be skipped and another pushed.
	start_with(range(11))
	race.racers[R.PUSH].position = 2
	race.racers[R.RESET].position = 2
	race.turn_player = R.QUICK
	race.racers[R.QUICK].position = 5
	race._queue(MiddleRaceReaction.Kind.PUSH, R.PUSH, [R.PUSH])
	var line: MiddleRaceReaction = race.reactions[0]
	line.victims.assign(race._at(2, R.PUSH))
	line.target = line.victims[0]
	var skipped_victim := line.target
	var pushed_victim: int = line.victims[1]
	play({"type": "react", "skip": true})
	check(race.pending_reaction_name() == "push" and race.reactions[0].target == pushed_victim, "after a skip Push asks about the next racer")
	play({"type": "react", "direction": 1})
	check(race.racers[skipped_victim].position == 2 and race.racers[pushed_victim].position == 3, "one racer skipped, another pushed")

	# Union: a choice when skipping is on, automatic when it is off.
	start_with(range(11))
	race.racers[R.UNION].position = 2
	play({"type": "move", "card": 3, "direction": 1})
	check(race.pending_reaction_name() == "union" and race.action_player() == R.UNION, "Union is offered the pull at the end of the turn")
	check(race.available_actions() == [{"type": "react", "use": true}, {"type": "react", "skip": true}], "Union can pull or skip")
	play({"type": "react", "skip": true})
	check(race.racers[R.GRAVITY].position == 3 and race.turn_player == R.RESET, "a skipped Union pulls nobody")
	start_with(range(11))
	race.racers[R.UNION].position = 2
	play({"type": "move", "card": 3, "direction": 1})
	play({"type": "react", "use": true})
	check(race.racers[R.GRAVITY].position == 2 and race.turn_player == R.RESET, "Union pulls when it chooses to")
	start_with(range(11), {"skip_union": false})
	race.racers[R.UNION].position = 2
	play({"type": "move", "card": 3, "direction": 1})
	check(race.racers[R.GRAVITY].position == 2 and race.reactions.is_empty(), "with skipping off Union pulls automatically")

	# Silence may decline to cast, and then plays without being asked again.
	start_with(range(11))
	race.turn_player = R.SILENCE
	check(race.available_actions().has({"type": "silence", "skip": true}), "Silence may skip casting")
	play({"type": "silence", "skip": true})
	check(race.silences.values().all(func(target: int) -> bool: return target == -1) and race.turn_player == R.SILENCE, "skipping casts on nobody and keeps the turn")
	check(race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "move") and not race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "silence"), "after skipping, Silence plays a card and cannot cast again")
	play({"type": "move", "card": 1, "direction": 1})
	check(race.turn_player == R.QUICK and race.silences.values().all(func(target: int) -> bool: return target == -1), "a skipped cast silences nobody")
	start_with(range(11), {"skip_silence": false})
	race.turn_player = R.SILENCE
	check(not race.available_actions().has({"type": "silence", "skip": true}), "Silence must cast when skipping is off")

	# Gravity: moving is the skip; with skipping off Gravity has to pull.
	start_with(range(11))
	race.racers[R.RESET].position = 4
	check(race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "move"), "Gravity can skip by moving normally")
	start_with(range(11), {"skip_gravity": false})
	race.racers[R.RESET].position = 4
	check(not race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "move") and race.available_actions().any(func(c: Dictionary) -> bool: return c["type"] == "gravity"), "Gravity must pull when skipping is off and there is someone to pull")

	# Reset, One, Mirror and the rest.
	start_with(range(11))
	race.racers[R.RESET].position = 7
	race._move(R.RESET, 5, true, [R.GRAVITY], R.GRAVITY)
	check(race.pending_reaction_name() == "reset" and race.available_actions().has({"type": "react", "skip": true}), "Reset may skip")
	start_with(range(11), {"skip_reset": false, "skip_one": false, "skip_mirror": false})
	for role in [R.RESET, R.ONE, R.MIRROR]:
		check(not race.skippable_roles.has(role), "%s cannot skip when the setting is off" % R.NAMES[role])

	print("# full races with random orders")
	var stuck := 0
	for match_seed in 15:
		var rng := RandomNumberGenerator.new()
		rng.seed = match_seed + 100
		start_with(range(13), {"turn_order": ["standard", "players", "random"][match_seed % 3]}, match_seed)
		var steps := 0
		while not race.complete and steps < 6000:
			var actions := race.available_actions()
			if actions.is_empty():
				break
			race.execute(actions[rng.randi() % actions.size()])
			steps += 1
		if not race.complete:
			stuck += 1
	check(stuck == 0, "13-racer races finish in every order of play, skipping or not")
