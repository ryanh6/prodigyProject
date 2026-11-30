class_name NetworkController
extends GameController
## Online play over a direct ENet connection (LAN, or the internet with a
## forwarded port), for any number of players. The host is player 0 and owns the
## one true game; guests become players 1, 2, ... in the order they joined.
##
##   LOBBY    guests connect; everyone is told "3 of 6 joined" and who has pressed Ready.
##            Every player (the host too) presses Ready; once everyone has, and enough
##            players are there for the game, the host presses Start (start_now).
##            Nothing starts by itself, however many have joined.
##   PLAYING  client UI --submit--> host validates --> host executes + broadcasts
##            the accepted command --> every peer executes it on its own copy.
##
## Because the rules are deterministic, peers that run the same commands in
## the same order stay identical. Games with hidden information (see
## GameLogic.uses_event_sync) can't do that, since a command would reveal a
## secret; for them the host sends each player only the events *they* may see
## (events_for_player), which is what makes 16 players with 16 different
## secrets work. Each broadcast carries the host's sequence number; if a client
## ever disagrees it asks for a full snapshot.
##
## SPECTATORS. Anyone with the room code can also watch (join(..., true)). A spectator is a peer
## that is not a player: it gets no seat, never counts toward the roster, and may arrive before the
## match starts or while it is under way (it is sent a snapshot). It is sent what a spectator may
## see, exactly as a player is sent what that player may see (events_for_player /
## snapshot_for_player with SPECTATOR_ID), so a hidden-information game keeps every secret from it.
## Its commands are ignored, and it leaving never ends the match.
##
## Every peer says what it is as soon as it connects (_rpc_hello): "player" or "spectator". Until
## it has, it is neither, which is how a late player is turned away from a started match without
## stopping spectators from connecting to it.
##
## NAMES AND ANIMALS. Each player may pick a name and an animal in the lobby (PlayerProfile). A guest sends its
## saved pick with its hello and asks for changes with set_profile; the host checks every pick against everyone
## else in the room (nobody may take a name or animal someone there has), keeps it by peer (so it follows the
## player when seats move up), and sends every seat's pick with the roster. The match starts with them
## (GameController.set_player_profiles), on every peer and for spectators. A pick that clashes is refused
## (`profile_refused`); a saved pick that clashes on joining is simply dropped (that player starts as "Player 3").
##
## BOTS. The host can fill empty seats of the room with bots before the match (set_bots). A bot is a
## player with no peer: the host runs it (BotDriver) and its commands go through the same
## validation as anyone's. Bots always count as ready, and a human who joins takes a bot's seat
## when the room is full. Guests are told which seats are bots (for their names).
##
## If a *player* disconnects once the match has started, the match ends for everyone.
## (A game that could carry on without a player would need to say how; see
## README, "What isn't built yet".)
##
## Godot matches RPCs by node path, so this node must have the same name and
## parent on both machines. Main always names it "GameController".

const DEFAULT_PORT: int = 24567
const HOST_PLAYER_ID: int = 0
const PORT_TRIES: int = 20
## Most spectators one room takes.
const MAX_SPECTATORS: int = 16
## A peer that hasn't said whether it plays or watches by now is dropped.
const HELLO_SECONDS: float = 5.0

## Host: how many spectators are connected now (also reported by `spectators_changed`).
signal spectators_changed(count: int)
## This player's name or animal pick was refused (someone in the room has it); `reason` says why.
signal profile_refused(reason: String)

