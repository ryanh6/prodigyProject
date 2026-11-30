class_name RoomService
extends Node
## Talks to the room-code server (tools/room_server.py): a host registers a room and gets a short
## code, a guest turns a code into the host's address. Game traffic never goes through the server.
##
## Where the server lives: the environment variable CARDCHESS_ROOM_SERVER wins. Running from the
## Godot editor (and the test scripts, which use the editor binary) then uses DEFAULT_URL, a server on
## this machine, so development never touches the live server. An exported game uses the project
## setting "card_chess/room_server", then DEFAULT_URL if that is empty.
## Before releasing, set the project setting to your deployed server.
##
## Every call that talks to the server is a coroutine returning a Dictionary with "ok": true/false
## and either the answer or "reason" (text a player can read).

const DEFAULT_URL: String = "http://127.0.0.1:8787"
## The relay (WebSocket) that goes with DEFAULT_URL, for development.
const DEFAULT_RELAY_URL: String = "ws://127.0.0.1:8788"
const CODE_LENGTH: int = 4
const HEARTBEAT_SECONDS: float = 12.0
const TIMEOUT_SECONDS: float = 8.0

var server_url: String = ""
var code: String = ""
var _token: String = ""
var _generation: int = 0   # bumped by close_room so a slow answer for a closed room is dropped
var _state: Dictionary = {}
var _heartbeat := Timer.new()
## Answers "who has this room?" on the local network. Used when the room server can't be reached.
var lan := LanDiscovery.new()
## True while the open room only exists on the local network (the server couldn't be reached).
var lan_only: bool = false
var _game_id: String = ""
var _port: int = 0

# No 0/O, 1/I/L, 5/S, 2/Z: the same letters the room server uses.
const CODE_ALPHABET: String = "ABCDEFGHJKMNPQRTUVWXY3469"


func _ready() -> void:
	server_url = configured_url()
	add_child(lan)
	_heartbeat.wait_time = HEARTBEAT_SECONDS
	_heartbeat.one_shot = false
	_heartbeat.timeout.connect(_send_update)
	add_child(_heartbeat)


## False when the project setting "card_chess/online_enabled" is turned off: a build with no room
## server (bots and local play only). The title screen then has no room-code box, and no game
## offers "Host Online Game". Running from the editor (and the tests) keeps online play on, so it
## stays testable; set the environment variable CARDCHESS_ONLINE=0 to preview the offline build there.
static func online_enabled() -> bool:
	var from_env := OS.get_environment("CARDCHESS_ONLINE")
	if from_env != "":
		return from_env != "0"
	if OS.has_feature("editor"):
		return true
	return bool(ProjectSettings.get_setting("card_chess/online_enabled", true))


static func configured_url() -> String:
	var from_env := OS.get_environment("CARDCHESS_ROOM_SERVER")
	if from_env != "":
		return from_env.rstrip("/")
	if OS.has_feature("editor"):
		return DEFAULT_URL
	var from_project := String(ProjectSettings.get_setting("card_chess/room_server", ""))
	return (from_project if from_project != "" else DEFAULT_URL).rstrip("/")


## Where the relay lives (see tools/relay_server.py): CARDCHESS_RELAY_SERVER, then the project
## setting "card_chess/relay_server", then the room server's own address with http -> ws and
## https -> wss (a reverse proxy sends /relay to the relay port; see tools/DEPLOY.md).
static func configured_relay_url() -> String:
	var from_env := OS.get_environment("CARDCHESS_RELAY_SERVER")
	if from_env != "":
		return from_env.rstrip("/")
	var from_project := String(ProjectSettings.get_setting("card_chess/relay_server", ""))
	if from_project != "":
		return from_project.rstrip("/")
	var room_url := configured_url()
	if room_url == DEFAULT_URL:
		return DEFAULT_RELAY_URL
	if room_url.begins_with("https://"):
		return "wss://" + room_url.trim_prefix("https://")
	return "ws://" + room_url.trim_prefix("http://")


## The secret that lets this device's game open the relay for the room it created.
func room_token() -> String:
	return _token


## Codes are letters, typed any way round; stray spaces and dashes are ignored.
static func clean_code(text: String) -> String:
	var result := ""
	for character in text.to_upper():
		if character >= "A" and character <= "Z" or character >= "0" and character <= "9":
			result += character
	return result


func is_open() -> bool:
	return code != ""


## Opens a room for the match being hosted. Returns {ok, code} or {ok: false, reason, stale?}.
## `allow_lan` is false when the room is played through the relay: a room only this network could
## find would be no use there.
func create_room(game_id: String, port: int, local_ip: String, players: int, max_players: int, allow_lan: bool = true) -> Dictionary:
	var generation := _generation
	_game_id = game_id
	_port = port
	var answer := await _request(HTTPClient.METHOD_POST, "/rooms", {
		"game": game_id, "port": port, "local_ip": local_ip, "players": players, "max_players": max_players,
		"relay": not allow_lan,   # a relay room never reveals its host's addresses
	})
	if generation != _generation:
		# The lobby was left while we waited: don't leave a room open behind it.
		if answer.get("ok", false):
			_request(HTTPClient.METHOD_DELETE, "/rooms/%s" % answer["code"], {"token": answer["token"]})
		return {"ok": false, "stale": true, "reason": "Cancelled."}
	if not answer.get("ok", false):
		if not allow_lan:
			return {"ok": false, "reason": String(answer.get("reason", "Can't reach the room server."))}
		return _create_lan_room(players, max_players, String(answer.get("reason", "")))
	lan_only = false
	code = String(answer["code"])
	_token = String(answer["token"])
	_state = {"token": _token, "players": players, "max_players": max_players, "open": true}
	_heartbeat.start()
	return {"ok": true, "code": code}


