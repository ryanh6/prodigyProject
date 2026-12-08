class_name GameController
extends Node
## The only thing a game screen talks to. The screen submits commands and
## listens for events; whether the match is local or online is the
## controller's business. See LocalController and NetworkController.

## The match exists and `logic` is ready; the screen can be built and bound.
signal match_started
## A batch of events produced by one accepted command (or by starting a round).
signal events_received(events: Array)
## The whole state was replaced (resync); views should redraw from scratch.
signal state_replaced
signal connection_lost(reason: String)
## Online, before the match starts: how many players have joined out of how many
## are expected. Local play never emits this.
signal roster_changed(connected: int, target: int)
## Online, between rounds: the host (Player 1) closed the round summary; `serial` says which summary
## it was (they are counted from 1 in the order they were shown). Local play never emits this.
signal summary_continue_received(serial: int)

## What `local_player_id` is for someone who only watches: a live spectator or a replay. It is
## neither a seat (>= 0) nor "everyone on this device" (-1), so every screen that only lets a
## seated player (or the hot-seat device) act already treats it as read-only, and nothing a
## player is allowed to keep secret is drawn for it.
const SPECTATOR_ID: int = -2

var descriptor: GameDescriptor
var logic: GameLogic
## Which player this device controls. -1 = both (hot-seat on one device); SPECTATOR_ID = nobody.
var local_player_id: int = -1
## How many players this match has (settings.player_count).
var player_count: int = 2
## Seats played by bots (empty without bots). Names, in PlayerInfo, follow this.
var bot_seats: Array[int] = []
## The seed this match was started with (host and guests share it).
var match_seed: int = 0
## A seed rolled before the match, used instead of a fresh one: the lobby rolls it when it opens so it can show
## each player's animal (MatchLook) and the match deals the same ones. -1: roll one when the match starts.
var preset_seed: int = -1
## The match's background and per-player icons, rolled from match_seed (with the players' own picks applied).
var look: MatchLook = MatchLook.new()
## This device's own name and animal from the lobby (a PlayerProfile Dictionary), set by Main before the match or
## room starts. Local and bot games give it to seat 0; online the host uses it and a guest sends it on joining.
var my_profile: Dictionary = {}
## Every seat's name and animal pick for this match (PlayerProfile Dictionaries in seat order; {} for none).
var player_profiles: Array = []


## The seed for a match (or a room) about to start: the preset one if the lobby rolled it, otherwise a fresh roll.
func roll_seed() -> int:
	return preset_seed if preset_seed >= 0 else randi()
## Names this match in the saved history. The same on every device in an online match.
var match_id: String = ""
## Is this device's screen still showing something (dealing, a move crossing the table, a reveal, a round summary)?
## A screen that wants solo bots to wait for it keeps this up to date (Gem Market Exchange does); BotController's
## bots don't move while it is true, so a player playing alone sees every bot move, one at a time. Online the host's
## bots don't wait (they can't see the other players' screens). False by default: nothing waits.
var screen_busy: bool = false


func start_match(_settings: GameSettings) -> void:
	pass


func submit(_command: Dictionary) -> void:
	pass


func is_online() -> bool:
	return false


## Online lobby: this player pressed (or un-pressed) Ready. Local play has no lobby.
func set_ready(_is_ready: bool) -> void:
	pass


## True for someone watching a live match, or a replay: they can't act, and see only what a
## spectator may see.
func is_spectator() -> bool:
	return local_player_id == SPECTATOR_ID


## True when the shell should close each round summary by itself a moment after it has finished
## animating, instead of waiting for a click: the people who aren't in charge of the pace.
func auto_continue_summary() -> bool:
	return false


## False when the shell should skip round summaries and end-of-match results altogether (a replay).
func shows_round_summaries() -> bool:
	return true


## May this device close the round summary? Always, except online for everyone but the host
## (Player 1): the others wait for the host to continue.
func may_continue_summary() -> bool:
	return true


## The host closed summary number `serial`: tell everyone else to close theirs. Local play: nobody to tell.
func announce_summary_continue(_serial: int) -> void:
	pass


## Records which seats are bots, here and for PlayerInfo's names.
func set_bot_seats(seats: Array) -> void:
	bot_seats.clear()
	for seat in seats:
		bot_seats.append(int(seat))
	PlayerInfo.bot_seats = bot_seats.duplicate()


## The players' picks from the lobby, in seat order: names go to PlayerInfo, animals to `look`. Call it after
## `look` is made for the match. An empty array (replays, leaving) puts everyone back to "Player 3" and the rolled
## animals.
func set_player_profiles(profiles: Array) -> void:
	player_profiles = []
	var names := {}
	for seat in profiles.size():
		var profile := PlayerProfile.tidy(profiles[seat])
		player_profiles.append(profile)
		if profile["name"] != "" and not bot_seats.has(seat):
			names[seat] = profile["name"]
	PlayerInfo.custom_names = names
	look.apply_choices(PlayerProfile.icon_choices(player_profiles))


func is_bot(seat: int) -> bool:
	return bot_seats.has(seat)


func shutdown() -> void:
	pass