var is_host: bool = false
## Guests, before the match: which seat in the lobby this device holds (1, 2, ...; the host is 0).
## -1 until the host has said.
var lobby_slot: int = -1
## The seed the lobby's icons are rolled from. The host picks it when the room opens and tells every
## guest; the match then starts with this same seed, so each player keeps their lobby icon in the game.
var lobby_seed: int = 0
## Who has pressed Ready, by lobby seat (0 = host). Kept up to date on every device before the match.
var lobby_ready: Array = []
## Every seat's name and animal pick, by lobby seat (PlayerProfile Dictionaries; {} for bots). Kept up to date on
## every device before the match.
var lobby_profiles: Array = []
## Host: may anyone watch? Off turns every spectator away.
var allow_spectators: bool = true
## Seats the lobby fills with bots (host), or how many the host says it has (guests, before the match).
var bot_count: int = 0
var lobby_bots: int = 0
var _driver: BotDriver
var _settings: GameSettings
var _match_settings: GameSettings   # host: the options the match actually started with
var _target_players: int = 2
var _started: bool = false
var _recorder := MatchRecorder.new()   # host only: guests never see every secret
## Host: connected, but haven't said yet whether they play or watch (peer ids).
var _hello_pending: Dictionary = {}
## Host: the spectators' ENet peer ids.
var _spectator_peers: Array[int] = []
var _wants_to_watch: bool = false   # guest: this connection is to watch
var _was_refused: bool = false      # guest: the host said no, so the disconnect that follows is no news
## Host only. Guests in the order they joined, until the match starts...
var _lobby_peers: Array[int] = []
## Host only: who has pressed Ready (the host itself, and each guest by ENet peer id).
var _host_ready: bool = false
var _ready_peers: Dictionary = {}
## Host only: the host's own pick, and each guest's by ENet peer id.
var _host_profile: Dictionary = {}
var _peer_profiles: Dictionary = {}
## Host: the picks the match started with (late spectators are sent them).
var _match_profiles: Array = []
## ...then who is who: ENet peer id <-> player id.
var _peer_player: Dictionary = {}
var _player_peer: Dictionary = {}


# --- Connecting ---------------------------------------------------------------

## Hosts on the first free port from DEFAULT_PORT up (several copies on one machine each get their
## own). Returns the port used, or -1 if none could be opened.
func host_on_free_port(settings: GameSettings) -> int:
	for port in range(DEFAULT_PORT, DEFAULT_PORT + PORT_TRIES):
		if host(port, settings) == OK:
			return port
	return -1


## The host changed the game's options while waiting (usually the player count).
func set_settings(settings: GameSettings) -> void:
	if not is_host or _started:
		return
	_settings = settings
	_target_players = settings.player_count
	bot_count = clampi(bot_count, 0, maxi(_target_players - 1 - _lobby_peers.size(), 0))
	_announce_roster()


## The host fills `count` empty seats with bots (as many as fit).
func set_bots(count: int) -> void:
	if not is_host or _started or not descriptor.supports_bots():
		return
	bot_count = clampi(count, 0, maxi(_target_players - 1 - _lobby_peers.size(), 0))
	_announce_roster()


func host(port: int, settings: GameSettings) -> Error:
	var peer := ENetMultiplayerPeer.new()
	# Room for the game's largest match: the options can raise the player count while waiting.
	var error := peer.create_server(port, maxi(maxi(descriptor.max_players, settings.player_count) - 1, 1) + MAX_SPECTATORS)
	if error != OK:
		return error
	_begin_hosting(peer, settings)
	return OK


## Hosts through the room server's relay instead of a port of this machine (the only way a browser
## can host, and it needs no port forwarding). `code` and `token` come from RoomService.create_room.
func host_relay(relay_url: String, code: String, token: String, settings: GameSettings) -> Error:
	var peer := RelayPeer.new()
	var error := peer.open_host(relay_url, code, token)
	if error != OK:
		return error
	peer.relay_closed.connect(_on_host_relay_closed)
	_begin_hosting(peer, settings)
	return OK


func _begin_hosting(peer: MultiplayerPeer, settings: GameSettings) -> void:
	_settings = settings
	_target_players = settings.player_count
	is_host = true
	lobby_seed = roll_seed()   # the lobby's roll when there is one (the host keeps its animal), else a fresh one
	local_player_id = HOST_PLAYER_ID
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_host_profile = PlayerProfile.normalized(my_profile, HOST_PLAYER_ID)   # alone in the room: nothing to clash with
	lobby_ready = _ready_flags()
	lobby_profiles = _profile_list()
	roster_changed.emit(1, _target_players)


