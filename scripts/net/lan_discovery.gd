class_name LanDiscovery
extends Node
## Room codes without a room server, for players on the same network (or two copies on one machine).
##
## The host listens on a UDP port and answers "who has room ABCD?" questions. A guest shouts that
## question to the whole network (and to this machine) and takes the first answer. The answer
## carries what the room server would have said: game, port and how full the room is. The guest
## takes the host's address from the packet itself.
##
## This is the fallback RoomService uses when the room server can't be reached. It never leaves the
## local network: friends on the internet still need the room server (tools/room_server.py).

const PORT: int = 24566
const QUERY: String = "cc_room_query"
const REPLY: String = "cc_room_reply"
const RETRY_SECONDS: float = 0.4
const SEARCH_SECONDS: float = 2.0

var _responder: PacketPeerUDP
var _code: String = ""
var _info: Dictionary = {}


func _process(_delta: float) -> void:
	if _responder == null:
		return
	while _responder.get_available_packet_count() > 0:
		var text := _responder.get_packet().get_string_from_utf8()
		var from_ip := _responder.get_packet_ip()
		var from_port := _responder.get_packet_port()
		var parsed: Variant = JSON.parse_string(text)
		if not (parsed is Dictionary) or parsed.get("t", "") != QUERY:
			continue
		if String(parsed.get("code", "")) != _code:
			continue
		_responder.set_dest_address(from_ip, from_port)
		_responder.put_packet(_reply_bytes())


## Host: starts answering questions about `code`. `info` is {game, port, players, max_players, open}.
## False if the port is taken (for instance a second copy of the game on this machine is already
## answering); the room then simply can't be found by LAN guests.
func start_responding(code: String, info: Dictionary) -> bool:
	stop()
	var socket := PacketPeerUDP.new()
	if socket.bind(PORT, "*") != OK:
		return false
	_responder = socket
	_code = code
	_info = info.duplicate()
	return true


func update_info(info: Dictionary) -> void:
	_info = info.duplicate()


func stop() -> void:
	if _responder != null:
		_responder.close()
	_responder = null
	_code = ""
	_info = {}


func is_responding() -> bool:
	return _responder != null


func _reply_bytes() -> PackedByteArray:
	var reply := _info.duplicate()
	reply["t"] = REPLY
	reply["code"] = _code
	return JSON.stringify(reply).to_utf8_buffer()


## Guest: looks for the room called `code` for a couple of seconds. Returns
## {ok: true, game, address, port, players, max_players, open} or {ok: false}.
func find_room(code: String) -> Dictionary:
	var socket := PacketPeerUDP.new()
	socket.set_broadcast_enabled(true)
	var question := JSON.stringify({"t": QUERY, "code": code}).to_utf8_buffer()
	var targets := _targets()
	var waited := 0.0
	var next_send := 0.0
	while waited < SEARCH_SECONDS:
		if waited >= next_send:
			for target in targets:
				socket.set_dest_address(target, PORT)
				socket.put_packet(question)
			next_send += RETRY_SECONDS
		while socket.get_available_packet_count() > 0:
			var parsed: Variant = JSON.parse_string(socket.get_packet().get_string_from_utf8())
			var from_ip := socket.get_packet_ip()
			if parsed is Dictionary and parsed.get("t", "") == REPLY and String(parsed.get("code", "")) == code:
				socket.close()
				parsed["ok"] = true
				parsed["address"] = from_ip
				return parsed
		await get_tree().create_timer(0.05).timeout
		waited += 0.05
	socket.close()
	return {"ok": false}


## Where to ask: this machine, the whole network, and each local /24 network's broadcast address
## (some routers drop the all-ones broadcast).
static func _targets() -> PackedStringArray:
	var targets := PackedStringArray(["127.0.0.1", "255.255.255.255"])
	for address in IP.get_local_addresses():
		if address.count(".") == 3 and not address.contains(":") and not address.begins_with("127."):
			var parts := address.split(".")
			var broadcast := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
			if not targets.has(broadcast):
				targets.append(broadcast)
	return targets
