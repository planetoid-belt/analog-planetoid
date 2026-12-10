class_name PlanetoidManager
extends Node3D
## Owns every planetoid in the galaxy (its children) and spawns new ones.
##
## A new planet is always "prepared" one round ahead, so it never pops up while the galaxy is shown.
## Each new planet gets its own orbit around [member sun], one [member orbit_spacing] further out
## than the outermost existing planet.
##
## Flow (driven by StateManager):[br]
## - entering a pass/Create state: the prepared planet becomes [member active_planetoid]
##   (the only editable one) and the next planet is prepared[br]
## - leaving Create to Finished/Galaxy: the active planet is finished, [member active_planetoid] = null[br]
## - cancel (Create -> Attract): the active planet is reset and becomes the next prepared one

signal planetoid_spawned(planetoid: Planetoid) ## A new planetoid was created and placed on its orbit.
signal active_planetoid_changed(planetoid: Planetoid) ## The editable planet changed (null = none).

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
## The only planet that may be edited right now (null outside Create).
var active_planetoid: Planetoid = null
## Planets spawned and waiting for a player (first = next one to be used).
var _prepared: Array[Planetoid] = []
var _in_create := false
var _spawn_count := 0

## The planet finished most recently (shown after finishing), or null.
var last_finished_planetoid: Planetoid = null
#endregion


#region Lifecycle
func _ready() -> void:
	StateManager.change_state.connect(_on_state_changed)
	_spawn_prepared.call_deferred() # deferred: the Sun and existing planets are fully ready by then


func _spawn_prepared() -> void:
	_prepared.append(spawn_planetoid())


func _on_state_changed(new_state: StateManager.curr_state) -> void:
	# While the passes exist, all 3 count as one Create.
	# After the StateManager refactor, replace with:
	#   var creating := new_state == StateManager.curr_state.Create
	var creating := StateManager.is_pass_state(new_state) # the 3 passes count as one Create
	if creating == _in_create:
		return # e.g. TerrainPass -> ClimatePass: same planet, nothing to do
	_in_create = creating
	if creating:
		_start_create()
	elif new_state == StateManager.curr_state.Attract:
		_cancel_create()
	else:
		_finish_create()
#endregion


#region Create Flow
## The prepared planet becomes the active one; prepare the next if none is waiting.
func _start_create() -> void:
	if _prepared.is_empty():
		_prepared.append(spawn_planetoid())
	_set_active(_prepared.pop_front())
	if _prepared.is_empty():
		_prepared.append(spawn_planetoid()) # ready for the next player, while nobody sees the galaxy


## The player is done: the planet stays in the galaxy, nothing is editable.
func _finish_create() -> void:
	last_finished_planetoid = active_planetoid
	print("PlanetoidManager: finished ", active_planetoid.name if active_planetoid else "<none>")
	_set_active(null)


## Cancelled mid-creation: reuse the planet for the next player.
func _cancel_create() -> void:
	var planet := active_planetoid
	_set_active(null)
	if planet != null:
		# TODO: planet.reset()
		_prepared.push_front(planet)
		print("PlanetoidManager: cancelled, ", planet.name, " will be reused")


func _set_active(planet: Planetoid) -> void:
	active_planetoid = planet
	print("PlanetoidManager: active = ", planet.name if planet else "<none>")
	active_planetoid_changed.emit(planet)
#endregion


#region API
## The only planet that may be edited right now, or null.
func get_active_planetoid() -> Planetoid:
	return active_planetoid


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
	_spawn_count += 1
	planet.name = "Planetoid_%02d" % _spawn_count
	planet.position = to_local(target) # set before add_child: Orbit reads the position in its _ready

	var orbit := Node.new()
	orbit.name = "Orbit"
	orbit.set_script(ORBIT_SCRIPT)
	orbit.set("center", sun)
	orbit.set("speed", orbit_speed)
	planet.add_child(orbit)

	add_child(planet)
	print("PlanetoidManager: spawned ", planet.name, " on orbit ", snappedf(radius, 0.1))
	planetoid_spawned.emit(planet)
	return planet


## The planet the next player will get, or null.
func get_next_planetoid() -> Planetoid:
	return _prepared[0] if not _prepared.is_empty() else null


## What the camera should look at: the active planet, else the last finished one, else the next one.
func get_focus_planetoid() -> Planetoid:
	if active_planetoid != null:
		return active_planetoid
	if last_finished_planetoid != null:
		return last_finished_planetoid
	return get_next_planetoid()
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
