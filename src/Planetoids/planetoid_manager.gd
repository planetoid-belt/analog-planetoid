class_name PlanetoidManager
extends Node3D
## Owns every planetoid in the galaxy (its children) and spawns new ones.
##
## A new planet is always "prepared" one round ahead, so it never pops up while the galaxy is shown.
## Each new planet gets its own orbit around [member sun], one [member orbit_spacing] further out
## than the outermost existing planet.

signal planetoid_spawned(planetoid: Planetoid) ## A new planetoid was created and placed on its orbit.

const ORBIT_SCRIPT := preload("res://src/orbit.gd")

#region Exports
## Scene used for new planets.
@export var planetoid_scene: PackedScene = preload("res://packedScenes/planetoid.tscn")
## What the planets orbit around.
@export var sun: Node3D

@export_group("Orbits")
## Distance between two neighbouring orbits.
@export var orbit_spacing := 15.0
## Orbit radius of the first planet, if there are no planets yet.
@export var first_orbit_radius := 30.0
## Orbit speed given to new planets (orbit.gd "speed").
@export var orbit_speed := 1.0
#endregion


#region State
## Planets spawned and waiting for a player (first = next one to be used).
var _prepared: Array[Planetoid] = []
#endregion


#region Lifecycle
func _ready() -> void:
	_spawn_prepared.call_deferred() # deferred: the Sun and existing planets are fully ready by then


func _spawn_prepared() -> void:
	_prepared.append(spawn_planetoid())
#endregion


#region API
## All planetoids managed here (finished, active and prepared).
func get_planetoids() -> Array[Planetoid]:
	var out: Array[Planetoid] = []
	for child in get_children():
		if child is Planetoid:
			out.append(child)
	return out


## Creates a new planetoid on a new outer orbit at a random angle, and returns it.
func spawn_planetoid() -> Planetoid:
	if sun == null:
		push_error("PlanetoidManager: assign the Sun")
		return null
	var radius := _next_orbit_radius()
	var angle := randf() * TAU
	var target := sun.global_position + Vector3(cos(angle), 0.0, sin(angle)) * radius

	var planet := planetoid_scene.instantiate() as Planetoid
	planet.name = "Planetoid"
	planet.position = to_local(target) # set before add_child: Orbit reads the position in its _ready

	var orbit := Node.new()
	orbit.name = "Orbit"
	orbit.set_script(ORBIT_SCRIPT)
	orbit.set("center", sun)
	orbit.set("speed", orbit_speed)
	planet.add_child(orbit)

	add_child(planet, true) # true = readable unique name (Planetoid2, Planetoid3, ...)
	print("PlanetoidManager: spawned ", planet.name, " on orbit ", snappedf(radius, 0.1))
	planetoid_spawned.emit(planet)
	return planet
#endregion


#region Orbits
## One orbit_spacing further out than the outermost planet (distance in the orbit plane).
func _next_orbit_radius() -> float:
	var max_radius := -1.0
	for p in get_planetoids():
		var offset := p.global_position - sun.global_position
		max_radius = maxf(max_radius, Vector2(offset.x, offset.z).length())
	if max_radius < 0.0:
		return first_orbit_radius
	return max_radius + orbit_spacing
#endregion
