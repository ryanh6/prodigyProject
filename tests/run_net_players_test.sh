#!/bin/sh
# Hosts a many-player match with one process per player and checks that every
# peer ends with the identical game and that each got its own player id.
# Usage: tests/run_net_players_test.sh /path/to/godot [players ...]
#   default scenarios: 3 players, 6 players, and "asked for 5, started with 3".
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
ALL_OK=1

run_case() {   # expected joining label
	EXPECTED=$1; JOINING=$2; LABEL=$3
	PLAYERS=$((JOINING + 1))
	[ "$JOINING" -ge $((EXPECTED - 1)) ] && PLAYERS=$EXPECTED
	rm -f /tmp/netp_*.log
	"$GODOT" --headless --path . --script tests/test_net_players.gd -- host $EXPECTED $JOINING > /tmp/netp_0.log 2>&1 &
	PIDS="$!"
	sleep 1.5
	I=1
	while [ $I -le $JOINING ]; do
		"$GODOT" --headless --path . --script tests/test_net_players.gd -- guest $((I - 1)) $PLAYERS > /tmp/netp_$I.log 2>&1 &
		PIDS="$PIDS $!"
		I=$((I + 1))
	done
	STATUS=0
	for P in $PIDS; do wait $P || STATUS=1; done
	grep -h "FAIL " /tmp/netp_*.log | sed "s/^/  /"
	HASHES=$(grep -h "RESULT" /tmp/netp_*.log | sed 's/.*hash=\([0-9-]*\).*/\1/' | sort -u | wc -l)
	RESULTS=$(grep -h "RESULT" /tmp/netp_*.log | wc -l)
	IDS=$(grep -h "PLAYERID" /tmp/netp_*.log | sed 's/.*PLAYERID \([0-9]*\) of.*/\1/' | sort -n | tr '\n' ' ')
	WANT=$(seq -s ' ' 0 $((PLAYERS - 1)))
	if [ $STATUS -eq 0 ] && [ "$HASHES" = "1" ] && [ "$RESULTS" = "$PLAYERS" ] && [ "$(echo $IDS)" = "$WANT" ]; then
		echo "[$LABEL] ok   $PLAYERS peers ended identical, player ids: $IDS"
	else
		echo "[$LABEL] FAILED (status=$STATUS distinct hashes=$HASHES results=$RESULTS/$PLAYERS ids='$IDS' want='$WANT')"
		ALL_OK=0
	fi
}

run_case 3 2 "3 players"
run_case 6 5 "6 players"
run_case 5 2 "asked for 5, host pressed Start Now with 3"
[ -n "$2" ] && run_case "$2" $(($2 - 1)) "$2 players"
[ $ALL_OK -eq 1 ] && echo "MULTI-PLAYER NET TEST PASSED" || { echo "MULTI-PLAYER NET TEST FAILED"; exit 1; }
