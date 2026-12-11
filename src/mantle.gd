class_name Mantle
extends Node3D

@export var terrain_manager: TerrainManager
@export var planetoid: Planetoid

enum MotionMode { IDLE, FLOCK, DANCE, WIGGLE }

const MAX_POPULATION := 300
const LAND_SAMPLE_COUNT := 512
const MAX_SPAWN_ATTEMPTS := 100
const DEATH_FADE_DURATION := 0.4

@export var shore_margin := 0.0
@export var surface_clearance := 0.005
@export_range(0.01, 0.5) var water_probe_angle := 0.18
@export var water_avoidance_weight := 2.0
@export var visible_attraction_weight := 3.0
@export var idle_speed := 0.5
@export var active_speed := 1
@export var jump_height := 0.18
@export_range(0.1, 2.0) var jump_duration := 0.45

@export_group("Life conditions")
@export var humidity_optimum := 0.5
@export var temperature_optimum := 0.5
@export_range(0.01, 1.0) var climate_tolerance := 0.5
@export var min_lifespan := 5.0
@export var max_lifespan := 20.0

@export_group("Flocking")
@export_range(0.05, 1.5) var neighbor_angle := 0.65
@export_range(0.01, 0.5) var separation_angle := 0.16
@export var separation_weight := 1.6
@export var alignment_weight := 2.0
@export var cohesion_weight := 1.2
@export var flock_acceleration := 5.0

var _directions := PackedVector3Array()
var _velocities := PackedVector3Array()
var _jump_elapsed := PackedFloat32Array()
var _jump_strength := PackedFloat32Array()
var _phases := PackedFloat32Array()
var _ages := PackedFloat32Array()
var _lifespans := PackedFloat32Array()
var _death_elapsed := PackedFloat32Array()
var _dying := PackedByteArray()
var _held_notes: Dictionary = {}
var _debug_held_modes: Dictionary = {}
var _multimesh: MultiMesh
var _capacity := 0
var _capacity_timer := 0.0
var _simulation_time := 0.0
var _spawn_started := false
var _pebble_radius := 0.05

@onready var climate_controller: ClimateController = planetoid.get_node_or_null("ClimateController") as ClimateController
@onready var pebble_renderer: MultiMeshInstance3D = $PebbleRenderer

#region Scene lifecycle

func _ready() -> void:
	_multimesh = pebble_renderer.multimesh
	if _multimesh == null:
		push_error("Mantle: PebbleRenderer needs a MultiMesh resource")
		return
	var mesh_size := _multimesh.mesh.get_aabb().size
	_pebble_radius = maxf(mesh_size.x, maxf(mesh_size.y, mesh_size.z)) * 0.5 * 1.3
	
	_multimesh.instance_count = maxi(_multimesh.instance_count, MAX_POPULATION)
	_multimesh.visible_instance_count = 0

	if terrain_manager == null:
		push_error("Mantle: TerrainManager is not assigned")
		return
	if terrain_manager.quadsphere == null:
		push_error("Mantle: TerrainManager has no QuadSphere")
		return

	if not terrain_manager.chunks_rebuilt.is_connected(_on_final_chunks_rebuilt):
		terrain_manager.chunks_rebuilt.connect(_on_final_chunks_rebuilt)

	var chunks := terrain_manager.get_chunks()
	if not chunks.is_empty():
		_on_final_chunks_rebuilt(chunks.size())


func _process(delta: float) -> void:
	if not _spawn_started:
		return

	_simulation_time += delta
	_capacity_timer += delta
	if _capacity_timer >= 0.5:
		_capacity_timer = 0.0
		_recompute_capacity()

	_update_lifetimes(delta)
	for i in _jump_elapsed.size():
		var jump_elapsed := _jump_elapsed[i]
		if not is_finite(jump_elapsed):
			jump_elapsed = jump_duration
		_jump_elapsed[i] = minf(jump_elapsed + delta, jump_duration)
	var control := _current_motion()
	_step_agents(delta, control["mode"], control["intensity"])
	_update_render_positions()



