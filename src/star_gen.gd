extends WorldEnvironment

@export var num_stars_press: float = 0.10

## Duration in seconds for stars_per to fade back to 0.0 after input (0 disables fade-out).
@export_range(0.0, 60.0, 0.1) var fade_out_duration: float = 5.0

var _sky_material: ShaderMaterial
var _current_fill: float = 0.0
var _fade_tween: Tween


func _ready() -> void:
	if environment and environment.sky and environment.sky.sky_material is ShaderMaterial:
		_sky_material = environment.sky.sky_material
		_set_stars_per(0.0)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("stars"):
		trigger_stars()


func _on_midi_event(event: InputEventMIDI = null) -> void:
	if event == null or (event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0):
		trigger_stars()


func trigger_stars() -> void:
	if not _sky_material:
		return

	if _fade_tween != null:
		_fade_tween.kill()
		_fade_tween = null

	_set_stars_per(clampf(_current_fill + num_stars_press, 0.0, 1.0))

	if fade_out_duration > 0.0 and _current_fill > 0.0:
		_fade_tween = create_tween()
		_fade_tween.set_trans(Tween.TRANS_LINEAR)
		_fade_tween.tween_method(_set_stars_per, _current_fill, 0.0, fade_out_duration)


func _set_stars_per(value: float) -> void:
	_current_fill = value
	if _sky_material:
		_sky_material.set_shader_parameter("stars_per", _current_fill)
