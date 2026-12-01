class_name DiceRollOverlay
extends SlideOverlay
## The dice roll, shown whenever a game decides something by rolling a die. It drops in like every overlay
## (SlideOverlay), throws the die in from the left so it bounces and tumbles across the floor, lands it on the face
## the game rolled, says the result, and slides away. It is the coin toss's sibling (CoinTossOverlay) and behaves
## the same way:
##
##     await dice_roll.roll(face, "Sam rolls a 5!")             # the overlay's own die (a d6 unless changed)
##     await dice_roll.roll(face, "", Die.numbered(8))          # another die for this roll; "" says "Rolled 7!"
##
## `face` is a face index (0 .. sides - 1) that the game's logic already chose (`Die.roll(rng)` with the match's RNG),
## so every peer and a replay show the same thing; the faces it flashes while tumbling are only for show. Which die
## it rolls is `die` (set it once for a game that always uses the same one) or the die passed to `roll`; see Die for
## making d8s, d12s and custom dice.
##
## A screen awaits it inside its event playback (EventPlayer), so input stays locked and later events wait until
## the die has landed and the overlay has gone. A click once the die has landed closes it early. It builds its own
## children, so `DiceRollOverlay.attach(screen)` is all it takes. Every timing goes through Motion, so
## `Motion.speed_scale` speeds it up like everything else.
##
## Headless runs (the automated tests) skip it: `enabled` is off there, and `roll` returns at once.

## From leaving the hand to coming to rest.
const ROLL_TIME := 1.6
## How many quarter turns the die tumbles through. A multiple of 4, so it comes to rest square.
const TUMBLES := 12
## How high its first bounce goes, in pixels; each later bounce is a fraction of that.
const RISE := 150.0
const BOUNCES: Array[float] = [1.0, 0.38, 0.13]
## How far left of the middle it is thrown from.
const THROW_DISTANCE := 230.0
const DIE_SIZE := 120.0
## How much the die narrows half-way through each tumble (the face turning away and the next one turning up).
const TUMBLE_SQUASH := 0.18
## The result stays up this long before the overlay leaves (a click shortens it).
const HOLD_TIME := 1.6
const GOLD := Color(0.95, 0.75, 0.3)

## Off: `roll` does nothing (headless test runs; a test of the overlay itself turns it back on).
static var enabled: bool = DisplayServer.get_name() != "headless"

## The die `roll` uses when it isn't given one.
var die: Die = Die.d6()
var title_label: Label
var result_label: Label
var die_view: DieView
var _shadow: Panel
var _stage: Control
var _faces: Array[int] = []
var _landed: bool = false
var _skip_hold: bool = false
## Only for the faces shown mid-tumble; never decides a result.
var _look := RandomNumberGenerator.new()


## Adds a dice roll overlay over `screen`, covering it, and returns it. Call it at the end of the screen's _ready, so
## the overlay is its last child and draws over everything else on the screen.
static func attach(screen: Control, with_die: Die = null) -> DiceRollOverlay:
	var overlay := DiceRollOverlay.new()
	overlay.name = "DiceRoll"
	if with_die != null:
		overlay.die = with_die
	screen.add_child(overlay)
	return overlay


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_look.randomize()
	_build()


## Rolls the die and lands it on face `landing` (0 .. sides - 1), then says `result` (empty: "Rolled <label>!").
## `with_die` rolls another die this once instead of `die`. Returns once the overlay has gone again.
func roll(landing: int, result: String = "", with_die: Die = null) -> void:
	if not enabled or not is_inside_tree():
		return
	var rolled := with_die if with_die != null else die
	landing = clampi(landing, 0, rolled.sides - 1)
	_landed = false
	_skip_hold = false
	die_view.die = rolled
	_faces = _tumble_faces(rolled.sides, landing)
	result_label.text = result if result != "" else "Rolled %s!" % rolled.label(landing)
	result_label.modulate.a = 0.0
	title_label.text = "Dice roll"
	_place(0.0)
	die_view.scale = Vector2.ONE
	open()
	await opened
	await Motion.pause(self, 0.2)
	var throw := Motion.tween(self)
	throw.tween_method(_place, 0.0, 1.0, ROLL_TIME)
	await throw.finished
	_place(1.0)
	_landed = true
	Motion.pop(die_view, Callable(), 0.08, 0.16, 1.12)
	var reveal := Motion.tween(self)
	reveal.tween_property(result_label, "modulate:a", 1.0, 0.25)
	Motion.pop(result_label)
	var waited := 0.0
	while waited < HOLD_TIME and not _skip_hold and is_inside_tree():
		await Motion.pause(self, 0.1)
		waited += 0.1
	close()
	if visible:
		await closed


