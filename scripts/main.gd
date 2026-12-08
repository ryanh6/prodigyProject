extends Control
## The shell. It knows about screens, settings and controllers, and nothing
## about any specific game's rules or UI: those come from the GameDescriptor.

const GAME_SCREEN := &"game"
const ROUND_SUMMARY_SCREEN := &"round_summary"
const HISTORY_SCREEN := &"history"
const WINNER_SCREEN := &"winner"
## The end-of-match summary's title (the winner screen after it carries the game's own title).
const FINAL_SUMMARY_TITLE := "Final scores"
const HISTORY_SCENE: PackedScene = preload("res://scenes/core/history_screen.tscn")
const REPLAY_BAR_SCENE: PackedScene = preload("res://scenes/core/replay_bar.tscn")
## Spectators and replays close a round summary by themselves this long after it has finished animating.
const SUMMARY_HOLD_SECONDS: float = 2.0

## Every game's saved options (one section per game).
var settings_store: SettingsStore
## The options of the game that is selected (the same object the store keeps).
var settings: GameSettings
var descriptor: GameDescriptor
var controller: GameController
var game_screen: GameScreenBase
var _hosted_port: int = 0
## Room codes: registers the room being hosted, and turns a code into an address when joining.
var rooms: RoomService
var _port_mapper: PortMapper
## Bumped whenever a join attempt starts or is abandoned, so a slow lookup can tell it was cancelled.
var _join_generation: int = 0
var _joined_code: String = ""
## Round summaries shown so far this match, counted from 1. Online, the host names the one it closed
## so a guest can tell which summary it means.
var _summary_serial: int = 0
var _early_continue_serial: int = -1   # the host closed a summary this guest hasn't shown yet
var _summary_close_pending: bool = false   # close as soon as this summary's animation is done
var _showing_results: bool = false   # the summary screen is showing the end-of-match results (a click: the winners)
## The end-of-match results, kept for the winner screen that follows the final summary.
var _results_entries: Array = []
var _results_title: String = ""
## request_winner: the winner shown alone after the final summary ({} = the podium of the top three instead).
var _lone_winner: Dictionary = {}
## Rolled when a game's lobby opens (-1: none yet). The lobby shows each seat's animal from it, and the match or room
## started from that lobby uses it, so the animal you see in the lobby is the one you play as.
var _lobby_seed: int = -1
## This device's player's name and animal (picked in the lobby, saved between runs).
var profile: PlayerProfile

@onready var screens: ScreenManager = %Screens
@onready var title_screen: TitleScreen = %TitleScreen
@onready var option_screen: OptionScreen = %OptionScreen
@onready var lobby_screen: LobbyScreen = %LobbyScreen
@onready var pause_screen: PauseScreen = %PauseScreen
@onready var round_summary_screen: RoundSummaryScreen = %RoundSummaryScreen
## Saved matches (built in code, so main.tscn stays as it was).
var history_screen: HistoryScreen
## The controls shown over the game screen while a replay plays.
var replay_bar: ReplayBar
## The top three at the end of a match (built in code).
var winner_screen: WinnerScreen


