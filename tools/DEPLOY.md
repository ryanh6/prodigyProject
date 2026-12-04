# Putting Card Chess online

## How the pieces fit

There are only two things to host, and it helps to keep them apart in your head:

1. **The game itself** (the web build): a folder of static files, about 60 MB. Anyone can serve it:
   your own website, itch.io, or both. It does nothing on its own server-side; it runs in the player's browser.
2. **The room server** (`tools/room_server.py`): one small always-on program. It hands out the
   4-letter room codes and, through its built-in relay, carries the game messages between the
   players' browsers (browsers can't connect to each other directly). It needs a computer that is
   always on, a domain name, and HTTPS.

```
 player's browser  --loads the game from-->  your website  or  itch.io     (static files)
        |
        +--room codes + game messages-->  https://play.yourdomain.com      (the room server)
```

The game files can live anywhere, but **every copy of the game points at the same room server**. That
is what lets someone playing on itch.io join a room made by someone on your website.

The room server is tiny (it never runs the game; the host's browser is the game), so a basic
~$5/month VPS (Hetzner, DigitalOcean, Linode, ...) is plenty. It also can serve your website
files, so one VPS can do everything.

## Step by step

### 1. Get a server and a domain
- A small Linux VPS, and a domain (or a subdomain like `play.yourdomain.com`) whose DNS A record
  points at the VPS's IP address.

### 2. Run the room server on the VPS
```
pip install websockets
python3 tools/room_server.py --port 8787 --relay-port 8788 --trust-proxy \
    --allowed-origins "https://play.yourdomain.com,*.itch.zone,*.itch.io"
```
`--allowed-origins` says which websites may use the server from a browser. List your own site; add
the itch.io entries if you publish there (see "itch.io" below). Leave it out and any website can use
your server. To keep it running after you log out or reboot, run it under systemd (or Docker).

### 3. Put Caddy in front for HTTPS
A page loaded over `https` may only open `wss://` connections, so TLS is required. Caddy does it
automatically:
```
play.yourdomain.com {
    handle /rooms* { reverse_proxy 127.0.0.1:8787 }
    handle /health { reverse_proxy 127.0.0.1:8787 }
    handle /relay  { reverse_proxy 127.0.0.1:8788 }
    # the web build itself (optional: skip this if the game lives somewhere else):
    handle { root * /var/www/cardchess ; file_server }
}
```
Check it: open `https://play.yourdomain.com/health`. You should see `{"ok": true, "rooms": 0}`.

### 4. Tell the game where the server is
In `project.godot`:
```
[card_chess]
room_server="https://play.yourdomain.com"
```
The relay address is derived from it (https -> wss, path /relay). Override it with the project setting
`card_chess/relay_server` or the environment variable CARDCHESS_RELAY_SERVER if you need to.
Running from the Godot editor ignores this setting and uses a server on your own machine
(`python3 tools/room_server.py`), so development never touches the live server; set the environment
variable CARDCHESS_ROOM_SERVER to test against the real one.

### 5. Export the web build
Once: Editor > Manage Export Templates > download the templates for your exact Godot version.
Then:
```
tools/export_web.sh /path/to/godot        # writes build/web/ (refuses while room_server is still the placeholder)
python3 tools/serve_web.py                # try it at http://localhost:8000
python3 tools/room_server.py              # (another terminal) for online play while testing
```
The web preset is single-threaded, so it needs no special headers and works on any ordinary host. It
is about 60 MB uncompressed; Caddy compresses the .wasm automatically.

When you test the web build locally, the live server will (correctly) refuse `http://localhost:8000`
unless you add it: `--allowed-origins "...,http://localhost:8000"`.

### 6. Publish the files
**On your website:** copy the contents of `build/web/` to `/var/www/cardchess` on the VPS (the Caddy
example above serves it). Any other static host works too, as long as it allows a ~44 MB .wasm file.

**On itch.io:**
1. Zip the *contents* of `build/web/` (so `index.html` is at the top of the zip, not inside a folder).
2. New project > Kind of project: **HTML**. Upload the zip and tick **This file will be played in the browser**.
3. Set the embed size to 1280 x 720 and tick the fullscreen button option.
4. Publish as Draft first and test it. Open your browser's developer tools (Network tab) and look at
   the `Origin` of the requests to your server. Itch serves games from its own domains, so that
   origin must match one of your `--allowed-origins` entries (`*.itch.zone` and `*.itch.io` cover the
   usual ones). If the game says it can't reach the room server, the origin is the first thing to
   check; it may show as `null`, in which case add `null` to the list.

Updating later: re-export, then re-upload the new zip to itch.io and re-copy the folder to your site.
Players on an older cached copy can run into version mismatches in a room; a hard refresh fixes it.

## Safety limits built into the server
Everything below is on by default (tunables are at the top of `tools/limits.py`):
- room codes are generated with a cryptographically secure generator, and room secrets are 128-bit;
- looking up a room reveals nothing about the host's network address for relay rooms (everything
  played through the relay, which is all browser games);
- per network address: at most 8 open rooms, 10 new rooms a minute, 240 requests a minute, 20 relay
  connections, and 15 wrong room codes a minute (this is what makes guessing codes impractical);
- per connection: a cap on relay messages a second, which cuts off a flooding client;
- `--allowed-origins` restricts which websites can use the server from a browser. Desktop builds send
  no origin and are unaffected.

These stop casual abuse. They don't stop a large coordinated attack; for that, put Cloudflare or a
similar service in front. If many real players share one address (a school, an event), raise the
numbers in `limits.py`, or start the server with `--max-rooms-per-ip`.

## Direct (ENet) mode for desktop builds
Browsers always use the relay. Desktop builds do too by default; set `card_chess/use_relay=false` in
`project.godot` for direct ENet connections. Direct rooms can't hide the host's address from guests
(they have to connect to it), so only use that mode if you want it.

## Tests
```
python3 tests/test_server_limits.py       # no Godot needed: privacy, limits, origins, relay (pip install websockets)
tests/run_relay_test.sh /path/to/godot    # full games through the relay
tests/run_all.sh /path/to/godot --net     # everything
```
