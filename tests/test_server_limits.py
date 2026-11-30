#!/usr/bin/env python3
"""Checks the room server's privacy and abuse protections without Godot.
Needs `pip install websockets`.   Usage: python3 tests/test_server_limits.py
Starts its own servers on ports 8851-8854 and stops them afterwards."""
import asyncio
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SERVER = os.path.join(ROOT, "tools", "room_server.py")
failures = 0


def check(condition, label):
    global failures
    print(("  ok    " if condition else "  FAIL  ") + label)
    if not condition:
        failures += 1


def call(base, method, path, body=None, origin=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(base + path, data=data, method=method, headers={"Content-Type": "application/json"})
    if origin:
        request.add_header("Origin", origin)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, json.loads(response.read() or b"{}"), dict(response.headers)
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or b"{}"), dict(error.headers)


def start(port, relay_port, *extra):
    process = subprocess.Popen([sys.executable, SERVER, "--host", "127.0.0.1", "--port", str(port),
                                "--relay-port", str(relay_port), *extra], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(50):
        try:
            call("http://127.0.0.1:%d" % port, "GET", "/health")
            return process
        except OSError:
            time.sleep(0.1)
    raise RuntimeError("server did not start")


def test_privacy_and_tokens():
    print("privacy and tokens")
    base = "http://127.0.0.1:8851"
    _, relay_room, _ = call(base, "POST", "/rooms", {"game": "g", "port": 0, "local_ip": "", "players": 1, "max_players": 2, "relay": True})
    _, direct_room, _ = call(base, "POST", "/rooms", {"game": "g", "port": 24567, "local_ip": "192.168.1.9", "players": 1, "max_players": 2})
    status, info, _ = call(base, "GET", "/rooms/" + relay_room["code"])
    check(status == 200 and info["relay"] is True, "relay room is found and flagged relay")
    check("public_ip" not in info and "local_ip" not in info and "same_network" not in info, "relay room does not reveal any address")
    _, info, _ = call(base, "GET", "/rooms/" + direct_room["code"])
    check(info.get("local_ip") == "192.168.1.9" and "public_ip" in info, "direct room still tells guests where its host is")
    check(len(relay_room["token"]) == 32 and relay_room["token"] != direct_room["token"], "tokens are 128-bit and distinct")
    status, _, _ = call(base, "DELETE", "/rooms/" + relay_room["code"], {"token": "wrong"})
    check(call(base, "GET", "/rooms/" + relay_room["code"])[0] == 200, "wrong token does not delete a room (%d)" % status)
    call(base, "DELETE", "/rooms/" + relay_room["code"], {"token": relay_room["token"]})
    check(call(base, "GET", "/rooms/" + relay_room["code"])[0] == 404, "right token deletes it")


def test_rate_limits():
    print("rate limits")
    base = "http://127.0.0.1:8852"
    codes = [call(base, "GET", "/rooms/ZZZ%d" % (i % 10))[0] for i in range(25)]
    check(codes[:15] == [404] * 15 and 429 in codes[15:], "guessing codes is cut off after 15 misses")
    _, room, _ = call("http://127.0.0.1:8853", "POST", "/rooms", {"game": "g"})
    base = "http://127.0.0.1:8853"
    results = [call(base, "POST", "/rooms", {"game": "g"})[0] for _ in range(12)]
    check(200 in results and 429 in results, "creating rooms is limited per address (%s)" % sorted(set(results)))


def test_origins():
    print("origins")
    base = "http://127.0.0.1:8854"
    status, _, headers = call(base, "GET", "/health", origin="https://play.example.com")
    check(status == 200 and headers.get("Access-Control-Allow-Origin") == "https://play.example.com", "your site is allowed and echoed back")
    status, _, headers = call(base, "GET", "/health", origin="https://abc123.itch.zone")
    check(status == 200 and "Access-Control-Allow-Origin" in headers, "an itch.zone subdomain is allowed")
    status, _, _ = call(base, "GET", "/health", origin="https://evil.example.net")
    check(status == 403, "another website is refused (%d)" % status)
    status, _, _ = call(base, "GET", "/health", origin="https://itch.zone.evil.net")
    check(status == 403, "a lookalike domain is refused (%d)" % status)
    status, _, _ = call(base, "GET", "/health")
    check(status == 200, "a request with no Origin (the desktop game) is allowed")


async def test_relay():
    print("relay")
    try:
        from websockets.asyncio.client import connect
        from websockets.exceptions import ConnectionClosed
    except ImportError:
        print("  skipped (pip install websockets)")
        return
    base = "http://127.0.0.1:8854"
    _, room, _ = call(base, "POST", "/rooms", {"game": "g", "relay": True, "max_players": 2})
    url = "ws://127.0.0.1:8864/relay?code=%s" % room["code"]
    async with connect(url + "&token=%s&role=host" % room["token"], max_queue=None) as host:
        check(json.loads(await host.recv())["t"] == "welcome", "host connects with the right token")
        async with connect(url + "&role=player") as guest:
            await guest.recv()
            check(json.loads(await host.recv())["t"] == "joined", "guest joins and the host is told")
            await guest.send(b"\x00\x00\x00\x00hello")
            message = await asyncio.wait_for(host.recv(), 3)
            check(message[4:] == b"hello", "guest packet reaches the host")
            for _ in range(400):   # far above the 200-message burst
                await guest.send(b"\x00\x00\x00\x00x")
            received = 0
            try:
                while True:
                    await asyncio.wait_for(host.recv(), 1.0)
                    received += 1
            except asyncio.TimeoutError:
                pass
            check(100 <= received < 300, "a guest flooding the relay is cut off (host got %d of 400)" % received)
    async def refused(extra, **options):
        """True if the relay closes the connection straight away (code 4000-4999)."""
        try:
            async with connect("ws://127.0.0.1:8864/relay?code=%s%s" % (room["code"], extra), **options) as connection:
                await asyncio.wait_for(connection.recv(), 3)
            return False
        except ConnectionClosed:
            return True
        except Exception:
            return False
    check(await refused("&token=nope&role=host"), "wrong host token is refused")
    check(await refused("&role=player", origin="https://evil.example.net"), "relay refuses another website")


def main():
    servers = [
        start(8851, 0),
        start(8852, 0),
        start(8853, 0),
        start(8854, 8864, "--allowed-origins", "https://play.example.com,*.itch.zone"),
    ]
    try:
        test_privacy_and_tokens()
        test_rate_limits()
        test_origins()
        asyncio.run(test_relay())
    finally:
        for server in servers:
            server.terminate()
    print("SERVER LIMITS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