func _ready() -> void:
	# Stay windowed while developing, so two copies can be run side by side.
	if not OS.has_feature("editor"):
		get_window().mode = Window.MODE_FULLSCREEN
	get_window().min_size = Vector2i(360, 360)
	get_window().size_changed.connect(_update_content_scale)
	_update_content_scale()
	# Headless runs are automated tests that click straight after a screen change; they get
	# instant swaps. (A test of the slides themselves switches them back on.)
	screens.transitions_enabled = DisplayServer.get_name() != "headless"
	# ...and they don't fill the player's history folder with test matches either.
	MatchHistory.recording_enabled = DisplayServer.get_name() != "headless"

	rooms = RoomService.new()
	rooms.name = "Rooms"
	add_child(rooms)

	PlayerProfile.saving_enabled = DisplayServer.get_name() != "headless"   # tests don't touch the player's saved name
	profile = PlayerProfile.load_saved()
	settings_store = SettingsStore.new()
	var remembered := GameRegistry.find(settings_store.last_game())
	_use_game(remembered if remembered != null and remembered.listed else GameRegistry.default_game())

	screens.register(&"title", title_screen)
	screens.register(&"options", option_screen)
	screens.register(&"lobby", lobby_screen)
	screens.register(&"pause", pause_screen, true)
	screens.register(ROUND_SUMMARY_SCREEN, round_summary_screen)
	round_summary_screen.continue_requested.connect(_on_summary_clicked)
	round_summary_screen.animation_finished.connect(_close_summary_if_pending)

	title_screen.setup(GameRegistry.all(), descriptor.id if descriptor != null else &"")
	title_screen.game_chosen.connect(_open_game)
	title_screen.request_join_room.connect(_join_room)
	title_screen.request_watch_room.connect(_join_room.bind(true))
	title_screen.request_open_history.connect(_show_history)

	history_screen = HISTORY_SCENE.instantiate() as HistoryScreen
	screens.register(HISTORY_SCREEN, history_screen)
	history_screen.request_back.connect(_show_title.bind(ScreenManager.Slide.RIGHT))
	history_screen.request_replay.connect(_start_replay)
	winner_screen = WinnerScreen.new()
	winner_screen.name = "WinnerScreen"
	screens.register(WINNER_SCREEN, winner_screen)
	winner_screen.continue_requested.connect(_leave_match)
	replay_bar = REPLAY_BAR_SCENE.instantiate() as ReplayBar
	add_child(replay_bar)   # after the screens, so it draws over the game
	replay_bar.z_index = RenderingServer.CANVAS_ITEM_Z_MAX - 2   # above game art, below the pause menu
	replay_bar.visible = false
	replay_bar.request_exit.connect(_leave_match)

	option_screen.request_back.connect(_leave_options)
	option_screen.changed.connect(_save_settings)

	lobby_screen.request_host.connect(_open_room)
	lobby_screen.request_join_room.connect(func(code: String) -> void: _join_room(code, false, true))
	lobby_screen.request_play_local.connect(_start_local_game)
	lobby_screen.request_play_bot.connect(_start_bot_game)
	lobby_screen.request_bot_level.connect(_set_bot_level)
	lobby_screen.request_add_bot.connect(_change_bots.bind(1))
	lobby_screen.request_remove_bot.connect(_change_bots.bind(-1))
	lobby_screen.request_options.connect(_show_options)
	lobby_screen.request_start_now.connect(_start_online_now)
	lobby_screen.request_ready.connect(_set_ready)
	lobby_screen.request_retry.connect(_open_room)
	lobby_screen.request_back.connect(_leave_lobby)
	lobby_screen.request_profile.connect(_on_profile_requested)

	pause_screen.request_resume.connect(_close_pause)
	pause_screen.request_return_to_title.connect(_leave_match)

	_show_title()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and game_screen != null and game_screen.visible:
		screens.set_overlay_visible(&"pause", not screens.is_overlay_visible(&"pause"))
		get_viewport().set_input_as_handled()


## The UI is designed for 1280x720. In a tall window, design for 720x1280
## instead, otherwise "expand" stretching makes everything tiny.
func _update_content_scale() -> void:
	var window := get_window()
	var portrait := window.size.y > window.size.x
	window.content_scale_size = Vector2i(720, 1280) if portrait else Vector2i(1280, 720)


# --- Navigation ---------------------------------------------------------------

## Back from a game's lobby. A lobby drawn on the game's backdrop shrinks back into the game's card; any other slides
## away to the right.
func _leave_lobby() -> void:
	var card := title_screen.card_for(descriptor.id) if descriptor != null else null
	_show_title(ScreenManager.Slide.RIGHT, card if lobby_screen.backdrop_texture() != null else null)


