class_name PrepareScreen
extends StateScreen
## Counts down from [member countdown_seconds] while in Prepare, then transitions to Terraforming.

@export_group("Countdown")
## Duration of the Prepare countdown in seconds (1 planetary revolution = 15 s).
@export_range(1.0, 120.0, 1.0) var countdown_seconds: float = 15.0:
	set(value):
		countdown_seconds = maxf(value, 1.0)
		if is_node_ready() and not _counting:
			_time_remaining = countdown_seconds
			_update_label()

## Automatically advance to Terraforming when the countdown reaches 0.
@export var auto_advance_to_terraforming: bool = true
## Label displaying the remaining seconds. Defaults to child CountDown.
@export var countdown_label: Label

var _time_remaining: float = 15.0
var _counting: bool = false


func _ready() -> void:
	super._ready()
	if countdown_label == null:
		countdown_label = get_node_or_null("CountDown") as Label
	_time_remaining = countdown_seconds
	if StateManager.state == show_in:
		_start_countdown()
	else:
		_update_label()


func _on_change_state(new_state: int) -> void:
	super._on_change_state(new_state)
	if new_state == show_in:
		_start_countdown()
	else:
		_stop_countdown()


func _start_countdown() -> void:
	_time_remaining = maxf(countdown_seconds, 0.0)
	_counting = true
	_update_label()
	if _time_remaining <= 0.0:
		_on_countdown_finished()


func _stop_countdown() -> void:
	_counting = false


func _process(delta: float) -> void:
	if not _counting:
		return
	if StateManager.state != show_in:
		_stop_countdown()
		return
	_time_remaining = maxf(_time_remaining - delta, 0.0)
	_update_label()
	if _time_remaining <= 0.0:
		_on_countdown_finished()


func _update_label() -> void:
	if countdown_label != null:
		countdown_label.text = str(maxi(ceili(_time_remaining), 0))


func _on_countdown_finished() -> void:
	_counting = false
	if auto_advance_to_terraforming and StateManager.state == StateManager.curr_state.Prepare:
		StateManager.go(StateManager.curr_state.Terraforming)
