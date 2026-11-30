class_name ReplayBar
extends PanelContainer
## The controls along the bottom while a saved match is being replayed: restart, step back, play /
## pause, step forward, a slider to jump anywhere, the speed, and Exit. It only drives a
## ReplayController; the game screen above it never knows it is there.

signal request_exit

var _replay: ReplayController

@onready var restart_button: Button = %RestartButton
@onready var step_back_button: Button = %StepBackButton
@onready var play_button: Button = %PlayButton
@onready var step_button: Button = %StepButton
@onready var slider: HSlider = %Slider
@onready var position_label: Label = %PositionLabel
@onready var speed_button: OptionButton = %SpeedButton
@onready var exit_button: Button = %ExitButton


func _ready() -> void:
	for speed in ReplayController.SPEEDS:
		speed_button.add_item("%sx" % String.num(speed, 1).trim_suffix(".0"))
	speed_button.select(ReplayController.SPEEDS.find(1.0))
	restart_button.pressed.connect(func() -> void: _do(func() -> void: _replay.restart()))
	step_back_button.pressed.connect(func() -> void: _do(func() -> void: _replay.pause_playback(); _replay.step_back()))
	step_button.pressed.connect(func() -> void: _do(func() -> void: _replay.pause_playback(); _replay.step_forward()))
	play_button.pressed.connect(func() -> void: _do(func() -> void: _replay.toggle_playing()))
	# Dragging only jumps once let go: each jump redraws the whole screen.
	slider.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			_do(func() -> void: _replay.seek(int(slider.value))))
	slider.value_changed.connect(func(value: float) -> void:
		position_label.text = "%d / %d" % [int(value), int(slider.max_value)])
	speed_button.item_selected.connect(func(index: int) -> void:
		_do(func() -> void: _replay.set_speed(ReplayController.SPEEDS[index])))
	exit_button.pressed.connect(request_exit.emit)


func bind(replay: ReplayController) -> void:
	_replay = replay
	replay.position_changed.connect(_on_position_changed)
	replay.playing_changed.connect(_on_playing_changed)
	_on_position_changed(replay.position, replay.total())
	_on_playing_changed(replay.playing)


func _do(action: Callable) -> void:
	if _replay != null:
		action.call()


func _on_position_changed(position: int, total: int) -> void:
	slider.max_value = maxi(total, 1)
	slider.set_value_no_signal(position)
	position_label.text = "%d / %d" % [position, total]
	step_back_button.disabled = position <= 0
	restart_button.disabled = position <= 0
	step_button.disabled = position >= total


func _on_playing_changed(playing: bool) -> void:
	play_button.text = "Pause" if playing else "Play"