## `zoom_to`: the picker card a backdrop lobby shrinks back into (with `slide` as the fallback).
func _show_title(slide: ScreenManager.Slide = ScreenManager.Slide.NONE, zoom_to: GameCard = null) -> void:
	_showing_results = false
	_lobby_seed = -1   # the next lobby rolls its own animals
	if descriptor != null:
		descriptor.cool_down()   # nobody started the game that was being warmed up
	_free_controller()   # the game screen, if any, stays up until it has slid away
	title_screen.show_message("")
	_join_generation += 1   # a room lookup still running is abandoned
	if descriptor != null:
		title_screen.select_game(descriptor.id)   # an online match may have changed the game
	screens.hide_overlays()
	var backdrop := lobby_screen.backdrop_texture()
	if zoom_to != null and zoom_to.visible and backdrop != null and screens.current_screen() == &"lobby":
		screens.zoom_out_to_screen(&"title", backdrop, zoom_to.thumb_global_rect(), zoom_to.backdrop_region(), slide)
	else:
		screens.show_screen(&"title", slide)
	screens.discard_screen(GAME_SCREEN)


func _show_options() -> void:
	option_screen.bind(settings, descriptor)
	screens.show_screen(&"options", ScreenManager.Slide.LEFT)


## Back from the options to the game's lobby; a room being hosted learns the new player count.
func _leave_options() -> void:
	screens.show_screen(&"lobby", ScreenManager.Slide.RIGHT)
	_sync_bot_level()
	var network := controller as NetworkController
	if network != null and network.is_host:
		network.set_settings(settings)


## A game was clicked on the title screen: remember it and open its lobby. A game with a backdrop zooms from its
## card's picture into the lobby; any other slides down.
func _open_game(chosen: GameDescriptor) -> void:
	select_game(chosen)
	_show_lobby(ScreenManager.Slide.DOWN, title_screen.card_for(chosen.id))


## The waiting room for the selected game. An online game offers "Host Online Game" (opens a room
## and shows its code to hand out) and "Play Local" (a game on this device). `zoom_from`: the picker card that was
## clicked; if the game has a backdrop the lobby opens by zooming from that card's picture instead of sliding.
func _show_lobby(slide: ScreenManager.Slide = ScreenManager.Slide.DOWN, zoom_from: GameCard = null) -> void:
	_join_generation += 1
	descriptor.warm_up()   # the game's screen loads in the background while the players gather
	_dispose_controller()   # nothing is hosted until the player presses Host
	if descriptor.supports_online and RoomService.online_enabled():
		lobby_screen.setup(descriptor, LobbyScreen.Mode.HOST)
		lobby_screen.set_roster(1, settings.player_count, 0, false)
	else:
		lobby_screen.setup(descriptor, LobbyScreen.Mode.LOCAL_ONLY)
		lobby_screen.set_roster(1, settings.player_count, 0, false)
	lobby_screen.set_profiles([profile.to_dict()])
	if _lobby_seed < 0:
		_lobby_seed = randi()   # kept when coming back to this lobby (a code that didn't work), so nobody's animal changes
	lobby_screen.set_match_seed(_lobby_seed)
	var backdrop := lobby_screen.backdrop_texture()
	if zoom_from != null and backdrop != null and zoom_from.is_visible_in_tree():
		screens.zoom_to_screen(&"lobby", backdrop, zoom_from.thumb_global_rect(), zoom_from.backdrop_region(), slide)
	else:
		screens.show_screen(&"lobby", slide)
	_sync_bot_level()


## The lobby's difficulty picker shows the game's saved setting.
func _sync_bot_level() -> void:
	if descriptor != null and settings != null and descriptor.supports_bots():
		lobby_screen.set_bot_level(str(settings.get_value(SettingsSchema.BOT_LEVEL_KEY)))


## The picker in the lobby changed: remember it (and tell a room being hosted).
func _set_bot_level(level_name: String) -> void:
	if settings == null or not descriptor.supports_bots():
		return
	settings.set_value(SettingsSchema.BOT_LEVEL_KEY, level_name)
	_save_settings()
	var network := controller as NetworkController
	if network != null and network.is_host:
		network.set_settings(settings)


