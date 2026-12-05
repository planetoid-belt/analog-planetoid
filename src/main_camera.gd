extends Camera3D
## This mf will have to handle 

## These things will be updated. 

## We want to keep track of all planetoids in the scene somehow. 
## Actually, I think the state manager should have this instead lol. 
var planetoids: Array[Node3D]

var current_planetoid: Node3D

var idle_anchor: Node3D

var active_anchor: Node3D

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
