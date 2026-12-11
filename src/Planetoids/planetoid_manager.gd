class_name PlanetoidManager
extends Node3D
## Owns every planetoid in the galaxy (its children) and spawns new ones.
##
## A new planet is always "prepared" one round ahead, so it never pops up while the galaxy is shown.
## Each new planet gets its own orbit around [member sun], one [member orbit_spacing] further out
## than the outermost existing planet.
##
## Flow (driven by StateManager):[br]
## - entering Terraforming: the prepared planet becomes [member active_planetoid]
##   (the only editable one) and the next planet is prepared[br]
## - leaving Terraforming to Finished/Galaxy: the active planet is finished, [member active_planetoid] = null[br]
## - cancel (Terraforming -> Attract): the active planet is reset and becomes the next prepared one

signal planetoid_spawned(planetoid: Planetoid) ## A new planetoid was created and placed on its orbit.
signal active_planetoid_changed(planetoid: Planetoid) ## The editable planet changed (null = none).
signal planetoid_saved(planetoid: Planetoid, save_id: String) ## A planetoid was written to user://planets.
signal initial_load_started(total_steps: int) ## Startup loading began (saved planetoids + initial prepared planet).
signal initial_load_progress(completed_steps: int, total_steps: int) ## Startup loading progress update.
signal initial_load_finished ## Startup loading completed.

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

@export_group("Persistence")
## Load saved planetoids from user://planets on startup.
@export var load_saved_on_start := true
## Automatically save each finished planetoid (maps, climate, plants, orbit, and MIDI) to user://planets.
@export var auto_save_on_finish := true
## MidiRecorder whose recorded chunks are saved with finished planetoids.
@export var midi_recorder: MidiRecorder
#endregion


#region State
## The only planet that may be edited right now (null outside Terraforming).
var active_planetoid: Planetoid = null
## Planets spawned and waiting for a player (first = next one to be used).
var _prepared: Array[Planetoid] = []
var _in_create := false
var _spawn_count := 0

## Startup loading status (used by LoadingScreen).
var is_initial_loading := true
var has_finished_initial_load := false

## The planet finished most recently (shown after finishing), or null.
var last_finished_planetoid: Planetoid = null
#endregion


#region Lifecycle
func _ready() -> void:
	StateManager.change_state.connect(_on_state_changed)
	if midi_recorder == null:
		var parent := get_parent()
		if parent != null:
			midi_recorder = parent.get_node_or_null("MidiInputHub/MidiRecorder") as MidiRecorder
	_initialize_planetoids.call_deferred() # deferred: the Sun and existing planets are fully ready by then


func _initialize_planetoids() -> void:
	is_initial_loading = true
	has_finished_initial_load = false

	var saved_ids := PlanetStorage.list_saved_planet_ids() if load_saved_on_start else PackedStringArray()
	var needs_prepared := _prepared.is_empty()
	var total_steps := saved_ids.size() + (1 if needs_prepared else 0)
	var completed_steps := 0
	initial_load_started.emit(total_steps)

	if not saved_ids.is_empty():
		var loaded_count := 0
		for saved_id in saved_ids:
			await get_tree().process_frame
			if not is_inside_tree():
				return
			var planet := spawn_planetoid()
			if planet != null:
				if PlanetStorage.load_planetoid(saved_id, planet):
					last_finished_planetoid = planet
					loaded_count += 1
				else:
					remove_child(planet)
					planet.queue_free()
			completed_steps += 1
			initial_load_progress.emit(completed_steps, total_steps)
		if loaded_count > 0:
			print("PlanetoidManager: loaded %d saved planetoid(s) from %s" % [loaded_count, PlanetStorage.PLANETS_DIR])

	if _prepared.is_empty():
		await get_tree().process_frame
		if not is_inside_tree():
			return
		_spawn_prepared()
		completed_steps += 1
		initial_load_progress.emit(completed_steps, total_steps)

	is_initial_loading = false
	has_finished_initial_load = true
	initial_load_finished.emit()


func _spawn_prepared() -> void:
	var planet := spawn_planetoid()
	if planet != null:
		_prepared.append(planet)


func _on_state_changed(new_state: StateManager.curr_state) -> void:
	var creating := StateManager.is_pass_state(new_state)
	if creating == _in_create:
		return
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
		_spawn_prepared()
	_set_active(_prepared.pop_front())
	if _prepared.is_empty():
		_spawn_prepared() # ready for the next player, while nobody sees the galaxy


## The player is done: the planet stays in the galaxy, nothing is editable.
func _finish_create() -> void:
	var finished_planet := active_planetoid
	last_finished_planetoid = finished_planet
	print("PlanetoidManager: finished ", finished_planet.name if finished_planet else "<none>")
	_set_active(null)
	if auto_save_on_finish and finished_planet != null:
		# Defer so MidiInputHub / MidiRecorder finish the active recording chunk on the same state signal first.
		_save_finished_planetoid.call_deferred(finished_planet)


## Cancelled mid-creation: reuse the planet for the next player.
func _cancel_create() -> void:
	var planet := active_planetoid
	_set_active(null)
	if planet != null:
		planet.reset()
		_prepared.push_front(planet)
		print("PlanetoidManager: cancelled, ", planet.name, " will be reused")


func _set_active(planet: Planetoid) -> void:
	active_planetoid = planet
	print("PlanetoidManager: active = ", planet.name if planet else "<none>")
	active_planetoid_changed.emit(planet)


func _save_finished_planetoid(planetoid: Planetoid) -> void:
	save_planetoid_to_disk(planetoid)
#endregion


#region API
## Saves [param planetoid] (plus any recorded MIDI chunks from [member midi_recorder]) to user://planets.
func save_planetoid_to_disk(planetoid: Planetoid) -> String:
	if planetoid == null or not is_instance_valid(planetoid):
		return ""
	var chunks: Array[SMF.SMFData] = []
	if midi_recorder != null:
		if midi_recorder.is_recording():
			midi_recorder.stop_recording()
		chunks = midi_recorder.completed_chunks.duplicate()
	var orbit_node := planetoid.get_node_or_null("Orbit")
	var saved_id := PlanetStorage.save_planetoid(planetoid, chunks, orbit_node)
	if not saved_id.is_empty():
		planetoid_saved.emit(planetoid, saved_id)
	return saved_id


## Loads all saved planetoids from user://planets onto consecutive orbits and returns how many loaded.
func load_saved_planetoids() -> int:
	var loaded_count := 0
	var saved_ids := PlanetStorage.list_saved_planet_ids()
	for saved_id in saved_ids:
		var planet := spawn_planetoid()
		if planet == null:
			continue
		if PlanetStorage.load_planetoid(saved_id, planet):
			last_finished_planetoid = planet
			loaded_count += 1
		else:
			remove_child(planet)
			planet.queue_free()
	if loaded_count > 0:
		print("PlanetoidManager: loaded %d saved planetoid(s) from %s" % [loaded_count, PlanetStorage.PLANETS_DIR])
	return loaded_count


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
	var target : Vector3
	if _in_create:
		target = sun.global_position + Vector3(0.0, 0.0, radius)
	else:
		target = sun.global_position + Vector3(cos(angle), 0.0, sin(angle)) * radius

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