## Add Bot / Remove Bot in a room being hosted.
func _change_bots(change: int) -> void:
	var network := controller as NetworkController
	if network != null and network.is_host:
		network.set_bots(network.bot_count + change)


## Chooses which game the lobby, options and Play Local act on.
func select_game(selected: GameDescriptor) -> void:
	_use_game(selected)
	settings_store.set_last_game(selected.id)


func _use_game(selected: GameDescriptor) -> void:
	descriptor = selected
	settings = settings_store.settings_for(selected) if selected != null else null


# --- Name and animal -----------------------------------------------------------------

## The player picked a name and animal in the lobby: remember it, and in a room ask the host for it (the host
## checks nobody else has it and tells everyone). Outside a room it simply shows.
func _on_profile_requested(wanted: Dictionary) -> void:
	profile.set_from(wanted)
	profile.save()
	if controller != null:
		controller.my_profile = profile.to_dict()   # a room still opening uses it once it is open
	var network := controller as NetworkController
	if network != null and network.logic == null and (network.is_host or network.lobby_slot >= 0):
		network.set_profile(profile.to_dict())
	else:
		lobby_screen.set_profiles([profile.to_dict()])


## The host turned the pick down (someone in the room got that name or animal first): keep what this player has
## in the room, and say why in the picker.
func _on_profile_refused(reason: String) -> void:
	var network := controller as NetworkController
	if network != null:
		var seat := 0 if network.is_host else network.lobby_slot
		if seat >= 0 and seat < network.lobby_profiles.size():
			profile.set_from(network.lobby_profiles[seat])
			profile.save()
			network.my_profile = profile.to_dict()
	lobby_screen.show_profile_problem(reason)


# --- Starting matches -----------------------------------------------------------

func _start_local_game() -> void:
	_install_controller(LocalController.new())
	controller.start_match(settings)


## Solo game against bots: this device is Player 1, everyone else is a bot.
func _start_bot_game() -> void:
	if descriptor == null or not descriptor.supports_bots():
		return
	_install_controller(BotController.new())
	controller.start_match(settings)


## Hosts on the first free port and asks the room server for a code. Without a server the lobby
## says so (the match could still be joined by address; see _join_game).
func _open_room() -> void:
	lobby_screen.show_hosting()
	var network := NetworkController.new()
	_install_controller(network)
	if NetworkController.use_relay():
		_open_relay_room(network)
		return
	var port := network.host_on_free_port(settings)
	if port < 0:
		_dispose_controller()
		lobby_screen.set_room_status("Couldn't open a network port for the room.", true)
		return
	_hosted_port = port
	_register_room(network)


## Opens the room through the room server and hosts over its relay: no port of this machine is
## involved, so it works in a browser and behind any router.
func _open_relay_room(network: NetworkController) -> void:
	lobby_screen.set_room_status("Opening room...")
	var answer := await rooms.create_room(String(descriptor.id), 0, "", network.connected_count(), settings.player_count, false)
	if answer.get("stale", false) or controller != network:
		return   # the lobby was left while we waited
	if not answer["ok"]:
		lobby_screen.set_room_status("%s You can still play locally." % answer["reason"], true)
		return
	var error := network.host_relay(RoomService.configured_relay_url(), String(answer["code"]), rooms.room_token(), settings)
	if error != OK:
		rooms.close_room()
		lobby_screen.set_room_status("Couldn't connect to the room server (error %d)." % error, true)
		return
	lobby_screen.set_room_code(String(answer["code"]))
	rooms.update_room(network.connected_count(), settings.player_count)   # someone may have joined meanwhile


