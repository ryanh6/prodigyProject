class_name BotBrain
extends RefCounted
## How one game's bots decide what to do. A game that can be played against bots has one subclass
## (named in its game.tres as `bot_path`); the framework does everything else: seats, timing,
## difficulty, rooms (see BotDriver, BotController and NetworkController).
##
## A brain is given the HOST's copy of the game, which knows every secret. It must play fairly: read
## only what that seat is allowed to see (its own hand or pick, and whatever is public), never the
## other players' private fields. To look ahead, copy the game with clone_game() and run commands on
## the copy; never run them on `logic` itself.
##
## Difficulty (`level`):
##   EASY    legal but careless moves.
##   MEDIUM  sensible moves from what is public.
##   HARD    the best the brain can do, working out what the others may hold.

enum Level { EASY, MEDIUM, HARD }

const LEVEL_NAMES: Array[String] = ["easy", "medium", "hard"]
const LEVEL_LABELS: Array[String] = ["Easy", "Medium", "Hard"]

## Multiplies every bot's thinking time. Tests set it to 0 so bots answer at once.
static var think_scale: float = 1.0

var level: Level = Level.MEDIUM
var rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func level_from_name(level_name: String) -> Level:
	var index: int = LEVEL_NAMES.find(level_name)
	return (index if index >= 0 else Level.MEDIUM) as Level


## The brain a game names in its descriptor, or null.
static func for_descriptor(game: GameDescriptor, level_name: String) -> BotBrain:
	if game == null or not game.supports_bots():
		return null
	var script := load(game.bot_path) as GDScript
	if script == null:
		return null
	var brain := script.new() as BotBrain
	if brain != null:
		brain.level = level_from_name(level_name)
		brain.rng.randomize()   # bots needn't repeat themselves; the match record keeps what they did
	return brain


## The seat (one of `bot_seats`) that has to act right now, or -1 if no bot does.
func next_actor(_logic: GameLogic, _bot_seats: Array) -> int:
	return -1


## What `seat` does now: a command that GameLogic.validate() accepts for that seat, or {}.
func choose(_logic: GameLogic, _seat: int) -> Dictionary:
	return {}


## How long the bot "thinks" before acting, so the human can follow what happened.
func think_seconds(_logic: GameLogic, _seat: int) -> float:
	return rng.randf_range(0.7, 1.4)


## A throw-away copy of the game to try moves on. Only for games whose snapshots hold the whole
## truth (to_dict() of the host's copy does).
func clone_game(logic: GameLogic) -> GameLogic:
	var copy := (logic.get_script() as GDScript).new() as GameLogic
	copy.set_viewer(-1)
	copy.from_dict(logic.to_dict())
	return copy