## The faces the die shows, one per quarter turn and then the one it lands on: random, never the same twice running.
func _tumble_faces(sides: int, landing: int) -> Array[int]:
	var faces: Array[int] = []
	faces.resize(TUMBLES + 1)
	faces[TUMBLES] = landing
	for i in range(TUMBLES - 1, -1, -1):
		var pick := _look.randi_range(0, sides - 2)
		faces[i] = pick if pick < faces[i + 1] else pick + 1   # any face but the next one
	return faces


## Puts the die where it is `progress` (0..1) of the way through the throw: sliding in from the left and slowing,
## bouncing lower each time, and tumbling fast at first and then slower, one face per quarter turn.
func _place(progress: float) -> void:
	var t := clampf(progress, 0.0, 1.0)
	var rest := _die_rest()
	var across := 1.0 - pow(1.0 - t, 3.0)
	var height := _bounce_height(t)
	die_view.position = Vector2(rest.x - THROW_DISTANCE * (1.0 - across), rest.y - RISE * height)
	var turned := (1.0 - pow(1.0 - t, 2.2)) * TUMBLES
	var through := turned - floorf(turned)
	die_view.rotation = fmod(turned, 4.0) * PI / 2.0 if t < 1.0 else 0.0
	die_view.scale = Vector2(1.0 - TUMBLE_SQUASH * sin(PI * through), 1.0) if t < 1.0 else Vector2.ONE
	var showing := clampi(int(floorf(turned + 0.5)), 0, TUMBLES)
	if showing < _faces.size() and die_view.face != _faces[showing]:
		die_view.face = _faces[showing]
	_shadow.position.x = die_view.position.x + (DIE_SIZE - _shadow.size.x) / 2.0
	_shadow.scale = Vector2.ONE * lerpf(1.0, 0.45, height)


## How high the die is (0 on the floor, 1 at the top of the first bounce) `t` of the way through the throw. The
## bounces take the first 80% of the time, each as long as the square root of its height (as a real bounce would);
## then it rolls on along the floor.
func _bounce_height(t: float) -> float:
	var lengths: Array[float] = []
	var total := 0.0
	for peak in BOUNCES:
		lengths.append(sqrt(peak))
		total += sqrt(peak)
	var start := 0.0
	for i in BOUNCES.size():
		var length := lengths[i] / total * 0.8
		if t < start + length:
			var u := (t - start) / length
			return BOUNCES[i] * 4.0 * u * (1.0 - u)
		start += length
	return 0.0


## Where the die rests on the floor: bottom-middle of the stage.
func _die_rest() -> Vector2:
	return Vector2((_stage.custom_minimum_size.x - DIE_SIZE) / 2.0, _stage.custom_minimum_size.y - DIE_SIZE - 14.0)


func _gui_input(event: InputEvent) -> void:
	if _landed and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_skip_hold = true
		accept_event()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(middle)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 18)
	middle.add_child(column)

	title_label = Label.new()
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 46)
	title_label.add_theme_color_override("font_color", Color.WHITE)
	title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	title_label.add_theme_constant_override("outline_size", 8)
	column.add_child(title_label)

	_stage = Control.new()
	# Wide enough for the throw on both sides, so the die comes to rest in the middle of the column.
	_stage.custom_minimum_size = Vector2(DIE_SIZE + THROW_DISTANCE * 2.0, DIE_SIZE + RISE + 30.0)
	_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_stage)

	_shadow = Panel.new()
	var shadow_style := StyleBoxFlat.new()
	shadow_style.bg_color = Color(0, 0, 0, 0.35)
	shadow_style.set_corner_radius_all(int(DIE_SIZE))
	_shadow.add_theme_stylebox_override("panel", shadow_style)
	_shadow.size = Vector2(DIE_SIZE * 0.9, 18.0)
	_shadow.position = Vector2((_stage.custom_minimum_size.x - _shadow.size.x) / 2.0, _stage.custom_minimum_size.y - 22.0)
	_shadow.pivot_offset = _shadow.size / 2.0
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_shadow)

	die_view = DieView.new()
	die_view.size = Vector2(DIE_SIZE, DIE_SIZE)
	die_view.pivot_offset = die_view.size / 2.0
	_stage.add_child(die_view)

	result_label = Label.new()
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.add_theme_font_size_override("font_size", 34)
	result_label.add_theme_color_override("font_color", GOLD)
	result_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	result_label.add_theme_constant_override("outline_size", 8)
	result_label.custom_minimum_size.y = 48.0
	column.add_child(result_label)
