class_name PlanetInput
extends Node
## The single entry point for controlling planets: forwards instrument notes and debug keys
## to the ACTIVE planet only (PlanetoidManager.active_planetoid). Nothing happens when no
## planet is active (e.g. Galaxy, Attract, Finished).
##
## MIDI: connect an instrument's [code]normalized_note_event[/code] signal to one of the
## [code]*_note[/code] methods (editor: Node tab -> Signals). All take
## (pitch: float 0..1, velocity: int 0..127, note_down: bool, note_id: StringName).[br]
## - [method sculpt_note]: low notes dig, high notes raise, held = grows[br]
## - [method water_note], [method humidity_note], [method temperature_note]: held note moves the value toward its pitch[br]
## - [method plant_note]: held note grows a grove; pitch = preferred elevation
##
## Keyboard (debug): sculpt_1..6, plant_1..6, water/humidity/temperature up/down (held),
## debug_refresh_biomes.

const NUM_SLOTS := 6 ## keys per keyboard instrument (sculpt_1..6, plant_1..6)

#region Exports
## The manager that knows which planet is active.
@export var planetoid_manager: PlanetoidManager

@export_group("Keyboard")
## How fast a held water/humidity/temperature key changes the value, per second.
@export var key_change_speed := 0.3
## debug_refresh_biomes also saves the biome map to user://biomes.png.
@export var save_debug_png := true

@export_group("Launchpad")
## LaunchpadHelper whose LEDs show the water level; kept pointing at the active planet's ClimateController.
@export var launchpad_helper: LaunchpadHelper
#endregion




#region Lifecycle
func _ready() -> void:
	if planetoid_manager != null:
		planetoid_manager.active_planetoid_changed.connect(_on_active_planetoid_changed)
	if not StateManager.change_state.is_connected(_on_state_changed):
		StateManager.change_state.connect(_on_state_changed)


var _previous: Planetoid = null

## Held notes on the old planet must stop, or they keep sculpting/growing it.
func _on_active_planetoid_changed(planet: Planetoid) -> void:
	if _previous != null and is_instance_valid(_previous):
		_previous.stop_input()
	_previous = planet

	if launchpad_helper != null:
		launchpad_helper.climate_controller = _climate()


func _on_state_changed(new_state: int) -> void:
	if not StateManager.is_pass_state(new_state as StateManager.curr_state):
		var active := get_active_planetoid()
		if active != null:
			active.stop_input()
#endregion


#region MIDI API
func sculpt_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	var sculpt := _sculpt()
	if sculpt == null:
		return
	if note_down:
		if StateManager.state != StateManager.curr_state.Terraforming:
			return
		sculpt.start_stroke(String(note_id), pitch, float(velocity) / 127.0)
	else:
		sculpt.end_stroke(String(note_id))


func water_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	var climate := _climate()
	if climate != null:
		climate._on_normalized_midi_note_water(pitch, velocity, note_down, note_id)


func humidity_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	var climate := _climate()
	if climate != null:
		climate._on_normalized_midi_note_humidity(pitch, velocity, note_down, note_id)


func temperature_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	var climate := _climate()
	if climate != null:
		climate._on_normalized_midi_note_temperature(pitch, velocity, note_down, note_id)


func plant_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	var plants := _plants()
	if plants == null:
		return
	if note_down:
		if StateManager.state != StateManager.curr_state.Terraforming:
			return
		plants.start_grove(String(note_id), pitch, float(velocity) / 127.0)
	else:
		plants.end_grove(String(note_id))
		
		
func cloud_note(pitch: float, _velocity: int, note_down: bool, _note_id: StringName) -> void:
	if not note_down:
		return
	var clouds := _clouds()
	if clouds != null:
		clouds.trigger(pitch)

#func cloud_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	#var clouds := _clouds()
	#if clouds == null:
		#return
	#if note_down and StateManager.state != StateManager.curr_state.Terraforming:
		#return
	#clouds.on_normalized_midi_note(pitch, velocity, note_down, note_id)
	


func pebble_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	var mantle := _mantle() as Mantle
	if mantle == null:
		return
	if note_down and StateManager.state != StateManager.curr_state.Terraforming:
		return
	mantle._on_normalized_note_event(pitch, velocity, note_down, note_id)
#endregion


#region Keyboard (debug)
func _unhandled_input(event: InputEvent) -> void:
	for i in range(1, NUM_SLOTS + 1):
		var pitch := float(i - 1) / float(NUM_SLOTS - 1) # key 1 = lowest, key 6 = highest
		_key_to_note(event, "sculpt_%d" % i, "keys_sculpt_%d" % i, pitch, sculpt_note)
		_key_to_note(event, "plant_%d" % i, "keys_plant_%d" % i, pitch, plant_note)
		_key_to_note(event, "wind_%d" % i, "keys_wind_%d" % i, pitch, cloud_note)

	if StateManager.state == StateManager.curr_state.Terraforming:
		var mantle := _mantle()
		if mantle != null:
			mantle.handle_debug_input(event)

	if event.is_action_pressed("debug_refresh_biomes"):
		var climate := _climate()
		if climate != null:
			climate.refresh_biomes_now()
			var map := get_active_planetoid().get_map("biome")
			if save_debug_png and map != null:
				map.save_debug_png("user://biomes.png", 0.0, 6.0)


## A key press/release acts like a full-velocity note on/off.
func _key_to_note(event: InputEvent, action: String, id: String, pitch: float, note: Callable) -> void:
	if event.is_action_pressed(action):
		note.call(pitch, 127, true, StringName(id))
	elif event.is_action_released(action):
		note.call(pitch, 127, false, StringName(id))


## Held keys change water, humidity and temperature smoothly.
func _process(delta: float) -> void:
	if StateManager.state != StateManager.curr_state.Terraforming:
		return
	var climate := _climate()
	if climate == null:
		return
	var step := key_change_speed * delta
	var water := Input.get_axis("water_down", "water_up")
	var humid := Input.get_axis("humidity_down", "humidity_up")
	var temp := Input.get_axis("temperature_down", "temperature_up")
	if water != 0.0:
		climate.change_water_fill(water * step)
	if humid != 0.0:
		climate.change_humidity(humid * step)
	if temp != 0.0:
		climate.change_temperature(temp * step)
#endregion


#region Active planet
## The planet being edited, or null.
func get_active_planetoid() -> Planetoid:
	return planetoid_manager.active_planetoid if planetoid_manager != null else null


func _sculpt() -> SculptController:
	var p := get_active_planetoid()
	return p.get_node_or_null("SculptController") as SculptController if p != null else null


func _climate() -> ClimateController:
	var p := get_active_planetoid()
	return p.get_node_or_null("ClimateController") as ClimateController if p != null else null


func _plants() -> PlantController:
	var p := get_active_planetoid()
	return p.get_node_or_null("PlantController") as PlantController if p != null else null
	
	
func _clouds() -> CloudController: 
	var p := get_active_planetoid()
	return p.get_node_or_null("CloudController") as  CloudController if p != null else null
	
#endregion

func _mantle() -> Mantle:
	var p := get_active_planetoid()
	return p.get_mantle() if p != null else null
