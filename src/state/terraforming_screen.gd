class_name TerraformingScreen
extends StateScreen
## Limits Terraforming to [member duration_seconds] and updates a bottom progress bar.

@export_group("Timer")
## Maximum duration spent in Terraforming in seconds (1 playloop = 4 revolutions = 60 s).
@export_range(1.0, 300.0, 1.0) var duration_seconds: float = 60.0:
	set(value):
		duration_seconds = maxf(value, 1.0)
		if is_node_ready():
			_update_bar()

## Automatically finish Terraforming when [member duration_seconds] elapses.
@export var auto_finish_on_timeout: bool = true
## When true, the bar fills from 0% -> 100%; when false, it drains from 100% -> 0%.
@export var count_up: bool = true
## ProgressBar visualizing the Terraforming time limit. Defaults to child TerraformingProgress.
@export var progress_bar: ProgressBar

var _elapsed: float = 0.0
var _running: bool = false


func _ready() -> void:
	super._ready()
	if progress_bar == null:
		progress_bar = get_node_or_null("TerraformingProgress") as ProgressBar
	if progress_bar != null:
		progress_bar.min_value = 0.0
		progress_bar.max_value = 1.0
	if StateManager.state == show_in:
		_start_timer()
	else:
		_reset_bar()


func _on_change_state(new_state: int) -> void:
	super._on_change_state(new_state)
	if new_state == show_in:
		_start_timer()
	else:
		_stop_timer()


func _start_timer() -> void:
	_elapsed = 0.0
	_running = true
	_update_bar()
	if duration_seconds <= 0.0:
		_on_duration_finished()


func _stop_timer() -> void:
	_running = false


func _process(delta: float) -> void:
	if not _running:
		return
	if StateManager.state != show_in:
		_stop_timer()
		return
	_elapsed = minf(_elapsed + delta, duration_seconds)
	_update_bar()
	if _elapsed >= duration_seconds:
		_on_duration_finished()


func _update_bar() -> void:
	if progress_bar == null:
		return
	var ratio := clampf(_elapsed / maxf(duration_seconds, 0.001), 0.0, 1.0)
	progress_bar.value = ratio if count_up else (1.0 - ratio)


func _reset_bar() -> void:
	if progress_bar == null:
		return
	progress_bar.value = 0.0 if count_up else 1.0


func _on_duration_finished() -> void:
	_running = false
	if auto_finish_on_timeout and StateManager.state == StateManager.curr_state.Terraforming:
		StateManager.go(StateManager.curr_state.Finished)
