extends WorldEnvironment

@export var num_stars_press: float = 0.10 

var _sky_material: ShaderMaterial
var _current_fill: float = 0.0

func _ready() -> void:
	if environment and environment.sky and environment.sky.sky_material is ShaderMaterial:
		_sky_material = environment.sky.sky_material
		_sky_material.set_shader_parameter("stars_per", 0.0)

	pass # Replace with function body.


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("stars"):
		trigger_stars()
		
# Called when the node enters the scene tree for the first time.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func trigger_stars() -> void:
	if not _sky_material or _current_fill >= 1.0: 
		return
	_current_fill = clampf(_current_fill + num_stars_press, 0.0, 1.0)
	_sky_material.set_shader_parameter("stars_per", _current_fill) # Send new value to shader