## Connects to a host. `as_spectator` joins to watch instead of play.
func join(address: String, port: int, as_spectator: bool = false) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		return error
	_begin_joining(peer, as_spectator, address, port)
	return OK


## Joins a room through the relay (what a browser does). Same as join(), without the host's address.
func join_relay(relay_url: String, code: String, as_spectator: bool = false) -> Error:
	var peer := RelayPeer.new()
	var error := peer.open_guest(relay_url, code, as_spectator)
	if error != OK:
		return error
	_begin_joining(peer, as_spectator, relay_url, 0)
	return OK


func _begin_joining(peer: MultiplayerPeer, as_spectator: bool, address: String, port: int) -> void:
	is_host = false
	_wants_to_watch = as_spectator
	# A player is told which seat it has when the match starts; a spectator never has one.
	local_player_id = SPECTATOR_ID if as_spectator else -1
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed.bind(address, port))
	multiplayer.server_disconnected.connect(_on_server_disconnected)


## True where games go through the room server's relay: always in a browser (no UDP, no incoming
## connections), and elsewhere too unless the project setting card_chess/use_relay is turned off
## (then it is a direct ENet connection, as before).
static func use_relay() -> bool:
	return OS.has_feature("web") or bool(ProjectSettings.get_setting("card_chess/use_relay", true))


func is_online() -> bool:
	return true


func shutdown() -> void:
	if _driver != null:
		_driver.stop()
	set_bot_seats([])
	set_player_profiles([])
	_recorder.flush()   # a match the host walks away from is still kept
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null


## The machine's LAN address, to show on the host screen.
static func local_address() -> String:
	for address in IP.get_local_addresses():
		var is_ipv4 := address.count(".") == 3 and not address.contains(":")
		if is_ipv4 and not address.begins_with("127.") and not address.begins_with("169.254."):
			return address
	return "127.0.0.1"


# --- Lobby (host) ----------------------------------------------------------------------

## Players present right now, the host included.
func connected_count() -> int:
	return player_count if _started else 1 + _lobby_peers.size() + bot_count


## True when the host may begin now: enough players for this game are present and every one of
## them (the host included) has pressed Ready.
func can_start_now() -> bool:
	return is_host and not _started and connected_count() >= maxi(descriptor.min_players, 2) and _everyone_ready()


## This player pressed (or un-pressed) Ready in the lobby. A guest tells the host, which tells everyone.
func set_ready(is_ready: bool) -> void:
	if _started:
		return
	if is_host:
		_host_ready = is_ready
		_announce_roster()
	elif lobby_slot >= 0 and multiplayer.multiplayer_peer != null:
		_rpc_set_ready.rpc_id(1, is_ready)


## This player wants another name or animal (a PlayerProfile Dictionary). The host checks it at once; a guest
## asks the host. Either way the new pick shows when the roster comes back, or `profile_refused` says why not.
func set_profile(wanted: Dictionary) -> void:
	if _started:
		return
	if is_host:
		var reason := _try_profile(HOST_PLAYER_ID, wanted)
		if reason != "":
			profile_refused.emit(reason)
	elif lobby_slot >= 0 and multiplayer.multiplayer_peer != null:
		_rpc_set_profile.rpc_id(1, PlayerProfile.tidy(wanted))


## Host only: every seat's pick in lobby order (the host, then guests in the order they joined, then the bots).
func _profile_list() -> Array:
	var profiles: Array = [_host_profile.duplicate()]
	for peer in _lobby_peers:
		profiles.append((_peer_profiles.get(peer, {}) as Dictionary).duplicate())
	for bot in bot_count:
		profiles.append({})
	return profiles


## The lobby's animals with `profiles`' picks applied: what every seat shows right now.
func _lobby_look(profiles: Array) -> MatchLook:
	var look_now := MatchLook.new(lobby_seed)
	look_now.apply_choices(PlayerProfile.icon_choices(profiles))
	return look_now


