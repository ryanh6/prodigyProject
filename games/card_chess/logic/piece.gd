class_name Piece
extends RefCounted
## One piece on the board. The id never changes, so a view node can follow a
## piece around (and animate it) and network messages can refer to it.

var id: int
var owner_id: int
var position: Vector2i


func _init(new_id: int, new_owner_id: int, new_position: Vector2i) -> void:
	id = new_id
	owner_id = new_owner_id
	position = new_position


func to_dict() -> Dictionary:
	return {"id": id, "owner": owner_id, "pos": position}


static func from_dict(data: Dictionary) -> Piece:
	return Piece.new(int(data["id"]), int(data["owner"]), data["pos"])
