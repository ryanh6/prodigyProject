"""WebSocket relay for Card Chess: lets browsers (which cannot use UDP/ENet) host and join rooms.

It runs inside tools/room_server.py (same process, shares its room table) on its own port:

    python3 tools/room_server.py --port 8787 --relay-port 8788

Needs the `websockets` package (pip install websockets); the room server itself still needs nothing.

How it works. The host's game is still the one true game. The relay only carries bytes:

    host  -> wss://.../relay?code=ABCD&token=<room token>&role=host
    guest -> wss://.../relay?code=ABCD&role=player      (or role=spectator)

The room (code + token) is created through the room server's HTTP API first, exactly as before;
the relay refuses a host whose token doesn't match, and guests for a room nobody is hosting.

Messages
    server -> client, text (JSON):  {"t":"welcome","id":N}     you are connected, your peer id is N
                                    {"t":"joined","id":N}      (host only) guest N arrived
                                    {"t":"left","id":N}        (host only) guest N left
    host -> server, text (JSON):    {"t":"kick","id":N}        disconnect guest N
    binary, both directions: 4 bytes little-endian signed int, then the packet.
        host -> relay: the target. 0 = every guest, N > 0 = guest N, N < 0 = every guest except -N.
        guest -> relay: ignored; a guest's packets always go to the host.
        relay -> client: the sender's peer id (the host is 1, guests are 2, 3, ...).

The host is peer 1, as in Godot's own multiplayer, so the game's RPC code is unchanged.
"""
import asyncio
import hmac
import json
import struct
import threading
from urllib.parse import parse_qs, urlsplit

import limits

try:
    from websockets.asyncio.server import serve
    from websockets.exceptions import ConnectionClosed
    AVAILABLE = True
except ImportError:  # the room server still works without the relay
    AVAILABLE = False

MAX_MESSAGE = 1 << 20      # bytes; a full snapshot of the biggest game is far below this
MAX_PEERS = 96             # guests + spectators in one room (players <= 64, spectators <= 16)
HOST_ID = 1

relays = {}                # code -> {"host": connection, "guests": {id: connection}, "next_id": int}
connections = {}           # client address -> how many relay connections it has open right now


def _control(kind, peer_id):
    return json.dumps({"t": kind, "id": peer_id})


async def _safe_send(connection, data):
    try:
        await connection.send(data)
    except ConnectionClosed:
        pass


async def _refuse(connection, code, reason):
    await connection.close(code, reason[:120])


async def _handle(connection, rooms, lock):
    headers = connection.request.headers
    peer = connection.remote_address[0] if connection.remote_address else ""
    ip = limits.client_ip(headers.get("X-Forwarded-For", ""), peer)
    if not limits.origin_allowed(headers.get("Origin", "")):
        return await _refuse(connection, 4003, "This site isn't allowed to use the server.")
    if limits.enabled and connections.get(ip, 0) >= limits.MAX_CONNECTIONS_PER_IP:
        return await _refuse(connection, 4008, "Too many connections from your network.")
    connections[ip] = connections.get(ip, 0) + 1
    try:
        await _serve(connection, rooms, lock, ip)
    finally:
        left = connections.get(ip, 1) - 1
        if left > 0:
            connections[ip] = left
        else:
            connections.pop(ip, None)


async def _serve(connection, rooms, lock, ip):
    split = urlsplit(connection.request.path)
    query = parse_qs(split.query)
    code = query.get("code", [""])[0].upper()
    token = query.get("token", [""])[0]
    role = query.get("role", ["player"])[0]
    if split.path != "/relay":
        return await _refuse(connection, 4004, "Not found.")
    if not limits.miss_limiter.has_room(ip):
        return await _refuse(connection, 4008, "Too many wrong room codes. Wait a minute.")
    with lock:
        room = rooms.get(code)
        room_token = room["token"] if room else None
    if room is None:
        limits.miss_limiter.record(ip)
        return await _refuse(connection, 4004, "No room with that code.")
    if role == "host":
        if not hmac.compare_digest(str(token), str(room_token)):
            limits.miss_limiter.record(ip)
            return await _refuse(connection, 4003, "Not your room.")
        if code in relays:
            return await _refuse(connection, 4009, "That room already has a host connected.")
        relay = {"host": connection, "guests": {}, "next_id": 2}
        relays[code] = relay
        await _safe_send(connection, _control("welcome", HOST_ID))
        try:
            await _host_loop(connection, relay)
        finally:
            if relays.get(code) is relay:
                del relays[code]
            for guest in list(relay["guests"].values()):
                await _refuse(guest, 4000, "The host left.")
        return
    relay = relays.get(code)
    if relay is None:
        return await _refuse(connection, 4001, "The host isn't connected yet. Try again in a moment.")
    if len(relay["guests"]) >= MAX_PEERS:
        return await _refuse(connection, 4002, "That room is full.")
    peer_id = relay["next_id"]
    relay["next_id"] += 1
    relay["guests"][peer_id] = connection
    await _safe_send(connection, _control("welcome", peer_id))
    await _safe_send(relay["host"], _control("joined", peer_id))
    bucket = limits.TokenBucket(limits.GUEST_MSG_RATE, limits.GUEST_MSG_BURST)
    try:
        async for message in connection:
            if not bucket.take():
                await _refuse(connection, 4008, "Sending too fast.")
                break
            if isinstance(message, bytes) and len(message) >= 4:
                # A guest can only talk to the host: no spoofing other guests, no broadcasts.
                await _safe_send(relay["host"], struct.pack("<i", peer_id) + message[4:])
    except ConnectionClosed:
        pass
    finally:
        relay["guests"].pop(peer_id, None)
        await _safe_send(relay["host"], _control("left", peer_id))


async def _host_loop(connection, relay):
    bucket = limits.TokenBucket(limits.HOST_MSG_RATE, limits.HOST_MSG_BURST)
    try:
        async for message in connection:
            if not bucket.take():
                await _refuse(connection, 4008, "Sending too fast.")
                break
            if isinstance(message, str):
                try:
                    data = json.loads(message)
                except ValueError:
                    continue
                if data.get("t") == "kick":
                    guest = relay["guests"].get(data.get("id"))
                    if guest is not None:
                        await _refuse(guest, 4000, "Removed by the host.")
                continue
            if len(message) < 4:
                continue
            target = struct.unpack("<i", message[:4])[0]
            out = struct.pack("<i", HOST_ID) + message[4:]
            if target == 0:
                recipients = list(relay["guests"].values())
            elif target > 0:
                guest = relay["guests"].get(target)
                recipients = [guest] if guest is not None else []
            else:
                recipients = [c for i, c in relay["guests"].items() if i != -target]
            for guest in recipients:
                await _safe_send(guest, out)
    except ConnectionClosed:
        pass


def run(rooms, lock, host, port):
    """Serves the relay forever (call from its own thread)."""
    async def main():
        async def handler(connection):
            await _handle(connection, rooms, lock)
        async with serve(handler, host, port, max_size=MAX_MESSAGE, ping_interval=20, ping_timeout=20):
            print("Relay on %s:%d" % (host, port), flush=True)
            await asyncio.get_running_loop().create_future()
    asyncio.run(main())


def start_in_thread(rooms, lock, host, port):
    thread = threading.Thread(target=run, args=(rooms, lock, host, port), daemon=True)
    thread.start()
    return thread