func _on_source_mesh_changed() -> void:
	terrain_manager.chunks_rebuilt.connect(_on_final_chunks_rebuilt, CONNECT_ONE_SHOT)


func _on_final_chunks_rebuilt(chunk_count: int) -> void:
	if chunk_count <= 0 or _spawn_started:
		return

	_spawn_started = true
	var height_extent := maxf(
		absf(terrain_manager.get_min_height()),
		absf(terrain_manager.get_max_height())
	)
	var extent := planetoid.get_base_radius() + height_extent + jump_height + surface_clearance + 0.1
	_multimesh.custom_aabb = AABB(
		Vector3(-extent, -extent, -extent),
		Vector3.ONE * extent * 2.0
	)
	_recompute_capacity()

#endregion

#region Movement

func _step_agents(delta: float, mode: int, intensity: float) -> void:
	var next_directions := _directions.duplicate()
	var next_velocities := _velocities.duplicate()
	var visible_target := Vector3.ZERO
	var attract_to_visible := false
	if not _held_notes.is_empty():
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			visible_target = terrain_manager.to_local(camera.global_position).normalized()
			attract_to_visible = visible_target.is_finite() and visible_target.length_squared() > 0.000001

	for i in _directions.size():
		if _dying[i] != 0:
			continue
		var direction := _directions[i]
		if not direction.is_finite() or direction.length_squared() < 0.000001:
			direction = Vector3.UP
		else:
			direction = direction.normalized()
		next_directions[i] = direction
		var velocity := _velocities[i]
		if not velocity.is_finite():
			velocity = Vector3.ZERO
		velocity = velocity.slide(direction)
		var separation := Vector3.ZERO
		var alignment := Vector3.ZERO
		var cohesion := Vector3.ZERO
		var neighbor_count := 0

		for j in _directions.size():
			if i == j or _dying[j] != 0:
				continue

			var other_direction := _directions[j]
			if not other_direction.is_finite() or other_direction.length_squared() < 0.000001:
				continue
			other_direction = other_direction.normalized()
			var angle := direction.angle_to(other_direction)
			if angle > neighbor_angle:
				continue

			var toward_neighbor := other_direction - direction * direction.dot(other_direction)
			if toward_neighbor.length_squared() < 0.000001:
				continue

			if angle < separation_angle:
				separation -= toward_neighbor.normalized() * (1.0 - angle / separation_angle)

			var other_velocity := _velocities[j]
			if other_velocity.is_finite():
				alignment += other_velocity.slide(direction)
			cohesion += toward_neighbor
			neighbor_count += 1

		var steering := Vector3.ZERO
		if neighbor_count > 0:
			var inverse_count := 1.0 / float(neighbor_count)
			var target_speed := idle_speed
			if mode != MotionMode.IDLE:
				target_speed = lerpf(idle_speed, active_speed, intensity)
			var average_alignment := (alignment * inverse_count).normalized() * target_speed
			var alignment_force := average_alignment - velocity
			var cohesion_direction := cohesion * inverse_count
			var cohesion_force := cohesion_direction.normalized() * target_speed - velocity
			var flock_strength := 1.0 if mode == MotionMode.IDLE else 1.5

			steering += separation * separation_weight
			steering += alignment_force * alignment_weight * flock_strength
			steering += cohesion_force * cohesion_weight * flock_strength
			steering *= flock_acceleration

		var helper := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
		var tangent_a := direction.cross(helper).normalized()
		var tangent_b := direction.cross(tangent_a).normalized()
		var phase := _simulation_time * TAU + _phases[i]

		if mode == MotionMode.DANCE:
			steering += tangent_a * sin(phase) * intensity
		elif mode == MotionMode.WIGGLE:
			var wiggle_phase := phase * 4.0
			steering += (tangent_a * sin(wiggle_phase) + tangent_b * cos(wiggle_phase)) * intensity

		if attract_to_visible:
			var toward_visible := visible_target - direction * direction.dot(visible_target)
			if toward_visible.length_squared() < 0.000001 and direction.dot(visible_target) < 0.0:
				toward_visible = tangent_a
			if toward_visible.length_squared() > 0.000001:
				steering += toward_visible.normalized() * visible_attraction_weight

		steering += _water_avoidance_force(direction) * water_avoidance_weight
		steering = steering.slide(direction)
		if not steering.is_finite():
			steering = Vector3.ZERO
		velocity += steering * delta
		if not velocity.is_finite():
			velocity = Vector3.ZERO

		var speed_limit := idle_speed
		if mode != MotionMode.IDLE:
			speed_limit = lerpf(idle_speed, active_speed, intensity)
		velocity = velocity.limit_length(speed_limit)

		var height: float = terrain_manager.heightmap.sample(direction)
		if not is_finite(height):
			next_velocities[i] = Vector3.ZERO
			continue
		var radius := maxf(planetoid.get_base_radius() + height, 0.001)
		var candidate := (direction + velocity * delta / radius).normalized()
		if not candidate.is_finite() or candidate.length_squared() < 0.000001:
			next_directions[i] = direction
			next_velocities[i] = Vector3.ZERO
			continue

		if _is_land(candidate):
			next_directions[i] = candidate
			next_velocities[i] = velocity.slide(candidate)
		else:
			var shore_direction := _last_land_direction(direction, candidate)
			var toward_water := (candidate - direction * direction.dot(candidate)).normalized()
			if toward_water.length_squared() > 0.000001:
				var along_shore := velocity.slide(toward_water).slide(direction)
				if along_shore.length_squared() < 0.000001:
					along_shore = direction.cross(toward_water).normalized() * idle_speed
				velocity = along_shore
			else:
				velocity = velocity.slide(direction)

			next_directions[i] = shore_direction
			next_velocities[i] = velocity.slide(shore_direction)

	_directions = next_directions
	_velocities = next_velocities


