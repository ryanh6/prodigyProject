class_name GameLogic
extends RefCounted
## Base class for the rules of one game. It has no nodes, textures or screens
## in it, so it can run on a server, in a test, or behind any UI.
##
## The contract that makes online play, animation and replays possible:
##   * Everything a player can do is a *command*: a plain Dictionary.
##   * validate() says whether a command is allowed (returns "" when it is).
##   * execute() applies a validated command and returns *events*: plain
##     Dictionaries describing what happened (piece moved, round ended, ...).
##   * The same command run on the same state gives the same events, so
##     every peer can replay the host's accepted commands and stay in sync.

## Players. A match has settings.player_count players, numbered 0 ... count-1
## (within the range the game's GameDescriptor declares). Nothing in the framework
## assumes two: commands carry the acting player's id, hidden information is
## filtered per player, and online play seats any number of guests.

## Hidden-information games (where each player has secrets) opt in to a second
## way of staying in sync. Replaying a command on every peer would hand the
## secret to the other player, so instead:
##   * only the host runs execute(), seeing everything;
##   * it sends each player events_for_player(): the events with that player's
##     secrets removed;
##   * every other peer calls apply_events() to update its own, secret-free copy.
## Games without secrets (Card Chess) leave these at their defaults.

## Which player this copy of the game belongs to. -1 means it may know
## everything (the host, hot-seat play, tests). Call before start_match().
func set_viewer(_player_id: int) -> void:
	pass


## True: peers apply events from the host instead of replaying commands.
func uses_event_sync() -> bool:
	return false


## `events` as `player_id` is allowed to see them.
func events_for_player(events: Array, _player_id: int) -> Array:
	return events


## Update this copy of the game from events the host produced.
func apply_events(_events: Array) -> void:
	pass


## A snapshot containing only what `player_id` is allowed to know.
func snapshot_for_player(_player_id: int) -> Dictionary:
	return to_dict()


## Counts accepted commands. Peers use it to notice when they've fallen out of sync.
var sequence: int = 0


## The options this game offers (see SettingsSchema). Static, so the options
## screen can read it without starting a match. The framework adds the
## "players" option itself; don't define it here.
static func settings_schema() -> SettingsSchema:
	return SettingsSchema.new()


## The seats left to right in the order they play (one lap of the current round). Every PlayerStrip draws its
## players in this order. Empty (the default) means plain seat order: 0, 1, 2, ... A game whose order changes
## (a bid, a snake draft, a reveal) overrides it; the strip asks again whenever it redraws.
func play_order() -> Array[int]:
	return []


## True once the match has been decided. The recorder uses it to mark a saved match complete; a
## game overrides it (usually `return phase == Phase.MATCH_OVER`).
func is_match_over() -> bool:
	return false


## `match_seed` drives every random decision in the match (coin toss, shuffles).
## The host picks it and shares it, so all peers get the same "random" results.
func start_match(_settings: GameSettings, _match_seed: int) -> Array:
	return []


## Returns "" if the command is allowed, otherwise a short reason.
## actor_id == -1 means "trusted caller" (local hot-seat play).
func validate(_command: Dictionary, _actor_id: int) -> String:
	return "Not implemented."


func execute(_command: Dictionary) -> Array:
	return []


# --- Turn timer (SettingsSchema.add_turn_timer) ---------------------------------------------------------------------
## Every turn-based game offers the same option. The rules can't see time pass, so the clock is the screen's
## (TurnClock): it counts down the decision named by turn_clock_serial(), and when it runs out the HOST sends
## {"type": "timeout", "serial": turn_clock_serial()}. The game validates it with check_timeout() and decides what a
## timed-out decision means (skip the turn, play a random card, ...), reporting it with an EV_TIMED_OUT event:
## {"type": "timed_out", "player_ids": [seats], "note": "what happened instead"}, which TurnClock shows.
## The outcome must come only from the game's state (its saved rng, never randi()), so replays repeat it.

const TIMEOUT := "timeout"
const EV_TIMED_OUT := &"timed_out"


## Seconds each decision may take, or 0 for no timer. Most games return settings.turn_seconds().
func turn_seconds() -> int:
	return 0


## Names the decision being waited for, the same on every peer, or -1 when nobody is on the clock (between rounds,
## while dealing). It must change whenever a new decision starts (a new turn, a new round's secret picks), so a
## timeout sent just as someone moved names a decision that is already over and is refused.
func turn_clock_serial() -> int:
	return -1


## The checks every timeout needs: "" when `command` may end the decision being waited for.
func check_timeout(command: Dictionary, actor_id: int) -> String:
	if actor_id != -1 and actor_id != 0:
		return "Only the host keeps the clock."
	if turn_seconds() <= 0:
		return "There is no turn timer."
	if turn_clock_serial() < 0:
		return "Nobody is on the clock right now."
	if typeof(command.get("serial")) != TYPE_INT or int(command["serial"]) != turn_clock_serial():
		return "That turn is already over."
	return ""


## True for a timeout command (whatever else it carries).
static func is_timeout(command: Dictionary) -> bool:
	return String(command.get("type", "")) == TIMEOUT


## The EV_TIMED_OUT event: who ran out of time, and what happened instead (shown by TurnClock).
static func timed_out_event(player_ids: Array, note: String) -> Dictionary:
	return {"type": EV_TIMED_OUT, "player_ids": player_ids.duplicate(), "note": note}


func to_dict() -> Dictionary:
	return {}


func from_dict(_data: Dictionary) -> void:
	pass
