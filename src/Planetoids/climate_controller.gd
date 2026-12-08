class_name ClimateController
extends Node
## Phase 2 controls: water level, humidity and temperature. Biomes update automatically.
##
## API for instruments / state code (all values 0..1):
## [method set_water_fill], [method set_humidity], [method set_temperature] set a value,
## [method change_water_fill], [method change_humidity], [method change_temperature] nudge it.
## Every change marks the biomes dirty; they are rebuilt at most once per [member biome_refresh_interval].
## [method refresh_biomes_now] rebuilds immediately (e.g. when phase 2 starts).

#region Exports
## The planet this controller changes.
@export var planetoid: Planetoid

@export_group("Biome Updates")
## Rebuild biomes automatically after changes.
@export var auto_refresh := true
## Minimum seconds between automatic biome rebuilds (a rebuild is heavy).
@export var biome_refresh_interval := 0.5
## Print how long each biome rebuild takes.
@export var log_refresh_time := false

@export_group("MIDI")
## How fast a held MIDI note moves water level, humidity, or temperature toward its target pitch (per second).
@export var midi_change_speed := 0.4
## Scale MIDI change speed by note velocity (0..127). Off = constant speed.
@export var scale_speed_by_velocity := true
## Minimum velocity speed multiplier so soft notes still move toward the target pitch.
@export_range(0.0, 1.0) var min_velocity_scale := 0.25
## Seconds between MIDI iteration steps while notes are held. 0 = update smoothly every frame.
@export_range(0.0, 0.5, 0.01) var midi_step_interval := 0.0

@export_group("Keyboard")
## How fast a held key changes a value, per second.
@export var key_change_speed := 0.3
## debug_refresh_biomes also saves the biome map to user://biomes.png.
@export var save_debug_png := true
#endregion


#region State
var water_level := 0.35
var humidity := 0.5
var temperature := 0.5

## Active held MIDI notes per parameter: note_id -> { "target": float, "strength": float }
var _water_notes: Dictionary = {}
var _temperature_notes: Dictionary = {}
var _humidity_notes: Dictionary = {}
var _tick_timer := 0.0

var _biomes_dirty := false
var _time_since_refresh := 0.0
#endregion

#region Lifecycle & Input
func _ready() -> void:
	sync_from_planetoid()


func _process(delta: float) -> void:
	_handle_held_keys(delta)
	_process_midi_notes(delta)

	_time_since_refresh += delta
	if auto_refresh and _biomes_dirty and _time_since_refresh >= biome_refresh_interval:
		refresh_biomes_now()


## Stops held MIDI notes when the window loses focus, since note-off events may never arrive.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_active_notes()


