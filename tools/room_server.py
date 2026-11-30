#!/usr/bin/env python3
"""Room-code server for Card Chess. Standard library only; run it anywhere players can reach.

    python3 tools/room_server.py [--host 0.0.0.0] [--port 8787] [--relay-port 8788]

A host's game registers a room here and gets a short code back. A guest types the code; the server
answers with where to connect. The server never carries game traffic: players still connect to the
host with ENet. It only remembers who is hosting what for as long as the host keeps it alive.

    POST   /rooms                {game, port, local_ip, max_players, players,
                                  relay}                                       -> {code, token}
    POST   /rooms/<code>/update  {token, players, max_players, open,
                                  watchable, spectators}                       -> {ok}
    GET    /rooms/<code>                                                       -> room info (404 if gone)
    DELETE /rooms/<code>         {token}                                       -> {ok}
    GET    /health                                                             -> {ok, rooms}

Behind a proxy or load balancer, start with --trust-proxy so the real address comes from
X-Forwarded-For (the last entry, which is the one your own proxy added).

A room created with relay=true is played through the WebSocket relay, so its host's addresses are
never stored in what a lookup returns. Only direct (ENet) rooms need to tell guests where the host is.

Abuse limits (tools/limits.py) are on by default: rooms and requests per address, lookups of codes
that don't exist, relay connections and message rates. --allowed-origins restricts which websites
may use the server from a browser, e.g.
    --allowed-origins "https://play.example.com,*.itch.zone,*.itch.io"
--no-limits turns the limits off (load tests only).

Browsers can't use ENet, so the same process also runs a WebSocket relay (tools/relay_server.py,
needs `pip install websockets`) on --relay-port (0 turns it off). Web players, and anyone who
can't open a port, play through it. See that file for the protocol.
"""
import argparse
import hmac
import json
import secrets
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import limits

# No 0/O, 1/I/L, 5/S, 2/Z: nothing that is easy to misread when said out loud.
ALPHABET = "ABCDEFGHJKMNPQRTUVWXY3469"
CODE_LENGTH = 4
ROOM_TTL = 45.0   # seconds a room survives without an update from its host
MAX_ROOMS = 5000
MAX_BODY = 4096
MAX_SPECTATORS = 16   # what one room takes; keep in step with NetworkController.MAX_SPECTATORS

rooms = {}
lock = threading.Lock()
trust_proxy = False
create_limiter = limits.RateLimiter(limits.CREATES_PER_MINUTE)
request_limiter = limits.RateLimiter(limits.REQUESTS_PER_MINUTE)


def now():
    return time.monotonic()


def purge():
    for code in [c for c, r in rooms.items() if now() - r["seen"] > ROOM_TTL]:
        del rooms[code]


def new_code():
    for _ in range(200):
        code = "".join(secrets.choice(ALPHABET) for _ in range(CODE_LENGTH))
        if code not in rooms:
            return code
    return None


def clean_int(value, low, high, default):
    try:
        return max(low, min(high, int(value)))
    except (TypeError, ValueError):
        return default


def token_matches(room, body):
    return hmac.compare_digest(str(room["token"]), str(body.get("token", "")))


