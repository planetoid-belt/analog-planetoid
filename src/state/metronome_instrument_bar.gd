extends ColorRect

@export_group("Width")
## How many pixels wider the ColorRect grows via offset_transform_scale when a MIDI note-on event occurs.
@export_range(0.0, 400.0, 1.0) var grow_width: float = 24.0

## How quickly the ColorRect grows in width on note-on (0 for instant).
@export_range(0.0, 1.0, 0.01) var grow_time: float = 0.08

## How long the ColorRect stays widened after note release before shrinking back.
@export_range(0.0, 10.0, 0.01) var shrink_hold_time: float = 0.0

## How long it takes for the ColorRect to shrink back to its base width (0 for instant).
@export_range(0.0, 4.0, 0.01) var shrink_time: float = 0.5

@export_group("Color")
## Enable changing color on MIDI input (disable to keep only the width animation).
@export var change_color: bool = false

## Color that the rect changes to when a raw midi event occurs.
@export var interact_color: Color = Color.WHITE

## How long the interact color stays before fading back after note release.
@export_range(0.0, 10.0, 0.01) var color_hold_time: float = 0.0

## How quickly will interact color fade back to base color over time?
@export_range(0.01, 4.0, 0.01) var fade_time: float = 0.5

var _base_color: Color
var _base_scale_x: float = 1.0
var _is_pressed: bool = false
var _color_tween: Tween
var _grow_tween: Tween
var _shrink_tween: Tween


func _ready() -> void:
	_base_color = color
	offset_transform_enabled = true
	_base_scale_x = offset_transform_scale.x


func _on_raw_midi_event(event: InputEventMIDI) -> void:
	if not is_inside_tree():
		return

	if event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0:
		_is_pressed = true

		if change_color:
			if _color_tween != null:
				_color_tween.kill()
			color = interact_color

		if _shrink_tween != null:
			_shrink_tween.kill()
		if _grow_tween != null:
			_grow_tween.kill()

		var target_scale_x := _get_target_scale_x()
		if grow_time > 0.0:
			_grow_tween = create_tween()
			_grow_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_grow_tween.tween_property(self, "offset_transform_scale:x", target_scale_x, grow_time)
		else:
			offset_transform_scale.x = target_scale_x
	elif event.message == MIDI_MESSAGE_NOTE_OFF or (event.message == MIDI_MESSAGE_NOTE_ON and event.velocity == 0):
		_is_pressed = false

		if change_color:
			if _color_tween != null:
				_color_tween.kill()
			_color_tween = create_tween()
			_color_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			if color_hold_time > 0.0:
				_color_tween.tween_interval(color_hold_time)
			_color_tween.tween_property(self, "color", _base_color, maxf(fade_time, 0.01))

		if _shrink_tween != null:
			_shrink_tween.kill()
		if _grow_tween != null and _grow_tween.is_running():
			if not _grow_tween.finished.is_connected(_start_shrink_tween):
				_grow_tween.finished.connect(_start_shrink_tween, CONNECT_ONE_SHOT)
		else:
			_start_shrink_tween()


func _get_target_scale_x() -> float:
	var base_width := size.x if size.x > 0.0 else custom_minimum_size.x
	if base_width <= 0.0:
		return _base_scale_x
	return _base_scale_x + (grow_width / base_width)


func _start_shrink_tween() -> void:
	if _is_pressed or not is_inside_tree():
		return

	if _shrink_tween != null:
		_shrink_tween.kill()

	_shrink_tween = create_tween()
	_shrink_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if shrink_hold_time > 0.0:
		_shrink_tween.tween_interval(shrink_hold_time)
	if shrink_time > 0.0:
		_shrink_tween.tween_property(self, "offset_transform_scale:x", _base_scale_x, shrink_time)
	else:
		_shrink_tween.tween_callback(func() -> void: offset_transform_scale.x = _base_scale_x)
