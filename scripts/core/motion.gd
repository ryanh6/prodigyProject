class_name Motion
extends RefCounted
## How things move, for the whole project. Characters (player portraits) and objects (pieces,
## cubes, cards) own their own animations; this is the one place those animations get their
## timing and curves from, so a portrait moves the same way in every game.
##
## To make every character glide faster or slower, change GLIDE_TIME. To change the feel of every
## glide, change GLIDE_TRANS / GLIDE_EASE.

## The project's tempo. Every animation made through Motion (and so every tween in the project)
## runs at this multiple of its normal speed: 1.0 is normal, 2.0 twice as fast. It is the one
## switch for a "fast animations" option, for fast-forwarding a replay or a bot's turn, and for
## tests that don't want to wait. Pauses made with `Motion.pause` follow it too, so a sequence
## of tweens and pauses stays in step. Values below 0.01 are treated as 0.01.
static var speed_scale: float = 1.0:
	set(value):
		speed_scale = maxf(value, 0.01)

## Accessibility: when true, decorative loops (blinking hints, pulsing highlights) hold still at
## a steady value instead of animating. Motion that carries information (pieces moving, cards
## flying) is not affected; use `speed_scale` to speed those up.
static var reduced_motion: bool = false

## The score "pop": a box swells to POP_SCALE and settles back.
const POP_SCALE := 1.35
const POP_UP_TIME := 0.1
const POP_DOWN_TIME := 0.18

## A hint that blinks ("click to continue"): how faint it gets, and seconds for each half.
const HINT_BLINK_LOW := 0.35
const HINT_BLINK_TIME := 0.8

## Seconds for each half of a slow pulse (the "you can pick this" highlight).
const PULSE_HALF_PERIOD := 1.0

## A player's portrait when it becomes their turn: how much it grows (about its centre) and how fast it lifts,
## and fades when it stops being their turn. Every PlayerPanel in every game uses these.
const TURN_LIFT_SCALE := 1.1
const TURN_LIFT_TIME := 0.2

## Seconds for a flying copy (a "ghost" card or tile) to cross the table to where it lands.
const GHOST_TIME := 0.35

## Cards (PlayingCard) and everything else that pops out of its row (LiftButton: tiles, cubes): seconds to rise
## when hovered or selected, and to settle back.
const LIFT_TIME := 0.14
## Seconds for a whole card flip (squash to the edge, change side, open again). Every card in every game flips
## at this speed.
const CARD_FLIP_TIME := 0.22
## Seconds for a card to travel across the table (a swap, a card played into a group). Every card in every game
## moves at this speed, on the GHOST curve (move_rects).
const CARD_MOVE_TIME := GHOST_TIME
## A deck (CardDeckView). Shuffling: seconds for the deck to split into two halves, for each card to fall back in
## during the riffle, and between one card falling and the next. Dealing (and gathering cards back in): seconds
## for a card to fly from the deck to its place, and between one card leaving and the next.
const DECK_SPLIT_TIME := 0.22
const DECK_RIFFLE_CARD_TIME := 0.16
const DECK_RIFFLE_STAGGER := 0.035
const DEAL_FLIGHT_TIME := 0.34
const DEAL_STAGGER := 0.075

## Tiles (GameTile): seconds for a whole flip, and for a tile to travel across the table (a tile placed from the
## hand into a slot). Every tile in every game uses these; they rise on LIFT_TIME like the cards.
const TILE_FLIP_TIME := CARD_FLIP_TIME
const TILE_MOVE_TIME := 0.45

## Blocks (GameBlock: Heavy 13's cubes, any solid piece that stands on something): seconds to drop onto its place
## when it is put down, how high above its place it starts (in block heights), and seconds for a whole flip (a
## hidden block turned to show its value).
const BLOCK_DROP_TIME := 0.2
const BLOCK_DROP_HEIGHT := 1.0
const BLOCK_FLIP_TIME := CARD_FLIP_TIME

## Chips (GameChip: Heavy 13's coins, any token picked from a purse): how much a clickable chip swells under the
## mouse and how fast, and seconds for a whole flip (a hidden chip revealed).
const CHIP_HOVER_SCALE := 1.08
const CHIP_HOVER_TIME := 0.1
const CHIP_FLIP_TIME := CARD_FLIP_TIME

## Seconds for a character to glide from one place to another (roster <-> turn area, a seat moving to its new place
## when the turn order changes, and so on). PlayerPanel.glide_to / glide_from and FlyingIcon use it.
const GLIDE_TIME := 0.25
const GLIDE_TRANS := Tween.TRANS_LINEAR
const GLIDE_EASE := Tween.EASE_IN_OUT

## Seconds for an object (a cube) to travel a long way across the table, with a gentle ease so
## it feels like it has weight: a player's cube to a scale, a taken cube to the player.
const TRAVEL_TIME := 0.42
const TRAVEL_TRANS := Tween.TRANS_SINE
const TRAVEL_EASE := Tween.EASE_IN_OUT

## Seconds for a piece to hop to another cell, and for a captured piece to shrink away.
const HOP_TIME := 0.28
const HOP_TRANS := Tween.TRANS_SINE
const HOP_HEIGHT := 0.3   # of the cell's height
const VANISH_TIME := 0.22
const VANISH_SCALE := 0.6