## The room server is out of reach: open a room that players on this network (or this machine)
## can still find with its code. Returns {ok, code, lan: true}, or {ok: false, reason} if even that
## isn't possible.
func _create_lan_room(players: int, max_players: int, server_reason: String) -> Dictionary:
	var new_code := ""
	for _i in CODE_LENGTH:
		new_code += CODE_ALPHABET[randi() % CODE_ALPHABET.length()]
	if not lan.start_responding(new_code, _lan_info(players, max_players, true)):
		return {"ok": false, "reason": server_reason}
	code = new_code
	_token = ""
	lan_only = true
	return {"ok": true, "code": code, "lan": true}


func _lan_info(players: int, max_players: int, open: bool, watchable: bool = false, spectators: int = 0) -> Dictionary:
	return {"game": _game_id, "port": _port, "players": players, "max_players": max_players, "open": open,
		"watchable": watchable, "spectators": spectators}


## Tells the server how many players are in and whether the room still takes guests.
## A room whose match has started is `open = false`; `watchable` keeps its code working for spectators.
func update_room(players: int, max_players: int, open: bool = true, watchable: bool = false, spectators: int = 0) -> void:
	if not is_open():
		return
	if lan_only:
		lan.update_info(_lan_info(players, max_players, open, watchable, spectators))
		return
	_state = {"token": _token, "players": players, "max_players": max_players, "open": open,
		"watchable": watchable, "spectators": spectators}
	_send_update()


func close_room() -> void:
	_generation += 1
	_heartbeat.stop()
	lan.stop()
	if code != "" and not lan_only:
		_request(HTTPClient.METHOD_DELETE, "/rooms/%s" % code, {"token": _token})   # not awaited
	lan_only = false
	code = ""
	_token = ""
	_state = {}


## What a guest needs to connect: {ok, game, address, port, players, max_players, open}.
## The room server is asked first; if it doesn't know the code (or can't be reached) the local
## network is searched, so a room hosted without a server can still be joined.
## `as_spectator` asks to watch rather than play (see _check_joinable).
func lookup(room_code: String, as_spectator: bool = false) -> Dictionary:
	var cleaned := clean_code(room_code)
	if cleaned.length() != CODE_LENGTH:
		return {"ok": false, "reason": "Room codes are %d letters." % CODE_LENGTH}
	var answer := await _request(HTTPClient.METHOD_GET, "/rooms/%s" % cleaned, {})
	if answer.get("ok", false):
		var local_ip := String(answer.get("local_ip", ""))
		answer["address"] = local_ip if answer.get("same_network", false) and local_ip != "" else String(answer.get("public_ip", ""))
		return _check_joinable(answer, as_spectator)
	if not OS.has_feature("web"):   # a browser can't send UDP broadcasts
		var nearby := await lan.find_room(cleaned)
		if nearby.get("ok", false):
			return _check_joinable(nearby, as_spectator)
	if answer.get("status", 0) == 404:
		answer["reason"] = "No room with that code. Check it and try again."
	elif answer.get("status", 0) == 0:
		answer["reason"] = "No room with that code on this network, and the room server can't be reached (%s)." % server_url
	return answer


func _check_joinable(answer: Dictionary, as_spectator: bool = false) -> Dictionary:
	if as_spectator:
		# Anyone may watch a room that allows it, before or after the match starts.
		if bool(answer.get("watchable", false)) or bool(answer.get("open", true)):
			if int(answer.get("spectators", 0)) >= NetworkController.MAX_SPECTATORS:
				answer["ok"] = false
				answer["reason"] = "That room has all the spectators it takes."
			return answer
		answer["ok"] = false
		answer["reason"] = "That room doesn't allow spectators."
		return answer
	if not bool(answer.get("open", true)) or int(answer.get("players", 0)) >= int(answer.get("max_players", 99)):
		answer["ok"] = false
		answer["reason"] = "That room is full or already playing."
	return answer


func _send_update() -> void:
	if is_open():
		_request(HTTPClient.METHOD_POST, "/rooms/%s/update" % code, _state)   # not awaited


func _request(method: HTTPClient.Method, path: String, body: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT_SECONDS
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var error := http.request(server_url + path, headers, method, JSON.stringify(body) if method != HTTPClient.METHOD_GET else "")
	if error != OK:
		http.queue_free()
		return {"ok": false, "reason": "Can't reach the room server (%s)." % server_url}
	var result: Array = await http.request_completed
	http.queue_free()
	if int(result[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "reason": "Can't reach the room server (%s)." % server_url}
	var status := int(result[1])
	var parsed: Variant = JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())
	var data: Dictionary = parsed if parsed is Dictionary else {}
	data["status"] = status
	data["ok"] = status >= 200 and status < 300
	if not data["ok"] and not data.has("reason"):
		data["reason"] = String(data.get("error", "The room server said no (%d)." % status))
	return data
