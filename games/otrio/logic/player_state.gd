class_name OtrioPlayer
extends RefCounted
## One Otrio player: the colour(s) they play, the rings of each colour still in their supply, their score, and what
## they scored on the board being played. With three or four players everyone has one colour; with two, each player
## plays two colours (as in the box rules), taking turns colour by colour.

## Rings of each size a colour starts a board with.
const RINGS_PER_SIZE := 3

var seat: int = 0
## The colours this player plays (one, or two in a two-player match).
var colours: Array[int] = []
## colour -> [small, medium, large] rings left in the supply.
var stock: Dictionary = {}
var score: int = 0
## Points scored on the current board (the round summary animates from score - round_gain).
var round_gain: int = 0


func _init(new_seat: int = 0, new_colours: Array = []) -> void:
	seat = new_seat
	colours.assign(new_colours)
	refill()


## A full supply for a fresh board.
func refill() -> void:
	stock = {}
	for colour in colours:
		stock[colour] = [RINGS_PER_SIZE, RINGS_PER_SIZE, RINGS_PER_SIZE]


func plays(colour: int) -> bool:
	return colours.has(colour)


func rings_left(colour: int, size: int) -> int:
	return int(stock[colour][size]) if stock.has(colour) else 0


## Every ring of `colour` still in the supply.
func total_left(colour: int) -> int:
	var total := 0
	for size in OtrioBoard.SIZES:
		total += rings_left(colour, size)
	return total


func take(colour: int, size: int) -> void:
	stock[colour][size] = rings_left(colour, size) - 1


func add_points(points: int) -> void:
	score += points
	round_gain += points


func to_dict() -> Dictionary:
	var saved_stock := {}
	for colour in stock:
		saved_stock[int(colour)] = (stock[colour] as Array).duplicate()
	return {"seat": seat, "colours": colours.duplicate(), "stock": saved_stock, "score": score, "round_gain": round_gain}


static func from_dict(data: Dictionary) -> OtrioPlayer:
	var player := OtrioPlayer.new(int(data["seat"]), Array(data["colours"]).map(func(c): return int(c)))
	player.stock = {}
	var saved: Dictionary = data["stock"]
	for colour in saved:
		player.stock[int(colour)] = Array(saved[colour]).map(func(n): return int(n))
	player.score = int(data["score"])
	player.round_gain = int(data["round_gain"])
	return player