func _register_room(network: NetworkController) -> void:
	_port_mapper = PortMapper.new()
	_port_mapper.map(_hosted_port)
	lobby_screen.set_room_status("Opening room...")
	var answer := await rooms.create_room(String(descriptor.id), _hosted_port, NetworkController.local_address(),
		network.connected_count(), settings.player_count)
	if answer.get("stale", false) or controller != network:
		return   # the lobby was left while we waited
	if answer["ok"]:
		lobby_screen.set_room_code(String(answer["code"]))
		if answer.get("lan", false):
			lobby_screen.set_room_status("The room server can't be reached, so only players on this network can join with this code.")
		rooms.update_room(network.connected_count(), settings.player_count)   # someone may have joined meanwhile
	else:
		lobby_screen.set_room_status("%s You can still play locally." % answer["reason"], true)


## Hosts on exactly this port (no room code). Used by tests and for direct connections.
func _host_game(port: int) -> void:
	var network := NetworkController.new()
	_install_controller(network)
	_hosted_port = port
	var error := network.host(port, settings)
	if error != OK:
		_dispose_controller()
		lobby_screen.set_room_status("Couldn't host on port %d (error %d)." % [port, error], true)


## A friend's room code was entered: find the room, then connect to its host.
## `as_spectator`: watch the room instead of taking a seat in it. `from_lobby`: the code was typed in a game's
## lobby ("Join Game via Code"), so a code that doesn't work goes back there rather than to the title screen.
func _join_room(code: String, as_spectator: bool = false, from_lobby: bool = false) -> void:
	_join_generation += 1
	var generation := _join_generation
	_dispose_controller()
	_joined_code = code
	lobby_screen.show_joining(code)
	screens.show_screen(&"lobby", ScreenManager.Slide.LEFT)
	var answer := await rooms.lookup(code, as_spectator)
	if generation != _join_generation:
		return   # left the page while the server was thinking
	if not answer["ok"]:
		_join_failed(String(answer["reason"]), from_lobby)
		return
	var hosted := GameRegistry.find(StringName(answer["game"]))
	if hosted == null:
		_join_failed("That room is playing a game this version doesn't have.", from_lobby)
		return
	_use_game(hosted)
	lobby_screen.setup(hosted, LobbyScreen.Mode.GUEST)
	lobby_screen.set_roster(int(answer["players"]), int(answer["max_players"]), -1, false)
	lobby_screen.set_room_code(code)
	if NetworkController.use_relay() or bool(answer.get("relay", false)):   # the host's room is a relay room
		_join_relay_game(RoomService.clean_code(code), as_spectator)
	else:
		_join_game(String(answer["address"]), int(answer["port"]), as_spectator)
	if as_spectator:
		lobby_screen.set_room_status("Watching: the match shows here as soon as it starts.")


## A room code didn't lead anywhere: say why, on the page the code was typed on.
func _join_failed(reason: String, from_lobby: bool) -> void:
	if from_lobby and descriptor != null:
		_show_lobby(ScreenManager.Slide.RIGHT)
		lobby_screen.show_join_message(reason)
	else:
		_show_title(ScreenManager.Slide.RIGHT)
		title_screen.show_message(reason)


func _join_game(address: String, port: int, as_spectator: bool = false) -> void:
	if address == "":
		lobby_screen.set_room_status("Enter the host's address first.")
		return
	var network := NetworkController.new()
	_install_controller(network)
	var error := network.join(address, port, as_spectator)
	if error != OK:
		_dispose_controller()
		lobby_screen.set_room_status("Couldn't start connecting (error %d)." % error)
		return
	lobby_screen.set_room_status("Connecting...")


func _join_relay_game(code: String, as_spectator: bool = false) -> void:
	var network := NetworkController.new()
	_install_controller(network)
	var error := network.join_relay(RoomService.configured_relay_url(), code, as_spectator)
	if error != OK:
		_dispose_controller()
		lobby_screen.set_room_status("Couldn't start connecting (error %d)." % error)
		return
	lobby_screen.set_room_status("Connecting...")


func _start_online_now() -> void:
	var network := controller as NetworkController
	if network != null:
		network.start_now()


## The Ready button in the lobby (host and guests alike).
func _set_ready(is_ready: bool) -> void:
	var network := controller as NetworkController
	if network != null:
		network.set_ready(is_ready)