class Handler(BaseHTTPRequestHandler):
    server_version = "CardChessRooms/1"
    timeout = 15   # seconds a connection may sit silent: stops slow-drip clients holding threads

    def log_message(self, fmt, *args):
        pass

    def client_ip(self):
        return limits.client_ip(self.headers.get("X-Forwarded-For", "") if trust_proxy else "", self.client_address[0])

    def send_cors(self):
        origin = self.headers.get("Origin", "")
        if not origin:
            return   # same-origin page or the desktop game: no CORS involved
        if limits.origin_allowed(origin):
            self.send_header("Access-Control-Allow-Origin", origin if limits.allowed_origins else "*")
            self.send_header("Vary", "Origin")

    def reply(self, status, body, retry_after=None):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        if retry_after is not None:
            self.send_header("Retry-After", str(retry_after))
        self.send_cors()
        self.end_headers()
        self.wfile.write(data)

    def too_many(self):
        self.reply(429, {"error": "Too many requests. Wait a moment and try again."}, retry_after=30)

    def gate(self):
        """Origin and request-rate checks every request passes first. True if it may go on."""
        if not limits.origin_allowed(self.headers.get("Origin", "")):
            self.reply(403, {"error": "This site isn't allowed to use the server."})
            return False
        if not request_limiter.allow(self.client_ip()):
            self.too_many()
            return False
        return True

    def read_json(self):
        length = clean_int(self.headers.get("Content-Length"), 0, MAX_BODY, 0)
        if length == 0:
            return {}
        try:
            body = json.loads(self.rfile.read(length))
            return body if isinstance(body, dict) else {}
        except ValueError:
            return {}

    def parts(self):
        return [p for p in self.path.split("?")[0].split("/") if p]

    def do_OPTIONS(self):
        if not limits.origin_allowed(self.headers.get("Origin", "")):
            return self.reply(403, {"error": "This site isn't allowed to use the server."})
        self.send_response(204)
        self.send_cors()
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()

    def do_GET(self):
        if not self.gate():
            return
        parts = self.parts()
        if parts == ["health"]:
            with lock:
                purge()
                return self.reply(200, {"ok": True, "rooms": len(rooms)})
        if len(parts) == 2 and parts[0] == "rooms":
            code = parts[1].upper()
            ip = self.client_ip()
            if not limits.miss_limiter.has_room(ip):
                return self.too_many()   # this address has been guessing codes
            with lock:
                purge()
                room = rooms.get(code)
                if room is None:
                    limits.miss_limiter.record(ip)
                    return self.reply(404, {"error": "No room with that code."})
                public = {k: room[k] for k in ("game", "players", "max_players", "open", "watchable", "spectators")}
                public["code"] = code
                public["relay"] = room["relay"]
                if not room["relay"]:
                    # Only a direct (ENet) room has to tell guests where its host is.
                    public["port"] = room["port"]
                    public["public_ip"] = room["public_ip"]
                    public["local_ip"] = room["local_ip"]
                    # Same public address as the host: they share a router, so use the host's LAN address.
                    public["same_network"] = room["public_ip"] == ip
                return self.reply(200, public)
        self.reply(404, {"error": "Not found."})

    def do_POST(self):
        if not self.gate():
            return
        parts = self.parts()
        body = self.read_json()
        if parts == ["rooms"]:
            game = str(body.get("game", ""))[:64]
            if not game:
                return self.reply(400, {"error": "Missing game."})
            ip = self.client_ip()
            if not create_limiter.allow(ip):
                return self.too_many()
            with lock:
                purge()
                if len(rooms) >= MAX_ROOMS:
                    return self.reply(503, {"error": "The server is full. Try again soon."})
                if limits.enabled and sum(1 for r in rooms.values() if r["public_ip"] == ip) >= limits.MAX_ROOMS_PER_IP:
                    return self.reply(429, {"error": "You already have several rooms open. Close one first."})
                code = new_code()
                if code is None:
                    return self.reply(503, {"error": "No free room codes."})
                token = secrets.token_hex(16)
                rooms[code] = {
                    "token": token, "seen": now(), "game": game,
                    "public_ip": ip, "local_ip": str(body.get("local_ip", ""))[:64], "relay": bool(body.get("relay", False)),
                    "port": clean_int(body.get("port"), 1024, 65535, 24567),
                    "max_players": clean_int(body.get("max_players"), 2, 64, 2),
                    "players": clean_int(body.get("players"), 1, 64, 1), "open": True,
                    "watchable": False, "spectators": 0,
                }
            return self.reply(200, {"code": code, "token": token})
        if len(parts) == 3 and parts[0] == "rooms" and parts[2] == "update":
            code = parts[1].upper()
            with lock:
                room = rooms.get(code)
                if room is None or not token_matches(room, body):
                    return self.reply(404, {"error": "Room closed."})
                room["seen"] = now()
                room["players"] = clean_int(body.get("players"), 1, 64, room["players"])
                room["max_players"] = clean_int(body.get("max_players"), 2, 64, room["max_players"])
                room["open"] = bool(body.get("open", True))
                # A room whose match has started stays listed so people can watch it.
                room["watchable"] = bool(body.get("watchable", False))
                room["spectators"] = clean_int(body.get("spectators"), 0, MAX_SPECTATORS, 0)
            return self.reply(200, {"ok": True})
        self.reply(404, {"error": "Not found."})

    def do_DELETE(self):
        if not self.gate():
            return
        parts = self.parts()
        body = self.read_json()
        if len(parts) == 2 and parts[0] == "rooms":
            code = parts[1].upper()
            with lock:
                room = rooms.get(code)
                if room is not None and token_matches(room, body):
                    del rooms[code]
            return self.reply(200, {"ok": True})
        self.reply(404, {"error": "Not found."})


def main():
    global trust_proxy
    parser = argparse.ArgumentParser(description="Room-code server for Card Chess")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--relay-port", type=int, default=8788, help="WebSocket relay for browsers (0 = off)")
    parser.add_argument("--trust-proxy", action="store_true", help="read the client address from X-Forwarded-For")
    parser.add_argument("--allowed-origins", default="", help='comma separated websites allowed to use the server from a browser, '
                        'e.g. "https://play.example.com,*.itch.zone,*.itch.io" (default: any)')
    parser.add_argument("--max-rooms-per-ip", type=int, default=limits.MAX_ROOMS_PER_IP)
    parser.add_argument("--no-limits", action="store_true", help="turn every abuse limit off (load tests only)")
    args = parser.parse_args()
    trust_proxy = args.trust_proxy
    limits.trust_proxy = args.trust_proxy
    limits.allowed_origins = limits.parse_origins(args.allowed_origins)
    limits.MAX_ROOMS_PER_IP = args.max_rooms_per_ip
    limits.enabled = not args.no_limits
    if args.allowed_origins == "":
        print("NOTE: no --allowed-origins given, so any website may use this server.", flush=True)
    if args.relay_port:
        import relay_server
        if relay_server.AVAILABLE:
            relay_server.start_in_thread(rooms, lock, args.host, args.relay_port)
        else:
            print("WARNING: `pip install websockets` to enable the browser relay (--relay-port).", flush=True)
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print("Room server on %s:%d" % (args.host, args.port), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