## Host only: gives seat `seat` the pick `wanted` if nobody else has that name or animal; returns why not otherwise.
func _try_profile(seat: int, wanted: Dictionary) -> String:
	var profiles := _profile_list()
	var pick := PlayerProfile.normalized(wanted, seat)
	var reason := PlayerProfile.problem(pick, seat, profiles, profiles.size(), bot_count, _lobby_look(profiles))
	if reason != "":
		return reason
	if seat == HOST_PLAYER_ID:
		_host_profile = pick
	elif seat - 1 < _lobby_peers.size():
		_peer_profiles[_lobby_peers[seat - 1]] = pick
	_announce_roster()
	return ""


## Host only: the part of a newcomer's saved pick nobody in the room has (a clashing name or animal is dropped).
func _fit_profile(seat: int, wanted: Dictionary) -> Dictionary:
	var profiles := _profile_list()
	if seat < profiles.size():
		profiles[seat] = {}
	var look_now := _lobby_look(profiles)
	var pick := PlayerProfile.normalized(wanted, seat)
	var count := profiles.size()
	if PlayerProfile.problem({"name": pick["name"], "icon": -1}, seat, profiles, count, bot_count, look_now) != "":
		pick["name"] = ""
	if PlayerProfile.problem({"name": "", "icon": pick["icon"]}, seat, profiles, count, bot_count, look_now) != "":
		pick["icon"] = -1
	return pick


## Host only: ready flags by lobby seat (the host first, then guests in the order they joined).
func _ready_flags() -> Array:
	var flags: Array = [_host_ready]
	for peer in _lobby_peers:
		flags.append(bool(_ready_peers.get(peer, false)))
	for bot in bot_count:
		flags.append(true)   # a bot is always ready
	return flags


func _everyone_ready() -> bool:
	for flag in _ready_flags():
		if not flag:
			return false
	return true


## Begins the match with whoever has joined, once everyone is ready. The host's Start button.
func start_now() -> void:
	if not can_start_now():
		return
	_started = true
	# New connections are still accepted: a spectator can arrive during the match. A latecomer who
	# wants a seat is turned away when it says so (_rpc_hello).

	for index in _lobby_peers.size():
		var player_id := index + 1
		_peer_player[_lobby_peers[index]] = player_id
		_player_peer[player_id] = _lobby_peers[index]
	var humans: int = 1 + _lobby_peers.size()
	player_count = humans + bot_count
	var seats: Array[int] = []
	for bot in bot_count:
		seats.append(humans + bot)
	set_bot_seats(seats)

	var match_settings := _settings.copy()
	match_settings.set_value(SettingsSchema.PLAYERS_KEY, player_count)
	logic = descriptor.create_logic()
	match_seed = lobby_seed   # not a new roll: the icons seen in the lobby carry into the game
	look = MatchLook.new(match_seed)
	_match_profiles = _profile_list()   # ...and so do the names and animals the players picked
	set_player_profiles(_match_profiles)
	var events := logic.start_match(match_settings, match_seed)
	_match_settings = match_settings
	match_id = _recorder.begin(String(descriptor.id), match_settings, match_seed, true).match_id
	for player_id in _player_peer:
		_rpc_begin.rpc_id(_player_peer[player_id], match_settings.to_dict(), match_seed, String(descriptor.id), player_id, match_id, bot_seats, _match_profiles)
	for spectator in _spectator_peers:
		_send_spectator_begin(spectator)
	match_started.emit()
	events_received.emit(events)
	_start_bots(match_settings)


## Host: bots play from here on (if the room has any).
func _start_bots(match_settings: GameSettings) -> void:
	if bot_seats.is_empty():
		return
	var brain := BotBrain.for_descriptor(descriptor, str(match_settings.get_value(SettingsSchema.BOT_LEVEL_KEY)))
	if brain == null:
		return
	_driver = BotDriver.new()
	add_child(_driver)
	_driver.start(logic, brain, bot_seats, _submit_bot)


