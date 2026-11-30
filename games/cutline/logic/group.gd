class_name CutlineGroup
extends RefCounted
## One of the four groups (A-D) in Cutline: a limit on the total value that may be *counted* and a limit
## on how many cards may be *placed*. Players drop cards in during the draft; when the round ends the
## group is resolved (see resolve_entries) and every placed card is either registered or discarded.
##
## An entry is a plain Dictionary: {"seat", "value", "order", "registered", "points"}.
##   order       the global placement number in the round (0 = first card placed). It breaks ties
##               between equal values: the card placed first is counted first.
##   registered  only meaningful once resolved.
##   points      what the card earned (0 when discarded), only meaningful once resolved.

const NAMES: Array[String] = ["A", "B", "C", "D"]

var index: int = 0
## The most the counted cards may add up to.
var limit: int = 0
## The most cards that may be placed here.
var capacity: int = 0
var entries: Array = []
var resolved: bool = false


func _init(new_index: int = 0, new_limit: int = 0, new_capacity: int = 0) -> void:
	index = new_index
	limit = new_limit
	capacity = new_capacity


func group_name() -> String:
	return NAMES[index] if index >= 0 and index < NAMES.size() else str(index + 1)


func is_full() -> bool:
	return entries.size() >= capacity


func free_slots() -> int:
	return maxi(capacity - entries.size(), 0)


## The sum of every card placed, counted or not.
func placed_total() -> int:
	var total := 0
	for entry in entries:
		total += int(entry["value"])
	return total


## The sum of the cards that were registered (only after resolve()).
func registered_total() -> int:
	var total := 0
	for entry in entries:
		if bool(entry["registered"]):
			total += int(entry["value"])
	return total


func add(seat: int, value: int, order: int) -> void:
	entries.append({"seat": seat, "value": value, "order": order, "registered": false, "points": 0})


## Counts the cards: highest value first, equal values in the order they were placed. A card that
## would take the running total past the limit is discarded and the next one is tried; it never
## stops the count. `points_for` is Callable(value) -> int. Returns the entries in counting order.
func resolve(points_for: Callable) -> Array:
	var counted := resolve_entries(entries, limit)
	var order: Array = counted["order"]
	var registered: Array = counted["registered"]
	for position in entries.size():
		var entry: Dictionary = entries[position]
		entry["registered"] = bool(registered[position])
		entry["points"] = int(points_for.call(int(entry["value"]))) if entry["registered"] else 0
	resolved = true
	return counting_order()


## The entries in counting order: highest value first, then earliest placed.
func counting_order() -> Array:
	var indexes: Array = resolve_entries(entries, limit)["order"]
	var result: Array = []
	for position in indexes:
		result.append(entries[int(position)])
	return result


## Pure function (the bots use it to look ahead). `cards` is an Array of {"value", "order"}
## Dictionaries (extra keys are ignored). Returns
##   {"order": positions into `cards` in counting order,
##    "registered": a bool per position in `cards`,
##    "total": the sum of the registered cards}
static func resolve_entries(cards: Array, limit_value: int) -> Dictionary:
	var order: Array = []
	for position in cards.size():
		order.append(position)
	order.sort_custom(func(a: int, b: int) -> bool:
		var card_a: Dictionary = cards[a]
		var card_b: Dictionary = cards[b]
		if int(card_a["value"]) != int(card_b["value"]):
			return int(card_a["value"]) > int(card_b["value"])
		return int(card_a["order"]) < int(card_b["order"]))
	var registered: Array = []
	registered.resize(cards.size())
	registered.fill(false)
	var total := 0
	for position in order:
		var value: int = int(cards[position]["value"])
		if total + value <= limit_value:
			total += value
			registered[position] = true
	return {"order": order, "registered": registered, "total": total}


func to_dict() -> Dictionary:
	var copied: Array = []
	for entry in entries:
		copied.append((entry as Dictionary).duplicate())
	return {"index": index, "limit": limit, "capacity": capacity, "entries": copied, "resolved": resolved}


static func from_dict(data: Dictionary) -> CutlineGroup:
	var group := CutlineGroup.new(int(data["index"]), int(data["limit"]), int(data["capacity"]))
	group.resolved = bool(data["resolved"])
	for entry in data["entries"]:
		group.entries.append({
			"seat": int(entry["seat"]), "value": int(entry["value"]), "order": int(entry["order"]),
			"registered": bool(entry["registered"]), "points": int(entry["points"]),
		})
	return group
