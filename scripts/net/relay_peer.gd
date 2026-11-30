class_name RelayPeer
extends MultiplayerPeerExtension
## A multiplayer peer that talks to the room server's WebSocket relay (tools/relay_server.py)
## instead of straight to the other players. That is what lets a browser take part: a web page
## can't use ENet (UDP) and can't accept connections, but it can open a WebSocket.
##
## The game code doesn't notice. The host is peer 1 and guests are 2, 3, ... exactly as with
## ENet, so every @rpc in NetworkController works as it did. The relay only forwards bytes;
## the host's game is still the one true game.
##
## Wire format (binary frames): 4 bytes little-endian signed int + the packet.
##   host -> relay: the target peer (0 = everyone, N = peer N, -N = everyone but N)
##   relay -> us:   the sender's peer id
## Text frames are JSON control messages: welcome / joined / left (see relay_server.py).

## The relay connection ended (host: the room is gone; guest: nothing more will come).
signal relay_closed(reason: String)

const HOST_ID: int = 1
const MAX_PACKET: int = 1 << 20

var _socket := WebSocketPeer.new()
var _status: int = MultiplayerPeer.CONNECTION_DISCONNECTED
var _id: int = 0
var _server: bool = false
var _inbox: Array = []   # {from: int, data: PackedByteArray}
var _target: int = 0
var _refusing: bool = false
var _channel: int = 0
var _mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _peers: Dictionary = {}   # host: the guests that are connected
var _closed_reason: String = ""


## Host: opens the relay for a room made through the room server (its code and token).
func open_host(relay_url: String, code: String, token: String) -> Error:
	_server = true
	return _open("%s/relay?code=%s&token=%s&role=host" % [relay_url.rstrip("/"), code.uri_encode(), token.uri_encode()])


## Guest: joins the room with this code. `as_spectator` only changes what the relay is told.
func open_guest(relay_url: String, code: String, as_spectator: bool = false) -> Error:
	_server = false
	return _open("%s/relay?code=%s&role=%s" % [relay_url.rstrip("/"), code.uri_encode(), "spectator" if as_spectator else "player"])


func _open(url: String) -> Error:
	_socket.inbound_buffer_size = MAX_PACKET + 64
	_socket.outbound_buffer_size = MAX_PACKET + 64
	_socket.max_queued_packets = 4096
	var error := _socket.connect_to_url(url)
	if error != OK:
		return error
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	return OK


# --- MultiplayerPeerExtension -------------------------------------------------------

func _poll() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			while _socket.get_available_packet_count() > 0:
				var packet := _socket.get_packet()
				if _socket.was_string_packet():
					_on_control(packet.get_string_from_utf8())
				else:
					_on_data(packet)
		WebSocketPeer.STATE_CLOSED:
			if _closed_reason == "":
				_closed_reason = _socket.get_close_reason()
			_on_closed()


func _on_control(text: String) -> void:
	var message: Variant = JSON.parse_string(text)
	if not (message is Dictionary):
		return
	var peer_id := int(message.get("id", 0))
	match String(message.get("t", "")):
		"welcome":
			_id = peer_id
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			if not _server:
				peer_connected.emit(HOST_ID)
		"joined":
			if _server and not _peers.has(peer_id):
				_peers[peer_id] = true
				peer_connected.emit(peer_id)
		"left":
			if _server and _peers.has(peer_id):
				_peers.erase(peer_id)
				peer_disconnected.emit(peer_id)


func _on_data(packet: PackedByteArray) -> void:
	if packet.size() < 4:
		return
	_inbox.append({"from": packet.decode_s32(0), "data": packet.slice(4)})


func _on_closed() -> void:
	var was_connected := _status == MultiplayerPeer.CONNECTION_CONNECTED
	if _server:
		for peer_id in _peers.keys():
			peer_disconnected.emit(peer_id)
		_peers.clear()
	elif was_connected:
		peer_disconnected.emit(HOST_ID)
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	relay_closed.emit(_closed_reason)


func _get_packet_script() -> PackedByteArray:
	if _inbox.is_empty():
		return PackedByteArray()
	var item: Dictionary = _inbox.pop_front()
	return item["data"]


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNCONFIGURED
	var message := PackedByteArray()
	message.resize(4)
	message.encode_s32(0, _target if _server else HOST_ID)
	message.append_array(buffer)
	return _socket.send(message, WebSocketPeer.WRITE_MODE_BINARY)


func _get_available_packet_count() -> int:
	return _inbox.size()


func _get_max_packet_size() -> int:
	return MAX_PACKET


# SceneMultiplayer asks who sent the next packet *before* it takes the packet, so this only looks.
func _get_packet_peer() -> int:
	return int(_inbox[0]["from"]) if not _inbox.is_empty() else 0


func _get_packet_channel() -> int:
	return 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _set_target_peer(peer_id: int) -> void:
	_target = peer_id


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode as MultiplayerPeer.TransferMode


func _is_server() -> bool:
	return _server


func _is_server_relay_supported() -> bool:
	return false


func _get_unique_id() -> int:
	return HOST_ID if _server else _id


func _set_refuse_new_connections(enable: bool) -> void:
	_refusing = enable


func _is_refusing_new_connections() -> bool:
	return _refusing


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status as MultiplayerPeer.ConnectionStatus


func _disconnect_peer(peer_id: int, _force: bool) -> void:
	if _server:
		if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_socket.send_text(JSON.stringify({"t": "kick", "id": peer_id}))
	elif peer_id == HOST_ID:
		_socket.close(1000, "left")


func _close() -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_socket.close(1000, "left")
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_inbox.clear()
	_peers.clear()
