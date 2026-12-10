## Autoloads at startup (In project settings -> Globals -> Autoload
## To connect to its signals, use [code]StateManager.changed_state.connect(_related_handler_function)[/code]
extends Node

# Possible/allowed states
enum curr_state { Attract, Prepare, TerrainPass, ClimatePass, ShrubberyPass, Finished, Galaxy }

const PASS_STATES: Array[curr_state] = [
	curr_state.TerrainPass,
	curr_state.ClimatePass,
	curr_state.ShrubberyPass,
]

signal change_state(new_state: curr_state)

# Which states we can move to from the current state:
const allowed_states := {
curr_state.Attract : [curr_state.Prepare, curr_state.Galaxy],
curr_state.Prepare: [curr_state.Attract, curr_state.TerrainPass],
curr_state.TerrainPass: [curr_state.Prepare, curr_state.ClimatePass, curr_state.Attract],
curr_state.ClimatePass: [curr_state.TerrainPass, curr_state.ShrubberyPass, curr_state.Attract],
curr_state.ShrubberyPass: [curr_state.ClimatePass, curr_state.Finished, curr_state.Attract],
curr_state.Finished: [curr_state.ShrubberyPass, curr_state.Galaxy, curr_state.Attract],
curr_state.Galaxy: [curr_state.Finished, curr_state.Attract]}

## a list of planetoids. This should be updated using signals somehow...
## Unsure how this will connect.
var planetoids: Array[Node3D]

var state: curr_state = curr_state.Galaxy


static func is_pass_state(check_state: curr_state) -> bool:
	return check_state in PASS_STATES


# Move to next state, block unallowed
func go(next:curr_state) -> void:
	if next == state: return
	if not (next in allowed_states[state]):
		push_warning("Not an allowed transition")
		return
	# DELETE LATER: snapshot initial planetoid defaults before leaving Galaxy for rehearsal reset.
	#if state == curr_state.Galaxy:
		#_cache_planetoids_initial_state()
	print("State: ", curr_state.keys()[state], " -> ", curr_state.keys()[next])
	state = next
	change_state.emit(next) # signal
	# DELETE LATER: temporary dress-rehearsal reset when returning to Galaxy view.
	#if next == curr_state.Galaxy:
		#_reset_planetoids_for_galaxy()


# Listen to keyboard and call go()
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("host_next"):
		# step forward through the flow to test screens
		match state:
			curr_state.Attract:       go(curr_state.Prepare)
			curr_state.Prepare:       go(curr_state.TerrainPass)
			curr_state.TerrainPass:   go(curr_state.ClimatePass)
			curr_state.ClimatePass:   go(curr_state.ShrubberyPass)
			curr_state.ShrubberyPass: go(curr_state.Finished)
			curr_state.Finished:      go(curr_state.Galaxy)
	elif event.is_action_pressed("host_cancel"):
		go(curr_state.Attract)
	elif event.is_action_pressed("host_galaxy"):
		go(curr_state.Galaxy)

func _ready() -> void:
	print("StateManager is running")

#Debug
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		print("key: ", event.as_text(), " | host_next? ", event.is_action_pressed("host_next"))


# DELETE LATER: temporary function for dress-rehearsal testing; resets planetoids on entering Galaxy view.
func _reset_planetoids_for_galaxy() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return

	var found_planetoids: Array[Planetoid] = []
	_collect_planetoids(tree.root, found_planetoids)

	for planetoid in found_planetoids:
		var sculpt_controller := planetoid.get_node_or_null("SculptController") as SculptController
		if sculpt_controller != null:
			sculpt_controller._strokes.clear()
			sculpt_controller._tick_timer = 0.0

		var climate_controller := planetoid.get_node_or_null("ClimateController") as ClimateController
		if climate_controller != null:
			climate_controller._clear_active_notes()
			climate_controller._tick_timer = 0.0
			climate_controller._biomes_dirty = false
			climate_controller._time_since_refresh = 0.0

		var plant_controller := planetoid.get_node_or_null("PlantController") as PlantController
		if plant_controller != null:
			plant_controller._groves.clear()
			plant_controller._tick_timer = 0.0

		var plant_manager := planetoid.get_node_or_null("PlantManager") as PlantManager
		if plant_manager != null:
			plant_manager.clear()

		if planetoid.water_manager != null:
			var initial_water: float = planetoid.get_meta(&"_rehearsal_water_fill", 0.35)
			planetoid.water_manager.set_water_fill(initial_water)

		if planetoid.biome_manager != null:
			planetoid.biome_manager.temperature = planetoid.get_meta(&"_rehearsal_temperature", 0.5)
			planetoid.biome_manager.humidity = planetoid.get_meta(&"_rehearsal_humidity", 0.5)
			planetoid.biome_manager.biome_map = null

		if climate_controller != null:
			climate_controller.sync_from_planetoid()

		if planetoid.terrain_manager != null:
			var tm := planetoid.terrain_manager
			tm.heightmap = Heightmap.new(tm.heightmap_resolution)
			tm._biome_map = null
			tm._biome_manager = null
			tm.rebuild_chunks()
			planetoid.maps.clear()
			planetoid.register_map("height", tm.heightmap)


# DELETE LATER
func _cache_planetoids_initial_state() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return

	var found_planetoids: Array[Planetoid] = []
	_collect_planetoids(tree.root, found_planetoids)

	for planetoid in found_planetoids:
		if planetoid.water_manager != null and not planetoid.has_meta(&"_rehearsal_water_fill"):
			planetoid.set_meta(&"_rehearsal_water_fill", planetoid.water_manager.water_fill)
		if planetoid.biome_manager != null:
			if not planetoid.has_meta(&"_rehearsal_temperature"):
				planetoid.set_meta(&"_rehearsal_temperature", planetoid.biome_manager.temperature)
			if not planetoid.has_meta(&"_rehearsal_humidity"):
				planetoid.set_meta(&"_rehearsal_humidity", planetoid.biome_manager.humidity)


# DELETE LATER
func _collect_planetoids(node: Node, out: Array[Planetoid]) -> void:
	if node is Planetoid:
		out.append(node as Planetoid)
		return
	for child in node.get_children():
		_collect_planetoids(child, out)



# Called when the node enters the scene tree for the first time.
#func _ready() -> void:
	#pass # Replace with function body.

# Called every frame. 'delta' is the elapsed time since the previous frame.
#func _process(delta: float) -> void:
	#pass