func _last_land_direction(start: Vector3, end: Vector3) -> Vector3:
	if not start.is_finite() or start.length_squared() < 0.000001:
		return Vector3.UP
	if not end.is_finite() or end.length_squared() < 0.000001:
		return start.normalized()
	start = start.normalized()
	end = end.normalized()
	var last_land := start
	var low := 0.0
	var high := 1.0
	for _iteration in 8:
		var midpoint := (low + high) * 0.5
		var probe := start.slerp(end, midpoint).normalized()
		if _is_land(probe):
			last_land = probe
			low = midpoint
		else:
			high = midpoint
	return last_land


func _water_avoidance_force(direction: Vector3) -> Vector3:
	var helper := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
	var tangent_a := direction.cross(helper).normalized()
	var tangent_b := direction.cross(tangent_a).normalized()
	var force := Vector3.ZERO

	for sample_index in 8:
		var angle := TAU * float(sample_index) / 8.0
		var tangent := tangent_a * cos(angle) + tangent_b * sin(angle)
		var probe := (direction * cos(water_probe_angle) + tangent * sin(water_probe_angle)).normalized()
		if not _is_land(probe):
			force -= tangent

	return force.normalized() if force.length_squared() > 0.000001 else Vector3.ZERO

#endregion

#region Agent lifetime and motion

func _update_lifetimes(delta: float) -> void:
	for i in range(_directions.size() - 1, -1, -1):
		if _dying[i] != 0:
			_death_elapsed[i] += delta
			if _death_elapsed[i] >= DEATH_FADE_DURATION:
				_remove_pebble(i)
			continue

		_ages[i] += delta
		if _ages[i] >= _lifespans[i] or not _is_land(_directions[i]):
			_begin_death(i)


func _begin_death(index: int) -> void:
	if _dying[index] != 0:
		return

	_dying[index] = 1
	_death_elapsed[index] = 0.0
	_velocities[index] = Vector3.ZERO


func _remove_pebble(index: int) -> void:
	_directions.remove_at(index)
	_velocities.remove_at(index)
	_jump_elapsed.remove_at(index)
	_jump_strength.remove_at(index)
	_phases.remove_at(index)
	_ages.remove_at(index)
	_lifespans.remove_at(index)
	_death_elapsed.remove_at(index)
	_dying.remove_at(index)