func _submit_bot(seat: int, command: Dictionary) -> bool:
	return _host_process(command, seat)


# --- GameController interface ---------------------------------------------------

## Host only. (The match itself starts when players have joined; see start_now.)
func start_match(settings: GameSettings) -> void:
	if is_host:
		_settings = settings
		start_now()


## Only the host (Player 1) closes the round summary; the others wait for it.
func may_continue_summary() -> bool:
	return is_host


## A spectator doesn't wait for the host's click: it isn't in charge of the pace.
func auto_continue_summary() -> bool:
	return is_spectator()


func announce_summary_continue(serial: int) -> void:
	if is_host and _started and multiplayer.multiplayer_peer != null:
		_rpc_summary_continue.rpc(serial)


func submit(command: Dictionary) -> void:
	if logic == null or is_spectator():
		return
	if is_host:
		_host_process(command, HOST_PLAYER_ID)
	else:
		_rpc_submit.rpc_id(1, command)


# --- Host side ---------------------------------------------------------------------

## Host: how many spectators are connected now.
func spectator_count() -> int:
	return _spectator_peers.size()


## A peer connected. It is neither a player nor a spectator until it says so (_rpc_hello).
func _on_peer_connected(peer_id: int) -> void:
	_hello_pending[peer_id] = true
	_drop_if_silent(peer_id)


func _drop_if_silent(peer_id: int) -> void:
	await Motion.pause(self, HELLO_SECONDS)
	if _hello_pending.has(peer_id) and multiplayer.multiplayer_peer != null:
		_hello_pending.erase(peer_id)
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)


func _admit_player(peer_id: int, wanted: Dictionary = {}) -> void:
	if _started:
		_refuse(peer_id, "That match has already started.")
		return
	if 1 + _lobby_peers.size() >= maxi(descriptor.max_players, _settings.player_count):
		_refuse(peer_id, "That room is full.")
		return
	_lobby_peers.append(peer_id)
	_ready_peers[peer_id] = false   # a newcomer has to press Ready too
	bot_count = clampi(bot_count, 0, maxi(_target_players - 1 - _lobby_peers.size(), 0))   # a person takes a bot's seat
	_peer_profiles[peer_id] = _fit_profile(_lobby_peers.size(), wanted)
	_announce_roster()


func _admit_spectator(peer_id: int) -> void:
	if not allow_spectators or _spectator_peers.size() >= MAX_SPECTATORS:
		_refuse(peer_id, "That room doesn't take any more spectators.")
		return
	_spectator_peers.append(peer_id)
	spectators_changed.emit(_spectator_peers.size())
	if _started:
		_send_spectator_begin(peer_id)
	else:
		# Not started yet: show the lobby (without a seat) until it does.
		_rpc_roster.rpc_id(peer_id, connected_count(), _target_players, -1, lobby_seed, lobby_ready, bot_count, lobby_profiles)


func _refuse(peer_id: int, reason: String) -> void:
	_rpc_refused.rpc_id(peer_id, reason)
	await Motion.pause(self, 0.3)   # let the reason arrive before the connection goes
	if multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer_id):
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)


## A spectator joined (or the match began with one waiting): the match so far, as a spectator may see it.
func _send_spectator_begin(peer_id: int) -> void:
	var snapshot: Dictionary = logic.snapshot_for_player(SPECTATOR_ID) if logic.sequence > 0 else {}
	_rpc_begin_spectate.rpc_id(peer_id, _match_settings.to_dict(), match_seed, String(descriptor.id), match_id, snapshot, bot_seats, _match_profiles)


func _on_peer_disconnected(peer_id: int) -> void:
	_hello_pending.erase(peer_id)
	if _spectator_peers.has(peer_id):
		_spectator_peers.erase(peer_id)   # a spectator leaving changes nothing for the players
		spectators_changed.emit(_spectator_peers.size())
		return
	if not _started:
		_lobby_peers.erase(peer_id)
		_ready_peers.erase(peer_id)
		_peer_profiles.erase(peer_id)
		_announce_roster()
		return
	if _peer_player.has(peer_id):
		var who := "Your opponent" if player_count == 2 else PlayerInfo.display_name(_peer_player[peer_id])
		connection_lost.emit("%s disconnected." % who)