func _on_normalized_midi_note_water(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	_handle_midi_note(_water_notes, pitch, velocity, note_down, note_id)


func _on_normalized_midi_note_temperature(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	_handle_midi_note(_temperature_notes, pitch, velocity, note_down, note_id)


func _on_normalized_midi_note_humidity(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	_handle_midi_note(_humidity_notes, pitch, velocity, note_down, note_id)


## One-shot actions (held keys are handled in _process).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_refresh_biomes"):
		refresh_biomes_now()
		var map := planetoid.get_map("biome")
		if save_debug_png and map != null:
			map.save_debug_png("user://biomes.png", 0.0, 6.0)


## Held keys change values smoothly, scaled by time.
func _handle_held_keys(delta: float) -> void:
	var step := key_change_speed * delta
	var water := Input.get_axis("water_down", "water_up")
	var humid := Input.get_axis("humidity_down", "humidity_up")
	var temp := Input.get_axis("temperature_down", "temperature_up")
	if water != 0.0:
		change_water_fill(water * step)
	if humid != 0.0:
		change_humidity(humid * step)
	if temp != 0.0:
		change_temperature(temp * step)


func _handle_midi_note(notes: Dictionary, pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if not note_down:
		notes.erase(note_id)
		return
	if StateManager.state != StateManager.curr_state.ClimatePass:
		return

	# Re-insert so the most recently pressed note sits at the end of the dictionary.
	notes.erase(note_id)
	notes[note_id] = {
		"target": clampf(pitch, 0.0, 1.0),
		"strength": clampf(float(velocity) / 127.0, 0.0, 1.0),
	}


func _process_midi_notes(delta: float) -> void:
	if StateManager.state != StateManager.curr_state.ClimatePass:
		_clear_active_notes()
		_tick_timer = 0.0
		return

	if _water_notes.is_empty() and _temperature_notes.is_empty() and _humidity_notes.is_empty():
		_tick_timer = 0.0
		return

	if midi_step_interval <= 0.0:
		_step_all_midi_notes(delta)
		return

	_tick_timer += delta
	while _tick_timer >= midi_step_interval:
		_tick_timer -= midi_step_interval
		_step_all_midi_notes(midi_step_interval)


func _step_all_midi_notes(step_delta: float) -> void:
	_step_parameter_toward_note(water_level, _water_notes, step_delta, set_water_fill)
	_step_parameter_toward_note(temperature, _temperature_notes, step_delta, set_temperature)
	_step_parameter_toward_note(humidity, _humidity_notes, step_delta, set_humidity)


func _step_parameter_toward_note(current_value: float, notes: Dictionary, step_delta: float, setter: Callable) -> void:
	if notes.is_empty():
		return

	var latest_id: Variant = notes.keys()[-1]
	var note: Dictionary = notes[latest_id]
	var target: float = note["target"]
	if is_equal_approx(current_value, target):
		return

	var speed := midi_change_speed
	if scale_speed_by_velocity:
		speed *= maxf(float(note["strength"]), min_velocity_scale)

	var next_value := move_toward(current_value, target, speed * step_delta)
	setter.call(next_value)


func _clear_active_notes() -> void:
	_water_notes.clear()
	_temperature_notes.clear()
	_humidity_notes.clear()
#endregion


#region API
## Syncs local water_level, humidity, and temperature from the planetoid's managers.
func sync_from_planetoid() -> void:
	if planetoid == null:
		return
	if planetoid.water_manager != null:
		water_level = planetoid.water_manager.water_fill
	if planetoid.biome_manager != null:
		humidity = planetoid.biome_manager.humidity
		temperature = planetoid.biome_manager.temperature


## Sets how full the planet is: 0 = no water, 1 = fully submerged.
func set_water_fill(value: float) -> void:
	water_level = clampf(value, 0.0, 1.0)
	if planetoid != null and planetoid.water_manager != null:
		planetoid.water_manager.set_water_fill(water_level) # the sphere updates instantly
	_biomes_dirty = true


## Sets global humidity: 0 = very dry (deserts), 1 = very wet (forests).
func set_humidity(value: float) -> void:
	humidity = clampf(value, 0.0, 1.0)
	if planetoid != null and planetoid.biome_manager != null:
		planetoid.biome_manager.humidity = humidity
	_biomes_dirty = true


## Sets global temperature: 0 = cold (snow), 1 = hot.
func set_temperature(value: float) -> void:
	temperature = clampf(value, 0.0, 1.0)
	if planetoid != null and planetoid.biome_manager != null:
		planetoid.biome_manager.temperature = temperature
	_biomes_dirty = true


## Changes the water fill by an amount (e.g. +0.05).
func change_water_fill(amount: float) -> void:
	set_water_fill(get_water_fill() + amount)


## Changes humidity by an amount.
func change_humidity(amount: float) -> void:
	set_humidity(get_humidity() + amount)


## Changes temperature by an amount.
func change_temperature(amount: float) -> void:
	set_temperature(get_temperature() + amount)


func get_water_fill() -> float:
	return water_level


func get_humidity() -> float:
	return humidity


func get_temperature() -> float:
	return temperature


## Rebuilds the biomes right now (e.g. when phase 2 starts).
func refresh_biomes_now() -> void:
	var start := Time.get_ticks_msec()
	planetoid.refresh_biomes()
	_biomes_dirty = false
	_time_since_refresh = 0.0
	if log_refresh_time:
		print("biome refresh took ", Time.get_ticks_msec() - start, " ms")

#endregion
