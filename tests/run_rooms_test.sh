#!/bin/sh
# Room codes end to end: a host and a guest who joins with the code. Run twice:
#   1. with the room server running, 2. with the room server unreachable (the LAN fallback).
# Usage: tests/run_rooms_test.sh /path/to/godot
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
SERVER_PORT=8791
python3 tools/room_server.py --host 127.0.0.1 --port $SERVER_PORT > /tmp/room_server.log 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
sleep 1

run_pass() {
	LABEL="$1"; export CARDCHESS_ROOM_SERVER="$2"
	rm -f /tmp/room_code.txt
	"$GODOT" --headless --path . --script tests/test_rooms.gd -- host /tmp/room_code.txt > /tmp/rooms_host.log 2>&1 &
	HOST=$!
	sleep 2
	"$GODOT" --headless --path . --script tests/test_rooms.gd -- guest /tmp/room_code.txt > /tmp/rooms_guest.log 2>&1
	GUEST_STATUS=$?
	wait $HOST; HOST_STATUS=$?
	grep -h "FAIL\|SCRIPT ERROR" /tmp/rooms_host.log /tmp/rooms_guest.log | sed 's/^/  /'
	if [ $GUEST_STATUS -eq 0 ] && [ $HOST_STATUS -eq 0 ]; then echo "ROOM CODE TEST PASSED ($LABEL)"; else echo "ROOM CODE TEST FAILED ($LABEL)"; FAILED=1; fi
}

FAILED=0
run_pass "room server" "http://127.0.0.1:$SERVER_PORT"
run_pass "no room server, LAN fallback" "http://127.0.0.1:1"
exit $FAILED
