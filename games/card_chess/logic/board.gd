class_name Board
extends RefCounted
## The grid and everything standing on it. Pure data: no nodes, no textures.
## Coordinates: x is the column, y is the row. Player 0 starts on row size-1
## and Player 1 on row 0; each player's goal is the opposite throne.

const VALID_SIZES: Array[int] = [5, 7, 9]
const PIECES_PER_PLAYER: int = 5

var size: int = 5
var _pieces: Dictionary = {}   # piece id -> Piece
var _by_cell: Dictionary = {}  # Vector2i -> Piece
var _next_id: int = 0


@warning_ignore("integer_division")
func reset(new_size: int) -> void:
	size = new_size if VALID_SIZES.has(new_size) else 5
	_pieces.clear()
	_by_cell.clear()
	_next_id = 0

	var first_column: int = (size - PIECES_PER_PLAYER) / 2
	for offset in PIECES_PER_PLAYER:
		var column: int = first_column + offset
		_add_piece(0, Vector2i(column, size - 1))
		_add_piece(1, Vector2i(column, 0))


func all_pieces() -> Array[Piece]:
	var result: Array[Piece] = []
	for piece in _pieces.values():
		result.append(piece)
	return result


func piece_by_id(piece_id: int) -> Piece:
	return _pieces.get(piece_id)


func piece_at(cell: Vector2i) -> Piece:
	return _by_cell.get(cell)


func is_valid_position(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < size and cell.y >= 0 and cell.y < size


func is_empty(cell: Vector2i) -> bool:
	return not _by_cell.has(cell)


func is_enemy(player_id: int, cell: Vector2i) -> bool:
	var found := piece_at(cell)
	return found != null and found.owner_id != player_id


func count_team_pieces(player_id: int) -> int:
	var count: int = 0
	for piece in _pieces.values():
		if piece.owner_id == player_id:
			count += 1
	return count


## Moves a piece, removing whatever stood on the destination.
## Returns the captured piece, or null.
func move_piece(piece: Piece, destination: Vector2i) -> Piece:
	var captured := piece_at(destination)
	if captured != null:
		_pieces.erase(captured.id)
		_by_cell.erase(destination)
	_by_cell.erase(piece.position)
	piece.position = destination
	_by_cell[destination] = piece
	return captured


## The throne this player must reach and hold.
@warning_ignore("integer_division")
func goal_throne(player_id: int) -> Vector2i:
	if player_id == 0:
		return Vector2i(size / 2, 0)
	return Vector2i(size / 2, size - 1)


func is_throne(cell: Vector2i) -> bool:
	return cell == goal_throne(0) or cell == goal_throne(1)


func throne_cells() -> Array[Vector2i]:
	return [goal_throne(0), goal_throne(1)]


func to_dict() -> Dictionary:
	var pieces: Array = []
	for piece in _pieces.values():
		pieces.append(piece.to_dict())
	return {"size": size, "next_id": _next_id, "pieces": pieces}


func from_dict(data: Dictionary) -> void:
	size = int(data["size"])
	_next_id = int(data["next_id"])
	_pieces.clear()
	_by_cell.clear()
	for entry in data["pieces"]:
		var piece := Piece.from_dict(entry)
		_pieces[piece.id] = piece
		_by_cell[piece.position] = piece


func _add_piece(owner_id: int, cell: Vector2i) -> void:
	var piece := Piece.new(_next_id, owner_id, cell)
	_next_id += 1
	_pieces[piece.id] = piece
	_by_cell[cell] = piece
