class_name CardView
extends PlayingCard
## A Card Chess card: a PlayingCard (look, size, hover, selection, flip and travel are shared by every card in the
## project) that knows which card it is and finds its artwork in the CardLibrary.

signal card_pressed(card_id: StringName)

var card_id: StringName = &""


func _ready() -> void:
	super._ready()
	pressed.connect(func() -> void: card_pressed.emit(card_id))
	_show_card()


func set_card(new_card_id: StringName) -> void:
	card_id = new_card_id
	_show_card()


func _show_card() -> void:
	var card := CardLibrary.get_card(card_id)
	if card != null and card.icon != null:
		show_face(card.icon)
	else:
		show_empty()
