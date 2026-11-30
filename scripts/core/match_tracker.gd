class_name MatchTracker
extends RefCounted
## Best-of-N bookkeeping. Knows nothing about any particular game, so every
## future game gets rounds and match winners for free.

var rounds_to_win: int = 2
var rounds_won: Array[int] = [0, 0]
var round_number: int = 0


## Reads the "best_of" option (SettingsSchema.add_best_of()).
@warning_ignore("integer_division")
func setup(settings: GameSettings, player_count: int = 2) -> void:
	rounds_to_win = settings.get_int(&"best_of") / 2 + 1
	rounds_won.clear()
	for i in player_count:
		rounds_won.append(0)
	round_number = 0


func start_round() -> void:
	round_number += 1


## Returns true when this win also wins the whole match.
func record_round_win(player_id: int) -> bool:
	rounds_won[player_id] += 1
	return rounds_won[player_id] >= rounds_to_win


func to_dict() -> Dictionary:
	return {
		"rounds_to_win": rounds_to_win,
		"rounds_won": rounds_won.duplicate(),
		"round_number": round_number,
	}


func from_dict(data: Dictionary) -> void:
	rounds_to_win = int(data["rounds_to_win"])
	rounds_won.assign(data["rounds_won"])
	round_number = int(data["round_number"])
