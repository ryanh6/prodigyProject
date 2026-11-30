class_name CardChessSim
extends RefCounted
## A small, fast copy of a Card Chess position for bots to search. It follows CardChessGame's rules
## exactly (moves, card rotation, capturing every piece, holding the enemy throne through one full
## enemy turn) but knows nothing about nodes, events or networking. A position is cheap to copy,
## and `after(move)` returns the next position instead of changing this one.
##
## A move is [from_cell, to_cell, hand_slot], cells numbered y * size + x.

const NONE: int = -1

## Per card (in CardLibrary order): {"offsets": Array[Vector2i], "jump": bool, "relative": bool}.
static var _cards: Array = []

var size: int = 5
var cells: PackedInt32Array = PackedInt32Array()   # NONE, or the owner (0/1) of the piece standing there
var hands: Array = [[0, 0], [0, 0]]                # card numbers (CardLibrary order), by hand slot
var waiting: int = 0
var current: int = 0
var claimant: int = NONE
var counts: Array = [0, 0]
## NONE while the round goes on, else the player who won it.
var winner: int = NONE


static func _ensure_cards() -> void:
	if not _cards.is_empty():
		return
	for card_id in CardLibrary.all_ids():
		var data: CardData = CardLibrary.get_card(card_id)
		_cards.append({
			"offsets": data.offsets.duplicate(),
			"jump": data.mode == CardData.MoveMode.JUMP_OVER,
			"relative": data.relative_to_owner,
		})


static func card_count() -> int:
	_ensure_cards()
	return _cards.size()


## How strong a card looks on its own: how many places it can reach, jumps counted a bit higher.
static func card_power(card: int) -> float:
	_ensure_cards()
	var info: Dictionary = _cards[card]
	return float(info["offsets"].size()) * (1.3 if info["jump"] else 1.0)


## The position of `game` (a CardChessGame) as it is now.
static func from_game(game: CardChessGame) -> CardChessSim:
	_ensure_cards()
	var sim := CardChessSim.new()
	sim.size = game.board.size
	sim.cells.resize(sim.size * sim.size)
	sim.cells.fill(NONE)
	sim.counts = [0, 0]
	for piece in game.board.all_pieces():
		sim.cells[piece.position.y * sim.size + piece.position.x] = piece.owner_id
		sim.counts[piece.owner_id] += 1
	var ids: Array[StringName] = CardLibrary.all_ids()
	for player in 2:
		var hand: Array = []
		for card_id in game.players[player].hand:
			hand.append(ids.find(card_id))
		while hand.size() < 2:
			hand.append(0)
		sim.hands[player] = hand
	sim.waiting = maxi(ids.find(game.waiting_card), 0)
	sim.current = game.current_player_id
	sim.claimant = game.throne_claimant_id
	return sim


func duplicate_position() -> CardChessSim:
	var copy := CardChessSim.new()
	copy.size = size
	copy.cells = cells.duplicate()
	copy.hands = [hands[0].duplicate(), hands[1].duplicate()]
	copy.waiting = waiting
	copy.current = current
	copy.claimant = claimant
	copy.counts = counts.duplicate()
	copy.winner = winner
	return copy


## The throne `player` must reach and hold (a cell number).
func goal_throne(player: int) -> int:
	@warning_ignore("integer_division")
	var column: int = size / 2
	return column if player == 0 else (size - 1) * size + column


func moves() -> Array:
	_ensure_cards()
	var result: Array = []
	var player: int = current
	for slot in 2:
		var info: Dictionary = _cards[hands[player][slot]]
		var offsets: Array = info["offsets"]
		var jump: bool = info["jump"]
		var flip: bool = info["relative"] and player == 1
		for from in cells.size():
			if cells[from] != player:
				continue
			var fx: int = from % size
			@warning_ignore("integer_division")
			var fy: int = from / size
			for offset in offsets:
				var dx: int = offset.x
				var dy: int = -offset.y if flip else offset.y
				var tx: int
				var ty: int
				if jump:
					var mx: int = fx + dx
					var my: int = fy + dy
					if mx < 0 or my < 0 or mx >= size or my >= size or cells[my * size + mx] == NONE:
						continue
					tx = fx + dx * 2
					ty = fy + dy * 2
				else:
					tx = fx + dx
					ty = fy + dy
				if tx < 0 or ty < 0 or tx >= size or ty >= size:
					continue
				var to: int = ty * size + tx
				if cells[to] != player:
					result.append([from, to, slot])
	return result


## The position after the player to move plays `move`.
func after(move: Array) -> CardChessSim:
	var next := duplicate_position()
	var player: int = current
	var other: int = 1 - player
	var from: int = move[0]
	var to: int = move[1]
	var slot: int = move[2]
	if next.cells[to] == other:
		next.counts[other] -= 1
	next.cells[to] = player
	next.cells[from] = NONE
	var used: int = next.hands[player][slot]
	next.hands[player][slot] = next.waiting
	next.waiting = used
	if next.counts[other] == 0:
		next.winner = player
		return next
	if next.claimant != NONE:
		if next.cells[next.goal_throne(next.claimant)] == next.claimant:
			next.winner = next.claimant
			return next
		next.claimant = NONE
	if to == next.goal_throne(player):
		next.claimant = player
	next.current = other
	return next


## How good the position is for `player`: bigger is better. Wins and losses are the search's business.
func score_for(player: int) -> float:
	var other: int = 1 - player
	var total: float = 100.0 * float(counts[player] - counts[other])
	total += _advance(player) - _advance(other)
	if claimant == player:
		total += 120.0
	elif claimant == other:
		total -= 120.0
	return total


## How far this player's pieces have come toward the enemy throne, and how close to its column.
func _advance(player: int) -> float:
	var goal: int = goal_throne(1 - player)
	var goal_x: int = goal % size
	var total: float = 0.0
	var best: float = 0.0
	for cell in cells.size():
		if cells[cell] != player:
			continue
		var cx: int = cell % size
		@warning_ignore("integer_division")
		var cy: int = cell / size
		var progress: float = float(size - 1 - cy) if player == 0 else float(cy)
		var closeness: float = progress * 3.0 - float(absi(cx - goal_x))
		total += closeness
		best = maxf(best, closeness)
	# The piece furthest along matters most: it is the one that wins the round.
	return total + best * 3.0