func _current_motion() -> Dictionary:
	if not _debug_held_modes.is_empty():
		var latest_debug_mode: Variant = _debug_held_modes.keys()[-1]
		return {"mode": int(latest_debug_mode), "intensity": 1.0}

	if _held_notes.is_empty():
		return {"mode": MotionMode.IDLE, "intensity": 0.0}

	var latest_id: Variant = _held_notes.keys()[-1]
	var note: Dictionary = _held_notes[latest_id]
	var pitch: float = note["pitch"]
	var mode := MotionMode.FLOCK

	if pitch >= 0.333 and pitch < 0.666:
		mode = MotionMode.DANCE
	elif pitch >= 0.666:
		mode = MotionMode.WIGGLE

	return {"mode": mode, "intensity": float(note["intensity"])}

#endregion


#region Inputs

func _on_normalized_note_event(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if not note_down:
		_held_notes.erase(note_id)
		return

	_held_notes.erase(note_id)
	_held_notes[note_id] = {
		"pitch": clampf(pitch, 0.0, 1.0),
		"intensity": clampf(float(velocity) / 127.0, 0.0, 1.0),
	}

	if _directions.size() < _capacity:
		_spawn_one()
		_spawn_one()
		_spawn_one()
		_spawn_one()
		_spawn_one()
	_trigger_jump(velocity)


func _trigger_jump(velocity: int) -> void:
	var strength := clampf(float(velocity) / 127.0, 0.0, 1.0)
	for i in _jump_elapsed.size():
		_jump_elapsed[i] = 0.0
		_jump_strength[i] = strength


func handle_debug_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var debug_mode := _debug_mode_for_key(event)
		if debug_mode >= 0:
			if event.pressed and not event.echo:
				_debug_held_modes[debug_mode] = true
			elif not event.pressed:
				_debug_held_modes.erase(debug_mode)

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_trigger_jump(127)

	if event.is_action_pressed("pebbles"):
		_spawn_one()


func stop_input() -> void:
	_held_notes.clear()
	_debug_held_modes.clear()


func _debug_mode_for_key(event: InputEventKey) -> int:
	if event.physical_keycode == KEY_QUOTELEFT:
		return MotionMode.DANCE
	if event.physical_keycode == KEY_APOSTROPHE:
		return MotionMode.IDLE
	if event.physical_keycode == KEY_BRACKETRIGHT:
		return MotionMode.WIGGLE
	if event.physical_keycode == KEY_F:
		return MotionMode.FLOCK

	var key_codes := [event.keycode, event.key_label, event.unicode]
	if KEY_P in key_codes or 112 in key_codes:
		return MotionMode.FLOCK
	if 246 in key_codes or 214 in key_codes:
		return MotionMode.DANCE
	if 229 in key_codes or 197 in key_codes:
		return MotionMode.WIGGLE
	if 228 in key_codes or 196 in key_codes:
		return MotionMode.IDLE
	return -1


#endregion


#region Rendering

func _update_render_positions() -> void:
	if _multimesh == null:
		return

	for i in _directions.size():
		var direction := _directions[i]
		if not direction.is_finite() or direction.length_squared() < 0.000001:
			direction = Vector3.UP
		else:
			direction = direction.normalized()
		_directions[i] = direction
		var height: float = terrain_manager.heightmap.sample(direction)
		if not is_finite(height):
			height = 0.0
		var surface_position := direction * (
			planetoid.get_base_radius() + height + _pebble_radius + surface_clearance
		)
		var jump_progress := clampf(_jump_elapsed[i] / jump_duration, 0.0, 1.0)
		if not is_finite(jump_progress):
			jump_progress = 1.0
		surface_position += direction * sin(PI * jump_progress) * jump_height * _jump_strength[i]
		var world_position := terrain_manager.to_global(surface_position)
		var renderer_position := pebble_renderer.to_local(world_position)
		if not renderer_position.is_finite():
			renderer_position = Vector3.ZERO

		var fade := 0.0
		if _dying[i] != 0:
			fade = clampf(_death_elapsed[i] / DEATH_FADE_DURATION, 0.0, 1.0)

		var instance_scale := Vector3(
			lerpf(1.0, 1.3, fade),
			lerpf(1.0, 0.04, fade),
			1.0
		)
		var basis := Basis(
			Vector3(instance_scale.x, 0.0, 0.0),
			Vector3(0.0, instance_scale.y, 0.0),
			Vector3(0.0, 0.0, instance_scale.z)
		)

		_multimesh.set_instance_transform(i, Transform3D(basis, renderer_position))
		_multimesh.set_instance_color(i, Color(1.0, 1.0, 1.0, 1.0 - fade))

	_multimesh.visible_instance_count = _directions.size()

#endregion

#region Climate-based capacity

func _climate_suitability(value: float, optimum: float) -> float:
	return 1.0 - clampf(absf(value - optimum) / climate_tolerance, 0.0, 1.0)

func _recompute_capacity() -> void:
	var land_count := 0
	var golden_angle := 2.39996323

	for i in LAND_SAMPLE_COUNT:
		var y := 1.0 - 2.0 * (float(i) + 0.5) / LAND_SAMPLE_COUNT
		var ring_radius := sqrt(1.0 - y * y)
		var angle := golden_angle * i
		var direction := Vector3(ring_radius * cos(angle), y, ring_radius * sin(angle))
		if _is_land(direction):
			land_count += 1

	var land_fraction := float(land_count) / LAND_SAMPLE_COUNT
	var humidity := climate_controller.get_humidity()
	var temperature := climate_controller.get_temperature()
	var climate_score := _climate_suitability(humidity, humidity_optimum) * _climate_suitability(temperature, temperature_optimum)
	_capacity = floori(MAX_POPULATION * land_fraction * climate_score)

#endregion

#region Spawning and surface helpers

func _random_visible_direction() -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return _random_direction()

	var center := terrain_manager.to_local(camera.global_position).normalized()
	var helper := Vector3.UP if absf(center.y) < 0.99 else Vector3.RIGHT
	var tangent_a := center.cross(helper).normalized()
	var tangent_b := center.cross(tangent_a).normalized()

	var half_angle := deg_to_rad(55.0)
	var cos_angle := randf_range(cos(half_angle), 1.0)
	var sin_angle := sqrt(1.0 - cos_angle * cos_angle)
	var angle := randf_range(0.0, TAU)

	return (
		center * cos_angle
		+ tangent_a * cos(angle) * sin_angle
		+ tangent_b * sin(angle) * sin_angle
	).normalized()

func _random_direction() -> Vector3:
	var y := randf_range(-1.0, 1.0)
	var angle := randf_range(0.0, TAU)
	var ring_radius := sqrt(1.0 - y * y)
	return Vector3(ring_radius * cos(angle), y, ring_radius * sin(angle))

func _is_land(direction: Vector3) -> bool:
	if not direction.is_finite() or direction.length_squared() < 0.000001:
		return false
	var height: float = terrain_manager.heightmap.sample(direction)
	return is_finite(height) and height >= planetoid.get_water_level() + shore_margin

func _spawn_one() -> bool:
	if _directions.size() >= _capacity:
		return false

	for attempt in MAX_SPAWN_ATTEMPTS:
		var direction := _random_visible_direction()
		if not _is_land(direction):
			continue

		_ages.append(0.0)
		_lifespans.append(randf_range(min_lifespan, max_lifespan))
		_death_elapsed.append(0.0)
		_dying.append(0)
		_directions.append(direction)
		_velocities.append(_random_tangent(direction) * idle_speed)
		_jump_elapsed.append(jump_duration)
		_jump_strength.append(0.0)
		_phases.append(randf() * TAU)
		_update_render_positions()
		print("Guys: %d of %d" % [_directions.size(), _capacity])
		return true

	return false

func _random_tangent(direction: Vector3) -> Vector3:
	var helper := Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT
	var tangent_a := direction.cross(helper).normalized()
	var tangent_b := direction.cross(tangent_a).normalized()
	var angle := randf_range(0.0, TAU)
	return (tangent_a * cos(angle) + tangent_b * sin(angle)).normalized()

#endregion
