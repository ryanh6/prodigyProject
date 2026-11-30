class_name BotDriver
extends Node
## Makes bots take their turns. A controller that runs the rules (BotController, and the host's
## NetworkController) owns one and calls poll() whenever the game may have moved on:
##
##     driver.start(logic, brain, bot_seats, submit)   once, when the match begins
##     driver.poll()                                   after every accepted command
##
## `submit` is Callable(seat: int, command: Dictionary) -> bool, which runs the command as that seat.
## A bot waits a moment before it acts and looks again afterwards (a person may have moved first).
## `hold` (optional, Callable() -> bool) makes the bots wait while it returns true: solo play passes "the screen is
## still showing something", so a bot only starts thinking once the last move has been shown.

var logic: GameLogic
var brain: BotBrain
var seats: Array = []
var submit: Callable
var hold: Callable = Callable()
var _busy: bool = false
var _stopped: bool = false


func start(new_logic: GameLogic, new_brain: BotBrain, new_seats: Array, new_submit: Callable) -> void:
	logic = new_logic
	brain = new_brain
	seats = new_seats.duplicate()
	submit = new_submit
	poll()


func stop() -> void:
	_stopped = true


func _exit_tree() -> void:
	_stopped = true


func poll() -> void:
	if _busy or _stopped or logic == null or brain == null:
		return
	_run()


func _run() -> void:
	_busy = true
	while not _stopped and not logic.is_match_over():
		var seat: int = brain.next_actor(logic, seats)
		if seat < 0:
			break
		await _wait_while_held()
		if _stopped:
			return
		await Motion.pause(self, brain.think_seconds(logic, seat) * BotBrain.think_scale)
		if _stopped:
			return
		await _wait_while_held()   # (the person may have moved meanwhile, and that is being shown)
		if _stopped:
			return
		seat = brain.next_actor(logic, seats)
		if seat < 0:
			break
		var command: Dictionary = brain.choose(logic, seat)
		if command.is_empty() or logic.validate(command, seat) != "":
			push_warning("Bot %d chose an unusable command: %s" % [seat, str(command)])
			break
		if not bool(submit.call(seat, command)):
			break
	_busy = false


func _wait_while_held() -> void:
	while not _stopped and hold.is_valid() and bool(hold.call()) and is_inside_tree():
		await get_tree().process_frame
