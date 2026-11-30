class_name PlayerState
extends RefCounted

var id: int
## Card ids (see CardLibrary), in hand-slot order.
var hand: Array[StringName] = []


func _init(new_id: int) -> void:
	id = new_id
