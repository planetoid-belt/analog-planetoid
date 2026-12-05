extends Node

@export var center: Node3D 
@export var speed: float = 10.0
@export var kep_exp: float = 1.5 

var planetoid: Node3D
var angle: float 
var radius: float
var rad_vel: float
var travelled: float = 0.0


# Called when the node enters the scene tree for the first time.

func _ready() -> void:
	planetoid = get_parent() as Node3D
	if center == null: 
		push_error("No valid target to orbit")
		set_process(false)
		return # Check if object has a center
		
	var off_loc := planetoid.global_position - center.global_position
	radius = maxf(Vector2(off_loc.x, off_loc.z).length(), 0.001) # calculates dist sqrt(a^2 + b^2)
	angle = atan2(off_loc.z, off_loc.x) # angle for position in space
	rad_vel = deg_to_rad(speed) * pow(radius/100.0, -kep_exp)
	

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	angle += rad_vel * delta
	travelled += rad_vel * delta
	planetoid.global_position = center.global_position + Vector3(cos(angle) * radius, 0.0,sin(angle)*radius)
	#planetoid.rotate_y(-rad_vel * delta)   # turn with the orbit
