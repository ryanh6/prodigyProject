class_name RaceGame
extends GameLogic
## TEMPLATE GAME: "Race to 21". Players take turns adding a small number to a
## shared total; whoever lands exactly on the target wins. It is small on
## purpose, and it works with 2 to 20 players, so it shows what every game
## needs: settings, commands, events, snapshots and N players.
## Copy it with `python tools/new_game.py` rather than by hand.
##
## Commands:  {"type": "add", "amount": 1..max_step}      the player whose turn it is
## Events:    match_started, total_changed, turn_changed, match_ended

enum Phase { PLAYING, MATCH_OVER }

const EV_MATCH_STARTED := &"match_started"
const EV_TOTAL_CHANGED := &"total_changed"
const EV_TURN_CHANGED := &"turn_changed"
const EV_MATCH_ENDED := &"match_ended"

var settings: GameSettings = GameSettings.create(settings_schema())
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var player_count: int = 2
var phase: Phase = Phase.PLAYING
var total: int = 0
var current_player_id: int = 0
var winner_id: int = -1


## The options this game adds to the framework's own (the player count is free).
static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new() \
		.add_choice(&"target", "Target number", [21, 50, 100], 21, "Land exactly on this number to win.") \
		.add_int(&"max_step", "Biggest step", 2, 6, 3, "The most a player may add on one turn.") \
		.add_bool(&"random_first_player", "Random first player", true, "When off, Player 1 always starts.")


func start_match(new_settings: GameSettings, match_seed: int) -> Array:
	settings = new_settings.copy()
	rng.seed = match_seed   # every random choice comes from here, so all peers agree
	sequence = 0
	player_count = settings.player_count
	phase = Phase.PLAYING
	total = 0
	winner_id = -1
	current_player_id = rng.randi() % player_count if settings.get_bool(&"random_first_player") else 0
	return [{"type": EV_MATCH_STARTED, "first_player_id": current_player_id}]


func validate(command: Dictionary, actor_id: int) -> String:
	if String(command.get("type", "")) != "add":
		return "Unknown command."
	if phase != Phase.PLAYING:
		return "The match is over."
	if actor_id != -1 and actor_id != current_player_id:
		return "It isn't your turn."
	if typeof(command.get("amount")) != TYPE_INT:
		return "Missing amount."
	var amount: int = command["amount"]
	if amount < 1 or amount > settings.get_int(&"max_step"):
		return "You may add 1 to %d." % settings.get_int(&"max_step")
	if total + amount > settings.get_int(&"target"):
		return "That goes past the target."
	return ""


func execute(command: Dictionary) -> Array:
	sequence += 1
	var amount: int = command["amount"]
	var mover := current_player_id
	total += amount
	var events: Array = [{"type": EV_TOTAL_CHANGED, "player_id": mover, "amount": amount, "total": total}]
	if total == settings.get_int(&"target"):
		phase = Phase.MATCH_OVER
		winner_id = mover
		events.append({"type": EV_MATCH_ENDED, "winner_id": winner_id})
	else:
		current_player_id = (current_player_id + 1) % player_count
		events.append({"type": EV_TURN_CHANGED, "player_id": current_player_id})
	return events


func is_match_over() -> bool:
	return phase == Phase.MATCH_OVER


func to_dict() -> Dictionary:
	return {
		"settings": settings.to_dict(),
		"player_count": player_count,
		"phase": int(phase),
		"total": total,
		"current_player_id": current_player_id,
		"winner_id": winner_id,
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"sequence": sequence,
	}


func from_dict(data: Dictionary) -> void:
	settings = GameSettings.from_snapshot(settings.schema, data["settings"])
	player_count = int(data["player_count"])
	phase = int(data["phase"]) as Phase
	total = int(data["total"])
	current_player_id = int(data["current_player_id"])
	winner_id = int(data["winner_id"])
	rng.seed = int(data["rng_seed"])
	rng.state = int(data["rng_state"])
	sequence = int(data["sequence"])