## Online lobby: who has joined so far.
func _on_roster_changed(connected: int, target: int) -> void:
	var network := controller as NetworkController
	if network == null:
		return
	lobby_screen.set_match_seed(network.lobby_seed)
	lobby_screen.set_profiles(network.lobby_profiles)
	var bots: int = network.bot_count if network.is_host else network.lobby_bots
	lobby_screen.set_roster(connected, target, 0 if network.is_host else network.lobby_slot,
		network.is_host and network.can_start_now(), network.lobby_ready, bots)
	if network.is_host:
		rooms.update_room(connected - bots, target)   # a person can take a bot's seat
	elif _joined_code != "":
		lobby_screen.set_room_code(_joined_code)


## Both ends of an online match need the controller at the same node path, so
## it always gets this name.
func _install_controller(new_controller: GameController) -> void:
	_dispose_controller()
	new_controller.name = "GameController"
	new_controller.descriptor = descriptor
	new_controller.preset_seed = _lobby_seed   # a match or room started from the lobby deals the animals it showed
	new_controller.my_profile = profile.to_dict()   # ...and gives this player the name and animal they picked
	add_child(new_controller)
	controller = new_controller
	controller.match_started.connect(_on_match_started)
	controller.connection_lost.connect(_on_connection_lost)
	controller.roster_changed.connect(_on_roster_changed)
	controller.summary_continue_received.connect(_on_host_continued_summary)
	if controller is NetworkController:
		(controller as NetworkController).spectators_changed.connect(_on_spectators_changed)
		(controller as NetworkController).profile_refused.connect(_on_profile_refused)


func _dispose_controller() -> void:
	if screens != null and screens.has_screen(GAME_SCREEN):
		screens.remove_screen(GAME_SCREEN)
	_free_controller()


## Shuts the controller down and frees it. Leaves the game screen alone; the caller decides
## when that goes.
func _free_controller() -> void:
	game_screen = null
	replay_bar.visible = false
	rooms.close_room()
	if _port_mapper != null:
		_port_mapper.unmap()
		_port_mapper = null
	if controller != null:
		controller.shutdown()
		remove_child(controller)   # leave the tree now so the name is free for the next one
		controller.queue_free()
		controller = null


func _on_match_started() -> void:
	_lobby_seed = -1   # used up: a rematch or the next lobby rolls afresh
	_summary_serial = 0
	_early_continue_serial = -1
	_summary_close_pending = false
	_showing_results = false
	var network := controller as NetworkController
	if network != null and network.is_host and network.allow_spectators:
		_list_room_for_watching(network)   # nobody else can *play* with the code, but they can watch
	else:
		rooms.close_room()
	_use_game(controller.descriptor)   # an online guest plays whatever the host chose
	game_screen = descriptor.instantiate_screen()   # the game's code and art load now, not at startup
	screens.register(GAME_SCREEN, game_screen)
	game_screen.bind(controller)
	game_screen.request_pause.connect(_open_pause)
	game_screen.request_leave.connect(_leave_match)
	game_screen.request_round_summary.connect(_show_round_summary)
	game_screen.request_match_results.connect(_show_match_results)
	game_screen.request_winner.connect(_show_lone_winner)
	pause_screen.set_online(controller.is_online() or controller is BotController)   # bots keep playing, so it can't say PAUSED
	screens.hide_overlays()
	# Online matches start from the Play Online screen and slide in sideways; a local game
	# drops in from the top of the title screen.
	var from_lobby := screens.current_screen() == &"lobby" or screens.current_screen() == HISTORY_SCREEN
	var replay := controller as ReplayController
	if replay != null:
		replay_bar.bind(replay)
		replay_bar.visible = true
	screens.show_screen(GAME_SCREEN, ScreenManager.Slide.LEFT if from_lobby else ScreenManager.Slide.DOWN)


# --- In-match ---------------------------------------------------------------------

