class_name OtrioBot
extends BotBrain
## Plays Otrio. Nothing is hidden, so a bot sees what everyone sees: the board and every supply.
##
## Every legal ring (cell and size) is scored:
##   * the points it scores now (lines it completes);
##   * what it leaves the next colours: the most points each could score on their turn (a ring that fills the slot
##     another colour needed is a block);
##   * lines it sets up for itself (two of its cells in a line whose third cell still has a free slot it can fill);
##   * the centre and the corners are on more lines; large rings are the scarcest slots to fight over.
##
##   EASY    a random legal ring, but it takes a point when one is lying there half the time.
##   MEDIUM  scores now, blocks the colour that plays next, sets up lines; a little noise.
##   HARD    weighs every colour still to play before its next turn, and never plays a worse idea.

const POINT := 100.0
const BLOCK_NEXT := 70.0
const BLOCK_LATER := 30.0
const SETUP := 9.0
## Lines through each cell (centre 4, corners 3, edges 2): a cell on more lines is worth more.
const CELL_WEIGHT := 1.5


func next_actor(logic: GameLogic, bot_seats: Array) -> int:
	var game := logic as OtrioGame
	var seat := game.current_player()
	return seat if seat >= 0 and bot_seats.has(seat) else -1


func think_seconds(_logic: GameLogic, _seat: int) -> float:
	return rng.randf_range(0.6, 1.2)


func choose(logic: GameLogic, seat: int) -> Dictionary:
	var game := logic as OtrioGame
	var colour := game.current_colour()
	var moves := game.legal_moves(colour)
	if moves.is_empty() or game.owner_of(colour) != seat:
		return {}
	var picked: Array = moves[rng.randi() % moves.size()]
	if level == Level.EASY:
		if rng.randf() < 0.5:
			for move: Array in moves:
				if not game.board.lines_completed_by(int(move[0]), colour).is_empty():
					picked = move
					break
	else:
		var best := -INF
		for move: Array in moves:
			var value := evaluate(game, colour, int(move[0]), int(move[1]))
			if level == Level.MEDIUM:
				value += rng.randf() * 12.0
			else:
				value += rng.randf() * 0.01   # ties broken at random
			if value > best:
				best = value
				picked = move
	return {"type": "place", "player": seat, "cell": int(picked[0]), "size": int(picked[1])}


## How good it is for `colour` to put a ring of `size` in `cell` now.
func evaluate(game: OtrioGame, colour: int, cell: int, size: int) -> float:
	var board := game.board
	var value := POINT * board.lines_completed_by(cell, colour).size()
	var after := board.copy()
	after.place(cell, size, colour)
	var stock := _stock(game)
	stock[colour][size] -= 1
	# What the colours playing before our next turn could score afterwards.
	var others := _colours_before_next_turn(game, colour)
	for position in others.size():
		var other: int = others[position]
		if game.owner_of(other) == game.owner_of(colour):
			continue   # (two players: our other colour)
		var weight := BLOCK_NEXT if position == 0 else BLOCK_LATER
		if level == Level.MEDIUM and position > 0:
			break
		var before := _best_gain(board, other, stock)
		var then := _best_gain(after, other, stock)
		value += weight * float(before - then)
		value -= weight * 0.35 * float(then)
	value += SETUP * _setups(after, colour, stock)
	value += CELL_WEIGHT * OtrioBoard.lines_through(cell).size()
	if size == OtrioBoard.LARGE:
		value += 0.5
	return value


## The colours that play after `colour` and before its next turn, in order.
func _colours_before_next_turn(game: OtrioGame, colour: int) -> Array:
	var order := game.colour_order
	var at := order.find(colour)
	var list: Array = []
	for step in range(1, order.size()):
		list.append(order[(at + step) % order.size()])
	return list


## colour -> [small, medium, large] left, for every colour in play.
func _stock(game: OtrioGame) -> Dictionary:
	var stock := {}
	for colour in game.colour_order:
		stock[colour] = [game.rings_left(colour, 0), game.rings_left(colour, 1), game.rings_left(colour, 2)]
	return stock


## The most points `colour` could score with one ring on `board`.
func _best_gain(board: OtrioBoard, colour: int, stock: Dictionary) -> int:
	var best := 0
	for cell in OtrioBoard.CELLS:
		if board.has_colour(cell, colour) or not _fits(board, cell, colour, stock):
			continue
		best = maxi(best, board.lines_completed_by(cell, colour).size())
	return best


## Lines where `colour` holds two cells and could still fill the third.
func _setups(board: OtrioBoard, colour: int, stock: Dictionary) -> int:
	var count := 0
	for line: Array in OtrioBoard.LINES:
		var held := 0
		var gap := -1
		for cell: int in line:
			if board.has_colour(cell, colour):
				held += 1
			else:
				gap = cell
		if held == 2 and _fits(board, gap, colour, stock):
			count += 1
	return count


## Can `colour` put any ring it still holds into `cell`?
func _fits(board: OtrioBoard, cell: int, colour: int, stock: Dictionary) -> bool:
	for size in OtrioBoard.SIZES:
		if board.is_free(cell, size) and int(stock[colour][size]) > 0:
			return true
	return false
