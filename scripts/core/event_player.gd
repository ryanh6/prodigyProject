class_name EventPlayer
extends RefCounted
## Plays a game's events one at a time, in order. A game screen hands it the events a controller
## delivers and a function that shows one event (which may `await` animations); the player does
## the rest: queueing, "busy" while something is playing, and what happens when the state is
## replaced under it (a resync).
##
## Every screen needed this and wrote it by hand. Having it in one place means:
##   * "is the table busy?" has one answer, used to lock input while animations run;
##   * the stream of events passes through one point, so a replay viewer, a spectator or a bot
##     can listen to `item_started` (or feed the same player recorded events) without touching
##     any game's screen;
##   * a future fast-forward only has to change `Motion.speed_scale`.
##
## Typical use inside a game screen:
##
##     var _player := EventPlayer.new(_play)
##     func bind(...): _player.idle.connect(_sync_all); controller.events_received.connect(_player.enqueue)
##     func _play(event: Dictionary) -> void: ...   # may await
##     func _on_state_replaced(): _player.clear()
##
## Items are whatever the screen likes (usually one event Dictionary each).

## Nothing is playing or waiting any more (the last item finished).
signal idle
## An item is about to be shown. A recorder, spectator view or sound system can listen here.
signal item_started(item: Variant)

## Increases every time `abandon()` is called. A handler that awaits can remember the value it
## started with and stop when it has changed:
##     var generation := player.generation
##     await something()
##     if generation != player.generation: return
var generation: int = 0

var _show: Callable
var _queue: Array = []
var _busy: bool = false


## `show` is called with each item, and may be a coroutine (it is awaited).
func _init(show: Callable) -> void:
	_show = show


## Adds items to the end of the queue and starts playing if nothing is.
func enqueue(items: Array) -> void:
	_queue.append_array(items)
	_start()


## Adds one item (which may itself be an Array or any value) and starts playing if nothing is.
func enqueue_one(item: Variant) -> void:
	_queue.append(item)
	_start()


## True from when the first item starts until the last one has finished.
func is_busy() -> bool:
	return _busy


## How many items are waiting (not counting the one being shown).
func pending() -> int:
	return _queue.size()


## Drops the items that are waiting. The one being shown finishes normally, and anything
## enqueued afterwards plays after it. Use this when the next thing that happens is a redraw
## from the model.
func clear() -> void:
	_queue.clear()


## Drops the waiting items AND walks away from the one being shown: the player is not busy any
## more, and the loop that was running stops as soon as that item's handler returns (nothing more
## is shown from it, and `idle` is not emitted for it). Use this when whatever was playing can no
## longer be completed (its nodes are gone). Handlers that await should compare `generation`.
func abandon() -> void:
	generation += 1
	_queue.clear()
	_busy = false


func _start() -> void:
	if not _busy:
		_run()


func _run() -> void:
	_busy = true
	var started_in := generation
	while not _queue.is_empty():
		var item: Variant = _queue.pop_front()
		item_started.emit(item)
		await _show.call(item)
		if started_in != generation:
			return   # abandoned while that item played: a newer loop owns the player now
	_busy = false
	idle.emit()
