#!/bin/sh
# The online tests again, but through the room server's WebSocket relay (what a browser uses):
# a smoke test of the lobby, then the scripted Card Chess game, a coin-toss game and a Black and
# White game (hidden tile numbers must not reach the other machine), each ending identical on
# both machines.  Needs `pip install websockets`.
# Usage: tests/run_relay_test.sh /path/to/godot
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
python3 tools/room_server.py --port 8787 --relay-port 8788 > /tmp/relay_server.log 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
sleep 1.5
ALL_OK=1

rm -f /tmp/cc_relay_code.txt
"$GODOT" --headless --path . --script tests/test_relay.gd -- host   > /tmp/relay_host.log 2>&1 &
HOST=$!
sleep 1.5
"$GODOT" --headless --path . --script tests/test_relay.gd -- client > /tmp/relay_client.log 2>&1 &
CLIENT=$!
wait $HOST; H=$?
wait $CLIENT; C=$?
grep -hE "FAIL|ERROR" /tmp/relay_host.log /tmp/relay_client.log | sed "s/^/  /"
if [ $H -eq 0 ] && [ $C -eq 0 ]; then echo "[lobby] ok   joined, ready, started through the relay"; else echo "[lobby] FAILED (host=$H client=$C)"; ALL_OK=0; fi

for MODE in classic bw; do
	rm -f /tmp/cc_relay_code.txt
	CC_TRANSPORT=relay "$GODOT" --headless --path . --script tests/test_net.gd -- host $MODE   > /tmp/net_host.log 2>&1 &
	HOST=$!
	sleep 1.5
	CC_TRANSPORT=relay "$GODOT" --headless --path . --script tests/test_net.gd -- client $MODE > /tmp/net_client.log 2>&1 &
	CLIENT=$!
	wait $HOST; H=$?
	wait $CLIENT; C=$?
	grep -hE "FAIL|SECOND" /tmp/net_host.log /tmp/net_client.log | sed "s/^/  /"
	H1=$(grep -h "RESULT" /tmp/net_host.log | sed 's/.*hash=//')
	C1=$(grep -h "RESULT" /tmp/net_client.log | sed 's/.*hash=//')
	if [ "$H1" = "$C1" ] && [ -n "$H1" ] && [ $H -eq 0 ] && [ $C -eq 0 ]; then
		echo "[$MODE] ok   both peers ended identical ($H1)"
	else
		echo "[$MODE] FAILED (host=$H client=$C hashes: '$H1' vs '$C1')"
		ALL_OK=0
	fi
done
[ $ALL_OK -eq 1 ] && echo "RELAY TEST PASSED" || { echo "RELAY TEST FAILED"; exit 1; }