## Runs `step(progress)` from 0.0 to 1.0 over `duration`, by default with the project's glide curve.
## `owner` hosts the tween, so it dies with the node. Returns the tween: kill it to cancel, and
## connect to `finished` or `await` it to wait for the end. `step` is always called with 1.0 last.
static func glide(owner: Node, step: Callable, duration: float = GLIDE_TIME,
		trans: Tween.TransitionType = GLIDE_TRANS, ease_type: Tween.EaseType = GLIDE_EASE) -> Tween:
	var tween := tween(owner).set_trans(trans).set_ease(ease_type)
	tween.tween_method(step, 0.0, 1.0, duration)
	return tween


## Height of a hop at `progress` (0..1): zero at both ends, `height` at the middle.
static func hop_arc(progress: float, height: float) -> float:
	return sin(progress * PI) * height


# --- Making tweens -------------------------------------------------------------------------

## A tween hosted by `owner` (it dies with the node) running at the project's tempo. Use this
## instead of `create_tween()` so `speed_scale` reaches every animation.
static func tween(owner: Node) -> Tween:
	var made := owner.create_tween()
	made.set_speed_scale(speed_scale)
	return made


## Stops a tween that may be null or already finished. Handy for the "kill the old one, start a
## new one" pattern.
static func stop(tween_to_stop: Tween) -> void:
	if tween_to_stop != null and tween_to_stop.is_valid():
		tween_to_stop.kill()


## A pause that follows the tempo and dies with `owner` (a SceneTree timer would carry on after
## the screen is gone, and ignores `speed_scale`). Use it as `await Motion.pause(self, 0.5)`.
static func pause(owner: Node, seconds: float) -> void:
	var timer := tween(owner)
	timer.tween_interval(seconds)
	await timer.finished


# --- Presets ----------------------------------------------------------------------------------

## The score "pop": `target` swells and settles, and `on_peak` (optional) runs at the top of the
## swell, which is the moment to change the number. Returns the tween.
static func pop(target: Control, on_peak: Callable = Callable(), up_time: float = POP_UP_TIME,
		down_time: float = POP_DOWN_TIME, peak: float = POP_SCALE) -> Tween:
	target.pivot_offset = target.size / 2.0
	var made := tween(target)
	made.tween_property(target, "scale", Vector2.ONE * peak, up_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if on_peak.is_valid():
		made.tween_callback(on_peak)
	made.tween_property(target, "scale", Vector2.ONE, down_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return made


## A flip: animates `property` on `target` (a 0..1 "how open" value: 1 open, 0 edge-on) down to the edge, runs
## `change` there (show the new side), and opens again, over `duration` in all. Tiles, blocks and chips flip with
## it. Returns the tween; await its `finished`.
static func flip(target: Node, property: NodePath, change: Callable, duration: float) -> Tween:
	var half := duration / 2.0
	var made := tween(target)
	made.tween_property(target, property, 0.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	made.tween_callback(change)
	made.tween_property(target, property, 1.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return made


## Fades `property` (opacity by default) between `low` and `high` forever: a hint that blinks.
## Under `reduced_motion` it just holds `high`. Returns the tween (kill it to stop).
static func blink(target: CanvasItem, low: float = HINT_BLINK_LOW, time: float = HINT_BLINK_TIME,
		high: float = 1.0, property: NodePath = ^"modulate:a") -> Tween:
	if reduced_motion:
		return _hold(target, func() -> void: target.set_indexed(property, high))
	var made := tween(target).set_loops()
	made.tween_property(target, property, low, time)
	made.tween_property(target, property, high, time)
	return made


## Pulses a shader material's `amount` between 0 and `peak` forever (see Fx.flash_material).
## Under `reduced_motion` it holds a steady half-strength highlight. Returns the tween.
static func pulse(owner: Node, material: ShaderMaterial, peak: float,
		half_period: float = PULSE_HALF_PERIOD) -> Tween:
	material.set_shader_parameter("amount", 0.0)
	if reduced_motion:
		return _hold(owner, func() -> void: material.set_shader_parameter("amount", peak * 0.5))
	var made := tween(owner).set_loops()
	made.tween_property(material, "shader_parameter/amount", peak, half_period) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	made.tween_property(material, "shader_parameter/amount", 0.0, half_period) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return made


## Moves and resizes flying copies ("ghosts") at the same time, each to a screen rectangle:
## `moves` is a list of [node, Rect2] pairs (global position and size). The nodes' own positions
## are used as the start. Returns the (parallel) tween, so a caller can add steps to it and
## `await` its `finished`.
static func move_rects(owner: Node, moves: Array, duration: float = GHOST_TIME,
		trans: Tween.TransitionType = Tween.TRANS_CUBIC,
		ease_type: Tween.EaseType = Tween.EASE_IN_OUT) -> Tween:
	var made := tween(owner).set_parallel(true).set_trans(trans).set_ease(ease_type)
	for move: Array in moves:
		var node: Control = move[0]
		var target: Rect2 = move[1]
		made.tween_property(node, "global_position", target.position, duration)
		made.tween_property(node, "size", target.size, duration)
	return made


## Under reduced motion a loop is replaced by a tween that runs `apply` once and ends, so callers
## can treat it like any other tween (kill it, test it for null).
static func _hold(host: Node, apply: Callable) -> Tween:
	var made := tween(host)
	made.tween_callback(apply)
	return made
