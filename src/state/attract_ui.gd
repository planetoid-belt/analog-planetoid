extends ColorRect

## Color that the rect changes to when a raw midi event occurs.
@export var interact_color: Color = Color.WHITE

## How quickly will interact color fade over time?
@export_range(0.01, 4, 0.01) var fade_time: float = 0.5

var _base_color: Color
var _fade_tween: Tween


func _ready() -> void:
	_base_color = color


func _on_raw_midi_event(_event: InputEventMIDI) -> void:
	if not is_inside_tree():
		return

	if _fade_tween != null:
		_fade_tween.kill()

	color = interact_color
	_fade_tween = create_tween()
	_fade_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(self, "color", _base_color, maxf(fade_time, 0.01))
