class_name CloudController
extends MeshInstance3D

@export var planet_radius: float = 2.8
@export var opacity: float = 0.9
@export var coverage: float = 0.5
@export var cloud_scale: float = 2.5

@export_group("MIDI wind")
@export var idle_speed: float = 0.03  # base speed
@export var min_speed: float = 0.1             
@export var max_speed: float = 1.0              
@export var low_note: int = 36             
@export var high_note: int = 84                 
@export var attack_time: float = 0.15      # seconds to reach the new speed
@export_range(0.0, 60.0, 0.1) var fade_out_duration: float = 5.0   # seconds back to base speed

var _mat: ShaderMaterial
var _phase := 0.0
var _swirl := 0.0
var _speed := 0.0
var _tween: Tween


func _ready() -> void:
	_speed = idle_speed

	var sphere := SphereMesh.new()
	sphere.radius = planet_radius 
	sphere.height = sphere.radius * 2.0
	sphere.radial_segments = 64
	sphere.rings = 32
	mesh = sphere

	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/clouds.gdshader")
	_mat.set_shader_parameter("opacity", opacity)
	_mat.set_shader_parameter("coverage", coverage)
	_mat.set_shader_parameter("cloud_scale", cloud_scale)
	material_override = _mat
	
	_mat.render_priority = 0

	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# same as stars script:
#func _on_midi_event(event: InputEventMIDI = null) -> void:
	#if event == null:
		#trigger(high_note)
	#elif event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0:
		#trigger(event.pitch)

func trigger(strength: float) -> void: 
	var peak := lerpf(min_speed, max_speed, clampf(strength, 0.0,1.0))
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_speed, _speed, peak, attack_time)          # speed up
	if fade_out_duration > 0.0:
		_tween.tween_method(_set_speed, peak, idle_speed, fade_out_duration)   # fade back

	
#func trigger(pitch: int) -> void:
	#var t := clampf(inverse_lerp(low_note, high_note, pitch), 0.0, 1.0)
	#var peak := lerpf(min_speed, max_speed, t)
#
	#if _tween != null:
		#_tween.kill()
	#_tween = create_tween()
	#_tween.tween_method(_set_speed, _speed, peak, attack_time)          # speed up
	#if fade_out_duration > 0.0:
		#_tween.tween_method(_set_speed, peak, idle_speed, fade_out_duration)   # fade back


func _set_speed(value: float) -> void:
	_speed = value


func _process(delta: float) -> void:
	# integrating speed into an angle, changing the speed never makes the clouds jump
	_phase = fmod(_phase + _speed * delta, TAU)
	_swirl += _speed * delta * 0.3
	_mat.set_shader_parameter("phase", _phase)
	_mat.set_shader_parameter("swirl", _swirl)
	
# test with keys: 
#func _unhandled_key_input(event: InputEvent) -> void:
	#if event is InputEventKey and event.pressed and not event.echo:
		#if event.keycode >= KEY_1 and event.keycode <= KEY_9:
			#trigger(low_note + (event.keycode - KEY_1) * 6)
