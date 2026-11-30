#!/bin/sh
# Runs every headless test: the framework's (tests/test_*.gd) and each game's own
# (games/<id>/tests/test_*.gd). A new game's tests are picked up automatically.
#
#   tests/run_all.sh /path/to/godot          # everything except the multi-process online tests
#   tests/run_all.sh /path/to/godot --net    # ...plus the online tests (direct connection, many players, room codes) (slower: starts several Godot processes)
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
"$GODOT" --headless --path . --import > /dev/null 2>&1   # builds the class cache; needed after adding scripts

FAILED=""
COUNT=0
for TEST in tests/test_*.gd games/*/tests/test_*.gd; do
	case "$TEST" in tests/test_net*.gd) continue ;; esac
	COUNT=$((COUNT + 1))
	OUT=$(timeout 300 "$GODOT" --headless --path . --script "$TEST" 2>&1)
	if echo "$OUT" | grep -q "^FAILURES: 0" && ! echo "$OUT" | grep -q "SCRIPT ERROR"; then
		echo "ok      $TEST"
	else
		echo "FAILED  $TEST"
		echo "$OUT" | grep -E "FAIL|SCRIPT ERROR|ERROR" | head -5 | sed 's/^/          /'
		FAILED="$FAILED $TEST"
	fi
done

if [ "$2" = "--net" ]; then
	for NET in tests/run_net_test.sh tests/run_net_players_test.sh tests/run_rooms_test.sh; do
		COUNT=$((COUNT + 1))
		if "$NET" "$GODOT" > /tmp/run_all_net.log 2>&1; then
			echo "ok      $NET"
		else
			echo "FAILED  $NET"; tail -5 /tmp/run_all_net.log | sed 's/^/          /'
			FAILED="$FAILED $NET"
		fi
	done
fi

# The room server's privacy and abuse limits (Python, no Godot; needs `pip install websockets`).
COUNT=$((COUNT + 1))
if python3 tests/test_server_limits.py > /tmp/run_all_limits.log 2>&1; then
	echo "ok      tests/test_server_limits.py"
else
	echo "FAILED  tests/test_server_limits.py"; tail -8 /tmp/run_all_limits.log | sed 's/^/          /'
	FAILED="$FAILED tests/test_server_limits.py"
fi

echo
if [ -z "$FAILED" ]; then echo "ALL $COUNT TEST FILES PASSED"; else echo "FAILED:$FAILED"; exit 1; fi
