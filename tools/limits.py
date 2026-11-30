"""Abuse protection shared by room_server.py and relay_server.py. Standard library only.

Everything here is a tunable module setting that room_server.py's command line can change
(see its --help). `enabled = False` (the --no-limits flag) switches every limit off, for load tests.

What it protects against, and what it doesn't: these limits make it expensive to fill the room
table, flood a room, or guess room codes one lookup at a time. They don't stop a large, distributed
attacker; put the server behind a proxy or CDN that does (Caddy, Cloudflare, ...) if it ever matters.
"""
import threading
import time
from collections import deque
from urllib.parse import urlsplit

enabled = True
trust_proxy = False

# Browser origins allowed to talk to the server. Empty = any origin (fine for development).
# Entries: an exact origin ("https://play.example.com"), a subdomain wildcard ("*.itch.zone", https
# only), or the word "null" (some sandboxed iframes send that as their origin).
# Requests with no Origin header (the desktop game, tools like curl) are never browsers, so they pass.
allowed_origins = []

# Per client address.
MAX_ROOMS_PER_IP = 8            # rooms one address may host at once
CREATES_PER_MINUTE = 10         # new rooms
REQUESTS_PER_MINUTE = 240       # every HTTP request (a host's heartbeat is ~5 a minute)
MISSES_PER_MINUTE = 15          # lookups of a code that doesn't exist, by HTTP or relay: stops code guessing
MAX_CONNECTIONS_PER_IP = 20     # simultaneous relay connections

# Per relay connection (token bucket: sustained rate per second, and how big a burst is let through).
GUEST_MSG_RATE, GUEST_MSG_BURST = 60, 200
HOST_MSG_RATE, HOST_MSG_BURST = 400, 1200


class RateLimiter:
    """At most `count` events per `seconds` for each key (sliding window). Thread safe."""

    def __init__(self, count, seconds=60.0):
        self.count = count
        self.seconds = seconds
        self._events = {}
        self._lock = threading.Lock()
        self._last_sweep = time.monotonic()

    def _fresh(self, key, now):
        events = self._events.setdefault(key, deque())
        while events and now - events[0] > self.seconds:
            events.popleft()
        return events

    def _sweep(self, now):
        if now - self._last_sweep < 60:
            return
        self._last_sweep = now
        for key in [k for k, e in self._events.items() if not e or now - e[-1] > self.seconds]:
            del self._events[key]

    def allow(self, key):
        """Counts one event; False if the key is over the limit (and then the event isn't counted)."""
        if not enabled:
            return True
        now = time.monotonic()
        with self._lock:
            self._sweep(now)
            events = self._fresh(key, now)
            if len(events) >= self.count:
                return False
            events.append(now)
            return True

    def has_room(self, key):
        """True if the key could still do one more, without counting anything."""
        if not enabled:
            return True
        now = time.monotonic()
        with self._lock:
            return len(self._fresh(key, now)) < self.count

    def record(self, key):
        """Counts one event without checking (pair with has_room)."""
        if not enabled:
            return
        now = time.monotonic()
        with self._lock:
            self._sweep(now)
            self._fresh(key, now).append(now)


class TokenBucket:
    """Per-connection message limiter. Not thread safe: one connection, one task."""

    def __init__(self, rate, burst):
        self.rate = float(rate)
        self.burst = float(burst)
        self.tokens = float(burst)
        self.stamp = time.monotonic()

    def take(self):
        if not enabled:
            return True
        now = time.monotonic()
        self.tokens = min(self.burst, self.tokens + (now - self.stamp) * self.rate)
        self.stamp = now
        if self.tokens < 1.0:
            return False
        self.tokens -= 1.0
        return True


# Shared so a guess at a room code costs the same whether it arrives over HTTP or the relay.
miss_limiter = RateLimiter(MISSES_PER_MINUTE)


def client_ip(forwarded_for, peer_address):
    """The caller's address. Behind a trusted proxy that is the LAST X-Forwarded-For entry, the one
    our own proxy added; earlier entries are whatever the client claimed."""
    if trust_proxy and forwarded_for:
        last = forwarded_for.split(",")[-1].strip()
        if last:
            return last
    return peer_address


def parse_origins(text):
    return [part.strip().lower() for part in (text or "").split(",") if part.strip()]


def origin_allowed(origin, patterns=None):
    """True if a browser page from `origin` may use this server."""
    patterns = allowed_origins if patterns is None else patterns
    if not patterns or not origin:
        return True
    origin = origin.strip().lower().rstrip("/")
    for pattern in patterns:
        if pattern == origin:
            return True
        if pattern.startswith("*."):
            parts = urlsplit(origin)
            if parts.scheme == "https" and parts.hostname and parts.hostname.endswith(pattern[1:]):
                return True
    return False
