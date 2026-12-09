# For UI screen, with configurable slide/fade transition on state changes.
extends Control

signal screen_shown
signal screen_hidden

# Dropdown in the inspector, order must match StateManager.curr_state
@export_enum("Attract", "Prepare", "TerrainPass", "ClimatePass", "ShrubberyPass", "Finished", "Galaxy") var show_in: int = 0

@export_group("Transition")
## Starting offset_transform_position relative to rest when entering this state.
@export var slide_in_offset: Vector2 = Vector2(0.0, 48.0)

## Ending offset_transform_position relative to rest when leaving this state (used if out_duration > 0).
@export var slide_out_offset: Vector2 = Vector2(0.0, -32.0)

## How long the slide/fade-in transition takes (0 for instant).
@export_range(0.0, 2.0, 0.01) var in_duration: float = 0.35

## Optional delay before starting the slide/fade-in transition.
@export_range(0.0, 2.0, 0.01) var in_delay: float = 0.0

## How long the slide/fade-out transition takes (0 hides immediately).
@export_range(0.0, 2.0, 0.01) var out_duration: float = 0.0

## Fade modulate alpha alongside the slide transition.
@export var fade: bool = true

## Tween curve used for slide/fade transitions.
@export var transition_type: Tween.TransitionType = Tween.TRANS_CUBIC

## Easing used when entering this state.
@export var ease_in_type: Tween.EaseType = Tween.EASE_OUT

## Easing used when leaving this state.
@export var ease_out_type: Tween.EaseType = Tween.EASE_IN

## Play the slide-in transition on startup if StateManager starts in this state.
@export var animate_on_ready: bool = false

var _base_offset_position: Vector2
var _base_alpha: float = 1.0
var _is_shown: bool = false
var _tween: Tween


func _ready() -> void:
	offset_transform_enabled = true
	_base_offset_position = offset_transform_position
	_base_alpha = modulate.a

	StateManager.change_state.connect(_on_change_state)

	_is_shown = (StateManager.state == show_in)
	if _is_shown and animate_on_ready:
		_play_in()
	else:
		visible = _is_shown
		offset_transform_position = _base_offset_position
		modulate.a = _base_alpha


func _on_change_state(new_state: int) -> void:
	var should_show := (new_state == show_in)
	if should_show == _is_shown:
		return
	_is_shown = should_show

	if _is_shown:
		_play_in()
	else:
		_play_out()


func _play_in() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null

	visible = true
	screen_shown.emit()

	if in_duration <= 0.0 and in_delay <= 0.0:
		offset_transform_position = _base_offset_position
		modulate.a = _base_alpha
		return

	offset_transform_position = _base_offset_position + slide_in_offset
	if fade:
		modulate.a = 0.0
	else:
		modulate.a = _base_alpha

	_tween = create_tween()
	if in_delay > 0.0:
		_tween.tween_interval(in_delay)

	var duration := maxf(in_duration, 0.001)
	_tween.tween_property(self, "offset_transform_position", _base_offset_position, duration).set_trans(transition_type).set_ease(ease_in_type)
	if fade:
		_tween.parallel().tween_property(self, "modulate:a", _base_alpha, duration).set_trans(transition_type).set_ease(ease_in_type)


func _play_out() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null

	if not visible or out_duration <= 0.0:
		_finish_hide()
		return

	_tween = create_tween()
	_tween.tween_property(self, "offset_transform_position", _base_offset_position + slide_out_offset, out_duration).set_trans(transition_type).set_ease(ease_out_type)
	if fade:
		_tween.parallel().tween_property(self, "modulate:a", 0.0, out_duration).set_trans(transition_type).set_ease(ease_out_type)
	_tween.finished.connect(_finish_hide, CONNECT_ONE_SHOT)


func _finish_hide() -> void:
	if _is_shown:
		return
	visible = false
	offset_transform_position = _base_offset_position
	modulate.a = _base_alpha
	screen_hidden.emit()
