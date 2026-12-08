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

@export_group("Keyboard")
## How fast a held key changes a value, per second.
@export var key_change_speed := 0.3
## debug_refresh_biomes also saves the biome map to user://biomes.png.
@export var save_debug_png := true
#endregion


#region State
var _biomes_dirty := false
var _time_since_refresh := 0.0
#endregion

#region Lifecycle & Input
func _process(delta: float) -> void:
	_handle_held_keys(delta)

	_time_since_refresh += delta
	if auto_refresh and _biomes_dirty and _time_since_refresh >= biome_refresh_interval:
		refresh_biomes_now()

func _on_normalized_midi_note_water(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if StateManager.state != StateManager.curr_state.ClimatePass:
		return
	if note_down:
		set_water_fill(pitch)
		pass
	else:
		pass

func _on_normalized_midi_note_temperature(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if StateManager.state != StateManager.curr_state.ClimatePass:
		return
	if note_down:
		set_temperature(pitch)
		pass
	else:
		pass

func _on_normalized_midi_note_humidity(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if StateManager.state != StateManager.curr_state.ClimatePass:
		return
	if note_down:
		set_humidity(pitch)
		pass
	else:
		pass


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
#endregion


#region API
## Sets how full the planet is: 0 = no water, 1 = fully submerged.
func set_water_fill(value: float) -> void:
	planetoid.water_manager.set_water_fill(value) # the sphere updates instantly
	_biomes_dirty = true


## Sets global humidity: 0 = very dry (deserts), 1 = very wet (forests).
func set_humidity(value: float) -> void:
	planetoid.biome_manager.humidity = clampf(value, 0.0, 1.0)
	_biomes_dirty = true


## Sets global temperature: 0 = cold (snow), 1 = hot.
func set_temperature(value: float) -> void:
	planetoid.biome_manager.temperature = clampf(value, 0.0, 1.0)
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
	return planetoid.water_manager.water_fill


func get_humidity() -> float:
	return planetoid.biome_manager.humidity


func get_temperature() -> float:
	return planetoid.biome_manager.temperature


## Rebuilds the biomes right now (e.g. when phase 2 starts).
func refresh_biomes_now() -> void:
	var start := Time.get_ticks_msec()
	planetoid.refresh_biomes()
	_biomes_dirty = false
	_time_since_refresh = 0.0
	if log_refresh_time:
		print("biome refresh took ", Time.get_ticks_msec() - start, " ms")

#endregion
