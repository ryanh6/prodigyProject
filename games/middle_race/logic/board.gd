class_name MiddleRaceBoard
extends RefCounted
## Owns racers, positions and finishing order. No UI or ability rules.
const Racer = preload("res://games/middle_race/logic/racer.gd")
const GOAL := 30
var racers: Array[Racer] = []
var finish_order: Array[int] = []


func reset(count: int) -> void:
	racers.clear()
	finish_order.clear()
	for seat in count:
		var racer := Racer.new()
		racer.avatar = seat
		racers.append(racer)


func is_active(seat: int) -> bool:
	return seat >= 0 and seat < racers.size() and not finish_order.has(seat)


func others(seat: int) -> Array[int]:
	var result: Array[int] = []
	for other in racers.size():
		if other != seat and is_active(other):
			result.append(other)
	return result


func racers_at(space: int, except: int) -> Array[int]:
	var result: Array[int] = []
	for seat in others(except):
		if racers[seat].position == space:
			result.append(seat)
	return result


func move_racer(seat: int, destination: int) -> int:
	if not is_active(seat):
		return 0
	var previous := racers[seat].position
	racers[seat].position = clampi(destination, 0, GOAL)
	var distance := racers[seat].position - previous
	if distance != 0 and racers[seat].position == GOAL:
		finish_order.append(seat)
	return distance


## Once every racer but one has finished, the last one is placed automatically.
## Returns false while two or more racers are still running.
func place_remaining_last() -> bool:
	if finish_order.size() < racers.size() - 1:
		return false
	for seat in racers.size():
		if not finish_order.has(seat):
			finish_order.append(seat)
	return true


func jump_destination(seat: int, card: int, direction: int) -> int:
	var destination := racers[seat].position
	var remaining := card
	while remaining > 0 and destination + direction >= 0 and destination + direction <= GOAL:
		destination += direction
		if destination in [0, GOAL] or racers_at(destination, seat).is_empty():
			remaining -= 1
	return destination


func racer_snapshots() -> Array:
	var states: Array = []
	for racer in racers:
		states.append(racer.snapshot(true))
	return states


func restore_racers(states: Array, placements: Array) -> void:
	racers.clear()
	for state in states:
		var racer := Racer.new()
		racer.restore(state)
		racers.append(racer)
	finish_order.assign(placements)