## Between rounds: the summary comes in from the right.
func _show_round_summary(entries: Array, round_number: int = 0) -> void:
	if game_screen == null or controller == null:
		return
	if not controller.shows_round_summaries():
		# A replay skips the summary: the table stays up until the next move. The emblems still follow the players.
		var badges := RoundSummaryScreen.badges_for(entries)
		game_screen.round_summary_closed.call_deferred()
		if not badges.is_empty():
			game_screen.show_rank_badges.call_deferred(badges)
		return
	_summary_serial += 1
	_summary_close_pending = false
	_showing_results = false
	var track := game_screen.round_track()
	round_summary_screen.show_scores(controller.look.background(), entries, round_number, "",
		RoundSummaryScreen.CONTINUE_HINT, Vector2i(round_number, track.y) if round_number > 0 else Vector2i.ZERO)
	# Online, only the host (Player 1) continues; everyone else is told to wait.
	round_summary_screen.set_can_continue(controller.may_continue_summary(),
		"Waiting for %s to continue..." % PlayerInfo.display_name(0))
	screens.hide_overlays()
	screens.show_screen(ROUND_SUMMARY_SCREEN, ScreenManager.Slide.LEFT)
	if controller.auto_continue_summary():
		_close_summary_by_itself(_summary_serial)   # a spectator or a replay isn't waiting for anyone
	elif _early_continue_serial >= _summary_serial:
		_summary_close_pending = true   # the host was quicker than this device: close once it has played
		_close_summary_if_pending()


## The end of the match: first the summary screen once more ("Final scores"), animating from the standings before
## the last round to the final ones; a click then brings the winner screen (the top three with their wreaths,
## titled by the game: who won), and a click there leaves for the title screen. Every player clicks through on
## their own (nothing is announced to the other players).
func _show_match_results(entries: Array, title: String) -> void:
	if game_screen == null or controller == null or not controller.shows_round_summaries():
		return   # a replay ends on the table
	_showing_results = true
	_summary_close_pending = false
	_results_entries = entries
	_results_title = title
	_lone_winner = {}
	round_summary_screen.show_scores(controller.look.background(), entries, 0, FINAL_SUMMARY_TITLE,
		RoundSummaryScreen.CONTINUE_HINT, game_screen.round_track())
	screens.hide_overlays()
	screens.show_screen(ROUND_SUMMARY_SCREEN, ScreenManager.Slide.LEFT)


## After the final summary: the top three, winner first and biggest.
func _show_winners() -> void:
	_showing_results = false
	var you := controller.local_player_id if controller != null else -1
	var background: Texture2D = controller.look.background() if controller != null else null
	if _lone_winner.is_empty():
		winner_screen.show_winners(background, _results_entries, _results_title, you)
	else:
		winner_screen.show_winner(background, _lone_winner["entry"], _results_title, _lone_winner["seat"], you)
	screens.show_screen(WINNER_SCREEN, ScreenManager.Slide.LEFT)


## The winner alone (GameScreenBase.request_winner): after the final summary when the game sent its entries,
## otherwise straight from the game screen.
func _show_lone_winner(entry: Dictionary, seat: int, title: String, summary_entries: Array = []) -> void:
	if game_screen == null or controller == null or not controller.shows_round_summaries():
		return   # a replay ends on the table
	if not summary_entries.is_empty():
		_show_match_results(summary_entries, title)
		_lone_winner = {"entry": entry, "seat": seat}   # a click on the summary brings it (_show_winners)
		return
	_showing_results = false
	winner_screen.show_winner(controller.look.background(), entry, title, seat, controller.local_player_id)
	screens.hide_overlays()
	screens.show_screen(WINNER_SCREEN, ScreenManager.Slide.LEFT)


