#!/bin/sh
# Starts a host and a guest process on loopback and compares what they end up with.
# Runs the scripted Card Chess game, two coin-toss games, and a Black and White game
# that checks the hidden tile numbers never reach the other machine.
# Usage: tests/run_net_test.sh /path/to/godot
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
ALL_OK=1
for MODE in classic coin coin bw; do
	"$GODOT" --headless --path . --script tests/test_net.gd -- host $MODE   > /tmp/net_host.log 2>&1 &
	HOST=$!
	sleep 1.5
	"$GODOT" --headless --path . --script tests/test_net.gd -- client $MODE > /tmp/net_client.log 2>&1 &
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
[ $ALL_OK -eq 1 ] && echo "NET TEST PASSED" || { echo "NET TEST FAILED"; exit 1; }
