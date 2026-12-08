class_name PlantController
extends Node
## Shrubbery placement controls: each held note grows one grove of plants.
##
## [method start_grove] (note on): plants a small grove at a random valid spot on the visible side.
## Pitch = preferred elevation: low notes favour the coast and seabed, high notes the mountains.[br]
## While held: the grove spreads every [member spread_interval] seconds, next to its own trees,
## until [member max_grove_size] or until there is no more room.[br]
## [method end_grove] (note off): the grove stops growing.[br]
## Several held notes = several groves. Velocity = how many trees are added per step.
##
## If no valid spot is found for a new grove, PlantManager emits placement_failed.

const NUM_SLOTS := 6 ## number of keyboard keys (actions plant_1..plant_N)

#region Exports
## The PlantManager this controller plants with.
@export var plant_manager: PlantManager

@export_group("Placement")
## How far from the camera-facing point a new grove may start, in degrees. 90 = the horizon.
@export_range(0.0, 90.0) var visible_angle_deg := 55.0
## New groves start between this latitude north and south.
@export_range(0.0, 90.0) var max_latitude_deg := 60.0
## Random spots tried when starting a grove. More = pitch is followed more closely.
@export var seed_candidates := 40

@export_group("Grove")
## Trees planted immediately on note on (a quick tap gives a grove this big).
@export var start_size := 3
## A grove stops growing at this many trees.
@export var max_grove_size := 25
## Seconds between growth steps while a note is held.
@export var spread_interval := 0.25
## New trees appear within this many degrees of an existing tree of the grove.
@export var spread_radius_deg := 5.0
## Trees added per growth step at full velocity (at least 1).
@export var max_trees_per_step := 3
## Random spots tried per new tree.
@export var spread_candidates := 12
## The grove stops after this many failed growth attempts in a row (no room left).
@export var max_failed_spreads := 3
#endregion


#region State
## Growing groves (held notes): id -> { "category", "trees": Array[Vector3], "per_step": int, "fails": int }
var _groves: Dictionary = {}
var _tick_timer := 0.0
#endregion


#region Lifecycle & Input
## Keyboard adapter: actions plant_1..6 act as a 6-note instrument (plant_1 = lowest).
func _unhandled_input(event: InputEvent) -> void:
	for i in range(1, NUM_SLOTS + 1):
		var action := "plant_%d" % i
		if event.is_action_pressed(action):
			start_grove("keys_%d" % i, _slot_to_pitch(i))
		elif event.is_action_released(action):
			end_grove("keys_%d" % i)


## Grows every held grove, once per spread_interval.
func _process(delta: float) -> void:
	if _groves.is_empty():
		_tick_timer = 0.0
		return
	_tick_timer += delta
	if _tick_timer < spread_interval:
		return
	_tick_timer -= spread_interval

	for id in _groves.keys():
		var grove: Dictionary = _groves[id]
		for i in grove["per_step"]:
			_spread(grove)
		if _is_done(grove):
			_groves.erase(id) # finished: stays planted, stops growing


## Stops all groves when the window loses focus, since the key release would never arrive.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_groves.clear()
#endregion


#region API
## Starts a grove for a held note. [param pitch] 0..1 = preferred elevation (low = coast/seabed,
## high = mountains). [param strength] 0..1 (velocity) = trees added per growth step.
func start_grove(id: String, pitch: float, strength: float = 1.0,
		category: PlantType.Category = PlantType.Category.TREE) -> void:
	var cam := PlanetPlacement.camera_dir(plant_manager.planetoid.terrain_manager)
	var candidates: Array[Vector3] = []
	for i in seed_candidates * 3: # visible-only candidates; extra tries for the latitude band
		var d := PlanetPlacement.random_dir_in_cap(cam, visible_angle_deg)
		if PlanetPlacement.is_visible(d, cam, visible_angle_deg, max_latitude_deg):
			candidates.append(d)
			if candidates.size() >= seed_candidates:
				break

	var seed_dir := plant_manager.plant(category, candidates, pitch)
	if seed_dir == Vector3.ZERO:
		return # no valid spot; PlantManager emitted placement_failed

	var grove := {
		"category": category,
		"trees": [seed_dir],
		"per_step": maxi(1, roundi(clampf(strength, 0.0, 1.0) * max_trees_per_step)),
		"fails": 0,
	}
	for i in start_size - 1:
		_spread(grove)
	if not _is_done(grove):
		_groves[id] = grove


## Stops growing the grove of a released note.
func end_grove(id: String) -> void:
	_groves.erase(id)
#endregion


#region Groves
## Adds one tree next to a random tree of the grove. False if there was no room.
func _spread(grove: Dictionary) -> bool:
	var trees: Array = grove["trees"]
	if trees.size() >= max_grove_size:
		return false
	var candidates: Array[Vector3] = []
	for i in spread_candidates:
		var from: Vector3 = trees.pick_random()
		candidates.append(PlanetPlacement.random_dir_in_cap(from, spread_radius_deg))

	# no pitch preference: the grove follows whatever valid ground is next to it
	var dir := plant_manager.plant(grove["category"], candidates, -1.0, false)
	if dir == Vector3.ZERO:
		grove["fails"] += 1
		return false
	trees.append(dir)
	grove["fails"] = 0
	return true


## True when the grove is full or has run out of room.
func _is_done(grove: Dictionary) -> bool:
	return grove["trees"].size() >= max_grove_size or grove["fails"] >= max_failed_spreads


## Normalized pitch for keyboard slot 1..NUM_SLOTS (slot 1 = 0.0, last slot = 1.0).
func _slot_to_pitch(slot: int) -> float:
	return float(slot - 1) / float(NUM_SLOTS - 1)
#endregion


## MIDI hook
func _on_normalized_midi_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if note_down:
		start_grove(String(note_id), pitch, float(velocity) / 127.0)
	else:
		end_grove(String(note_id))