## A click on the summary. Only the player who may continue gets here; they close their own summary
## and, online, tell everyone else to close theirs. On the end-of-match results a click shows the winners.
func _on_summary_clicked() -> void:
	if _showing_results:
		if screens.current_screen() == ROUND_SUMMARY_SCREEN:
			_show_winners()
		return
	if controller == null or not controller.may_continue_summary():
		return
	if screens.current_screen() != ROUND_SUMMARY_SCREEN:
		return
	_close_round_summary()
	controller.announce_summary_continue(_summary_serial)


## Online guest: the host continued. Close this device's summary too, once its animation is over.
func _on_host_continued_summary(serial: int) -> void:
	if controller != null and controller.auto_continue_summary():
		return   # a spectator keeps its own pace (and its count of summaries may differ)
	if serial > _summary_serial:
		_early_continue_serial = serial   # this device hasn't shown that summary yet
	elif serial == _summary_serial:
		_summary_close_pending = true
		_close_summary_if_pending()


## Closes summary number `serial` once it has animated and been on show for a moment.
func _close_summary_by_itself(serial: int) -> void:
	while controller != null and serial == _summary_serial and screens.current_screen() == ROUND_SUMMARY_SCREEN \
			and not round_summary_screen.is_ready_to_continue():
		await Motion.pause(self, 0.1)
	await Motion.pause(self, SUMMARY_HOLD_SECONDS)
	if controller != null and serial == _summary_serial and not _showing_results \
			and screens.current_screen() == ROUND_SUMMARY_SCREEN:
		_close_round_summary()


func _close_summary_if_pending() -> void:
	if _summary_close_pending and not _showing_results and round_summary_screen.is_ready_to_continue() \
			and screens.current_screen() == ROUND_SUMMARY_SCREEN:
		_summary_close_pending = false
		_close_round_summary()


## The summary is over: the game screen (already on the next round) comes back in from the right.
func _close_round_summary() -> void:
	if _showing_results or game_screen == null or screens.current_screen() != ROUND_SUMMARY_SCREEN:
		return
	game_screen.round_summary_closed()
	if round_summary_screen.wants_badges():
		game_screen.show_rank_badges(round_summary_screen.final_badges())   # they follow the players into the round
	screens.show_screen(GAME_SCREEN, ScreenManager.Slide.LEFT)


func _open_pause() -> void:
	screens.set_overlay_visible(&"pause", true)


func _close_pause() -> void:
	screens.set_overlay_visible(&"pause", false)


func _leave_match() -> void:
	if controller is ReplayController:
		_leave_replay()
	else:
		_show_title(ScreenManager.Slide.RIGHT)


# --- History and replays ------------------------------------------------------------------

func _show_history() -> void:
	history_screen.refresh()
	screens.show_screen(HISTORY_SCREEN, ScreenManager.Slide.LEFT)


## A saved match was chosen: play it back on the game's own screen.
func _start_replay(match_id: String) -> void:
	var record := MatchHistory.load_record(match_id)
	if record == null:
		history_screen.refresh()   # it has gone, or can't be read
		return
	_dispose_controller()
	var replay := ReplayController.new()
	_install_controller(replay)
	if not replay.open(record):
		_dispose_controller()
		history_screen.refresh()


## Back from a replay to the list of matches.
func _leave_replay() -> void:
	_showing_results = false
	_free_controller()
	history_screen.refresh()
	screens.hide_overlays()
	screens.show_screen(HISTORY_SCREEN, ScreenManager.Slide.RIGHT)
	screens.discard_screen(GAME_SCREEN)


# --- Spectators ------------------------------------------------------------------------------

## The match has started: keep the room code working for spectators only.
func _list_room_for_watching(network: NetworkController) -> void:
	rooms.update_room(network.player_count, network.player_count, false, true, network.spectator_count())


func _on_spectators_changed(_count: int) -> void:
	var network := controller as NetworkController
	if network != null and network.is_host and network.logic != null:
		_list_room_for_watching(network)


func _on_connection_lost(reason: String) -> void:
	_show_title(ScreenManager.Slide.RIGHT)
	title_screen.show_message(reason)


# --- Settings persistence ------------------------------------------------------------

func _save_settings() -> void:
	settings_store.save()
