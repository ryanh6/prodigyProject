extends SceneTree
## EventPlayer: the one queue every game screen plays its events through:
##   godot --headless --path . --script tests/test_event_player.gd

var failures := 0
var shown: Array = []
var gate_open := true

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _init() -> void:
	run.call_deferred()

# A handler that takes a moment per item, like an animation.
func slow_show(item: Variant) -> void:
	shown.append("start:%s" % str(item))
	await wait(0.05)
	shown.append("end:%s" % str(item))

# A handler that is not a coroutine at all.
func instant_show(item: Variant) -> void:
	shown.append(item)

func run() -> void:
	print("# items play one at a time, in order, and the player is busy meanwhile")
	var player := EventPlayer.new(slow_show)
	var idles := [0]
	player.idle.connect(func() -> void: idles[0] += 1)
	var started: Array = []
	player.item_started.connect(func(item: Variant) -> void: started.append(item))
	check(not player.is_busy(), "idle before anything is queued")
	player.enqueue(["a", "b", "c"])
	check(player.is_busy(), "busy as soon as items are queued")
	await wait(0.02)
	check(player.is_busy() and shown == ["start:a"], "the first item is showing alone (%s)" % str(shown))
	await wait(0.3)
	check(shown == ["start:a", "end:a", "start:b", "end:b", "start:c", "end:c"], "each item finishes before the next starts")
	check(not player.is_busy() and idles[0] == 1, "idle is announced once, after the last item")
	check(started == ["a", "b", "c"], "item_started announced every item in order (%s)" % str(started))

	print("# items added while playing join the end of the queue")
	shown.clear()
	player.enqueue(["x"])
	await wait(0.02)
	player.enqueue(["y"])
	player.enqueue_one("z")
	check(player.pending() == 2, "two wait behind the one showing")
	await wait(0.3)
	check(shown == ["start:x", "end:x", "start:y", "end:y", "start:z", "end:z"] and idles[0] == 2, "all three played, in order, one idle")

	print("# enqueue_one keeps an Array as a single item")
	shown.clear()
	var arrays := EventPlayer.new(instant_show)
	arrays.enqueue_one([1, 2])
	await wait(0.02)
	check(shown == [[1, 2]], "the array arrived whole (%s)" % str(shown))

	print("# a handler that is not a coroutine works too")
	shown.clear()
	var plain := EventPlayer.new(instant_show)
	plain.enqueue([1, 2, 3])
	check(shown == [1, 2, 3] and not plain.is_busy(), "plays immediately and ends not busy")

	print("# clear() drops what is waiting, but the item being shown finishes")
	shown.clear()
	idles[0] = 0
	player.enqueue(["p", "q", "r"])
	await wait(0.02)
	player.clear()
	check(player.is_busy() and player.pending() == 0, "still busy with p, nothing waiting")
	await wait(0.2)
	check(shown == ["start:p", "end:p"] and not player.is_busy() and idles[0] == 1, "only p was shown, then idle (%s)" % str(shown))
	player.enqueue(["s"])
	await wait(0.2)
	check(shown.slice(-2) == ["start:s", "end:s"], "the player works normally afterwards")

	print("# abandon() walks away from the item being shown")
	shown.clear()
	idles[0] = 0
	var generation_before := player.generation
	player.enqueue(["m", "n"])
	await wait(0.02)
	player.abandon()
	check(not player.is_busy() and player.pending() == 0 and player.generation == generation_before + 1, "not busy at once, queue emptied, generation moved on")
	player.enqueue(["new"])   # a fresh loop starts while the abandoned item is still finishing
	await wait(0.3)
	check(shown.has("start:new") and shown.has("end:new"), "items queued after abandon() play (%s)" % str(shown))
	check(not shown.has("start:n"), "the abandoned queue's next item never starts")
	check(idles[0] == 1 and not player.is_busy(), "idle fires once, for the new loop only (%d)" % idles[0])

	print("# a handler can tell it was abandoned")
	var seen_generation := [-1, -1]
	var probe_holder: Array = []
	var probe := func(_item: Variant) -> void:
		seen_generation[0] = probe_holder[0].generation
		await create_timer(0.05).timeout
		seen_generation[1] = probe_holder[0].generation
	var probed := EventPlayer.new(probe)
	probe_holder.append(probed)
	probed.enqueue_one("go")
	await wait(0.02)
	probed.abandon()
	await wait(0.1)
	check(seen_generation[1] == seen_generation[0] + 1, "generation changed under the running handler")

	print("\nFAILURES: %d" % failures)
	quit(failures)
