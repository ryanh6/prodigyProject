class_name CardData
extends Resource
## One kind of move card, defined as data. Adding a card to the game means
## making a new .tres of this type and listing it in CardLibrary: no code.

enum MoveMode {
	## Each offset is a destination relative to the piece.
	STEP,
	## Each offset is a neighbouring cell; if a piece stands there, the moving
	## piece may leap over it and land on the far side (offset * 2).
	JUMP_OVER,
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var icon: Texture2D
@export var mode: MoveMode = MoveMode.STEP
@export var offsets: Array[Vector2i] = []
## Offsets are written from Player 1's point of view (forward = -y).
## When true they are flipped vertically for Player 2.
@export var relative_to_owner: bool = false


func get_moves(board: Board, piece: Piece) -> Array[Vector2i]:
	var moves: Array[Vector2i] = []

	for offset in offsets:
		var step: Vector2i = offset
		if relative_to_owner and piece.owner_id == 1:
			step.y = -step.y

		var target: Vector2i
		match mode:
			MoveMode.STEP:
				target = piece.position + step
			MoveMode.JUMP_OVER:
				if board.is_empty(piece.position + step):
					continue
				target = piece.position + step * 2

		if not board.is_valid_position(target):
			continue

		var occupant := board.piece_at(target)
		if occupant == null or occupant.owner_id != piece.owner_id:
			moves.append(target)

	return moves
