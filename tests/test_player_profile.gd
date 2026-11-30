extends SceneTree
## Picking a name and an animal in the lobby, and the match using them:
##   godot --headless --path . --script tests/test_player_profile.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	run.call_deferred()

func settle() -> void:
	for i in 3:
		await process_frame

## Every icon index appears exactly once.
func is_permutation(order: Array[int]) -> bool:
	var seen := {}
	for index in order:
		seen[index] = true
	return order.size() == PlayerInfo.ICON_PATHS.size() and seen.size() == order.size()

func run() -> void:
	PlayerProfile.saving_enabled = false

	print("# picks in MatchLook")
	var plain := MatchLook.new(4242)
	var look := MatchLook.new(4242)
	var wanted := plain.icon_order[5]   # seat 5's rolled animal, picked by seat 0
	look.apply_choices({0: wanted})
	check(look.icon_index(0) == wanted, "seat 0 gets the animal it picked")
	check(is_permutation(look.icon_order), "still nobody shares an animal")
	check(look.icon_index(5) != wanted and look.icon_index(5) >= 0, "seat 5, whose animal it was, gets another one")
	var untouched := true
	for seat in range(1, 5):
		untouched = untouched and look.icon_index(seat) == plain.icon_index(seat)
	check(untouched, "seats the pick didn't touch keep their rolled animals")
	var again := MatchLook.new(4242)
	again.apply_choices({0: wanted})
	check(again.icon_order == look.icon_order, "the same seed and picks give the same animals (peers agree)")
	look.apply_choices({})
	check(look.icon_order == plain.icon_order, "no picks: back to the rolled animals")
	look.apply_choices({0: 3, 1: 3})
	check(is_permutation(look.icon_order) and look.icon_index(0) == 3 and look.icon_index(1) != 3, "two picks of one animal: the first keeps it")
	for match_seed in 50:
		var many := MatchLook.new(match_seed)
		many.apply_choices({0: match_seed % 18, 2: (match_seed + 7) % 18, 6: (match_seed + 11) % 18})
		if not is_permutation(many.icon_order):
			check(false, "seed %d: a repeated animal after picks" % match_seed)
			break
	check(true, "50 seeds with three picks each: all 18 animals handed out once")

	print("# names")
	check(PlayerProfile.clean_name("  Sam   the\tGreat  ") == "Sam the Great", "spaces and tabs tidied")
	check(PlayerProfile.clean_name("abcdefghijklmnopqrstuvwxyz").length() == PlayerProfile.NAME_MAX, "long names are cut")
	check(PlayerProfile.is_reserved("Player 3") and PlayerProfile.is_reserved("bot2") and PlayerProfile.is_reserved("YOU"), "seat names and \"You\" are kept")
	check(not PlayerProfile.is_reserved("Player One") and not PlayerProfile.is_reserved("Bottle 3"), "other names are fine")
	check(PlayerProfile.normalized({"name": "player 1", "icon": 2}, 0)["name"] == "", "typing your own default name means no name of your own")

	print("# clashes")
	var lobby_look := MatchLook.new(99)
	var profiles: Array = [{"name": "Sam", "icon": -1}, {"name": "", "icon": -1}, {}]
	lobby_look.apply_choices(PlayerProfile.icon_choices(profiles))
	check(PlayerProfile.problem({"name": "sam", "icon": -1}, 1, profiles, 3, 1, lobby_look) != "", "can't take someone's name (any case)")
	check(PlayerProfile.problem({"name": "Alex", "icon": -1}, 1, profiles, 3, 1, lobby_look) == "", "a free name is fine")
	check(PlayerProfile.problem({"name": "Sam", "icon": -1}, 0, profiles, 3, 1, lobby_look) == "", "keeping your own name is fine")
	check(PlayerProfile.problem({"name": "", "icon": lobby_look.icon_index(2)}, 1, profiles, 3, 1, lobby_look) != "", "can't take a bot's animal")
	check(PlayerProfile.problem({"name": "", "icon": lobby_look.icon_index(0)}, 1, profiles, 3, 1, lobby_look) != "", "can't take another player's animal")
	check(PlayerProfile.problem({"name": "", "icon": lobby_look.icon_index(1)}, 1, profiles, 3, 1, lobby_look) == "", "picking the animal you already have is fine")
	check(PlayerProfile.problem({"name": "Player 2", "icon": -1}, 0, profiles, 3, 1, lobby_look) != "", "can't call yourself another seat's name")

	print("# the lobby's picker")
	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await settle()
	var lobby: LobbyScreen = main.lobby_screen
	main.select_game(GameRegistry.find(&"heavy_load_13"))
	main._show_lobby()
	await settle()
	var edit := lobby.players_row.find_child("EditProfileButton", true, false) as Button
	check(edit != null and edit.is_visible_in_tree(), "an Edit button under your own portrait")
	edit.pressed.emit()
	await settle()
	check(lobby.is_profile_editor_open(), "Edit opens the picker")
	check(lobby.profile_name_edit.placeholder_text == "Player 1", "the name box suggests the default name")
	lobby.profile_name_edit.text = "Robin"
	var pick := (lobby._look.icon_index(0) + 1) % PlayerInfo.ICON_PATHS.size()
	lobby._icon_buttons[pick].pressed.emit()
	lobby._save_profile()
	await settle()
	check(not lobby.is_profile_editor_open(), "Save closes it")
	check(main.profile.player_name == "Robin" and main.profile.icon == pick, "the pick is remembered")
	var panel := lobby._panel_in(lobby.players_row.get_child(0))
	check(panel.name_label.text.begins_with("Robin"), "the strip shows the new name: " + panel.name_label.text)
	check(panel.icon.texture == PlayerInfo.icon_at(pick), "the strip shows the new animal")

	print("# a room with bots: their animals are taken")
	lobby.set_roster(3, 4, 0, false, [false, true, true], 2)
	await settle()
	lobby.open_profile_editor()
	await settle()
	var bot_icon := lobby._look.icon_index(1)
	check(lobby._icon_buttons[bot_icon].disabled, "a bot's animal is greyed out")
	check(not lobby._icon_buttons[pick].disabled and lobby._icon_buttons[pick].button_pressed, "your own animal is picked, not greyed")
	lobby.profile_name_edit.text = "Bot 2"
	lobby._save_profile()
	check(lobby.is_profile_editor_open() and lobby.profile_message.visible, "a seat's name is refused, with a reason: " + lobby.profile_message.text)
	lobby.close_profile_editor()
	lobby.set_roster(1, 4, 0, false)
	await settle()

	print("# the match uses the pick")
	main._start_local_game()
	await settle()
	check(PlayerInfo.display_name(0) == "Robin", "in the game seat 0 is called Robin")
	check(PlayerInfo.display_name(1) == "Player 2", "the other seats keep their names")
	check(main.controller.look.icon_index(0) == pick, "in the game seat 0 has the animal picked")
	check(is_permutation(main.controller.look.icon_order), "and nobody in the game shares an animal")
	main._show_title()
	await settle()
	check(PlayerInfo.display_name(0) == "Player 1", "leaving the match forgets the names")

	print("# hosting: the host checks picks")
	main.select_game(GameRegistry.find(&"heavy_load_13"))
	main._show_lobby()
	await settle()
	main._host_game(NetworkController.DEFAULT_PORT + 7)
	await settle()
	var network := main.controller as NetworkController
	check(network != null and network.is_host, "a room is open")
	check(network.lobby_profiles.size() == 1 and network.lobby_profiles[0]["name"] == "Robin", "the host's saved pick is in the room")
	network.set_bots(2)   # Heavy 13 needs three players
	await settle()
	var refused := []
	network.profile_refused.connect(func(reason: String) -> void: refused.append(reason))
	var bots_animal := MatchLook.new(network.lobby_seed)
	bots_animal.apply_choices(PlayerProfile.icon_choices(network.lobby_profiles))
	network.set_profile({"name": "Robin", "icon": bots_animal.icon_index(1)})
	check(refused.size() == 1, "taking the bot's animal is refused")
	network.set_profile({"name": "Kit", "icon": -1})
	check(refused.size() == 1 and network.lobby_profiles[0]["name"] == "Kit", "a free name is taken")
	check(lobby.seat_name(0) == "Kit", "the lobby shows it")
	network.set_ready(true)
	network.start_now()
	await settle()
	check(network.logic != null, "the match started")
	check(PlayerInfo.display_name(0) == "Kit" and PlayerInfo.display_name(1) == "Bot 2", "the online match starts with the names")
	main._show_title()
	await settle()

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