func _announce_roster() -> void:
	var connected := connected_count()
	lobby_ready = _ready_flags()
	lobby_profiles = _profile_list()
	roster_changed.emit(connected, _target_players)
	for index in _lobby_peers.size():
		_rpc_roster.rpc_id(_lobby_peers[index], connected, _target_players, index + 1, lobby_seed, lobby_ready, bot_count, lobby_profiles)
	for spectator in _spectator_peers:
		_rpc_roster.rpc_id(spectator, connected, _target_players, -1, lobby_seed, lobby_ready, bot_count, lobby_profiles)


func _host_process(command: Dictionary, actor_id: int) -> bool:
	var problem := logic.validate(command, actor_id)
	if problem != "":
		push_warning("Rejected command from player %d: %s" % [actor_id, problem])
		if _player_peer.has(actor_id):
			# That player's screen may be out of date; give it the truth.
			_rpc_snapshot.rpc_id(_player_peer[actor_id], logic.snapshot_for_player(actor_id))
		return false

	var events := logic.execute(command)
	_recorder.command_accepted(actor_id, command, logic)
	if logic.uses_event_sync():
		for player_id in _player_peer:
			_rpc_apply_events.rpc_id(_player_peer[player_id], logic.events_for_player(events, player_id), logic.sequence)
		for spectator in _spectator_peers:
			_rpc_apply_events.rpc_id(spectator, logic.events_for_player(events, SPECTATOR_ID), logic.sequence)
		events_received.emit(logic.events_for_player(events, HOST_PLAYER_ID))
	else:
		_rpc_apply.rpc(command, logic.sequence)
		events_received.emit(events)
	if _driver != null:
		_driver.poll()   # a bot may be next
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit(command: Dictionary) -> void:
	if not is_host:
		return
	var actor_id: int = _peer_player.get(multiplayer.get_remote_sender_id(), -1)
	if actor_id == -1:
		return   # not a seated player
	_host_process(command, actor_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_ready(is_ready: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not is_host or _started or not _lobby_peers.has(sender):
		return
	_ready_peers[sender] = is_ready
	_announce_roster()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_profile(wanted: Dictionary) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not is_host or _started or not _lobby_peers.has(sender):
		return
	var reason := _try_profile(_lobby_peers.find(sender) + 1, wanted)
	if reason != "":
		_rpc_profile_refused.rpc_id(sender, reason)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_snapshot() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not is_host or logic == null:
		return
	if _peer_player.has(sender):
		_rpc_snapshot.rpc_id(sender, logic.snapshot_for_player(_peer_player[sender]))
	elif _spectator_peers.has(sender):
		_rpc_snapshot.rpc_id(sender, logic.snapshot_for_player(SPECTATOR_ID))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(as_spectator: bool, wanted: Dictionary = {}) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not is_host or not _hello_pending.has(sender):
		return
	_hello_pending.erase(sender)
	if as_spectator:
		_admit_spectator(sender)
	else:
		_admit_player(sender, PlayerProfile.tidy(wanted))


# --- Guest side ----------------------------------------------------------------------

func _on_connected_to_server() -> void:
	_rpc_hello.rpc_id(1, _wants_to_watch, PlayerProfile.tidy(my_profile))


@rpc("authority", "call_remote", "reliable")
func _rpc_refused(reason: String) -> void:
	_was_refused = true
	connection_lost.emit(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_roster(connected: int, target: int, my_slot: int = -1, host_lobby_seed: int = 0, ready_flags: Array = [], bots: int = 0, profiles: Array = []) -> void:
	lobby_bots = bots
	lobby_profiles = profiles
	lobby_slot = my_slot
	lobby_seed = host_lobby_seed
	lobby_ready = ready_flags
	roster_changed.emit(connected, target)


@rpc("authority", "call_remote", "reliable")
func _rpc_profile_refused(reason: String) -> void:
	profile_refused.emit(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_summary_continue(serial: int) -> void:
	summary_continue_received.emit(serial)


@rpc("authority", "call_remote", "reliable")
func _rpc_begin(settings_data: Dictionary, host_seed: int, game_id: String, my_player_id: int, host_match_id: String = "", bots: Array = [], profiles: Array = []) -> void:
	# The host decides which game is played; the guest just follows.
	var hosted := GameRegistry.find(StringName(game_id))
	if hosted == null:
		connection_lost.emit("The host is playing a game this version doesn't have.")
		return
	descriptor = hosted
	local_player_id = my_player_id
	set_bot_seats(bots)
	var match_settings := GameSettings.from_dict(descriptor.settings_schema(), settings_data)
	player_count = match_settings.player_count
	logic = descriptor.create_logic()
	logic.set_viewer(local_player_id)
	match_seed = host_seed
	match_id = host_match_id
	look = MatchLook.new(match_seed)
	set_player_profiles(profiles)
	var events := logic.start_match(match_settings, match_seed)
	match_started.emit()
	events_received.emit(events)


## A spectator is told how the match stands (an empty `snapshot` means it has only just begun).
@rpc("authority", "call_remote", "reliable")
func _rpc_begin_spectate(settings_data: Dictionary, host_seed: int, game_id: String, host_match_id: String, snapshot: Dictionary, bots: Array = [], profiles: Array = []) -> void:
	var hosted := GameRegistry.find(StringName(game_id))
	if hosted == null:
		connection_lost.emit("The host is playing a game this version doesn't have.")
		return
	descriptor = hosted
	local_player_id = SPECTATOR_ID
	set_bot_seats(bots)
	var match_settings := GameSettings.from_dict(descriptor.settings_schema(), settings_data)
	player_count = match_settings.player_count
	logic = descriptor.create_logic()
	logic.set_viewer(SPECTATOR_ID)
	match_seed = host_seed
	match_id = host_match_id
	look = MatchLook.new(match_seed)
	set_player_profiles(profiles)
	var events := logic.start_match(match_settings, match_seed)
	if not snapshot.is_empty():
		logic.from_dict(snapshot)
	match_started.emit()
	if snapshot.is_empty():
		events_received.emit(events)
	else:
		state_replaced.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_apply(command: Dictionary, host_sequence: int) -> void:
	if logic == null:
		return
	if logic.sequence + 1 != host_sequence:
		push_warning("Out of sync (have %d, host is at %d). Requesting snapshot." % [logic.sequence, host_sequence])
		_rpc_request_snapshot.rpc_id(1)
		return
	events_received.emit(logic.execute(command))


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_events(events: Array, host_sequence: int) -> void:
	if logic == null:
		return
	if logic.sequence + 1 != host_sequence:
		push_warning("Out of sync (have %d, host is at %d). Requesting snapshot." % [logic.sequence, host_sequence])
		_rpc_request_snapshot.rpc_id(1)
		return
	logic.apply_events(events)
	events_received.emit(events)


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(snapshot: Dictionary) -> void:
	if logic == null:
		return
	logic.from_dict(snapshot)
	state_replaced.emit()


func _on_connection_failed(address: String, port: int) -> void:
	if port == 0:   # through the relay: `address` is the relay's URL
		connection_lost.emit("Couldn't connect to the room server (%s)." % address)
		return
	connection_lost.emit("Couldn't connect to %s:%d." % [address, port])


## Host: the relay connection ended, so nobody can reach this room any more.
func _on_host_relay_closed(reason: String) -> void:
	if multiplayer.multiplayer_peer == null:
		return   # we closed it ourselves
	connection_lost.emit("Lost the room server. %s" % reason if reason != "" else "Lost the room server.")


func _on_server_disconnected() -> void:
	if _was_refused:
		return
	connection_lost.emit("Lost connection to the host.")
