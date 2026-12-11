@icon("res://packedScenes/planetoid.svg")
@tool
class_name Planetoid
## the Planetoid script. This thing manages its children, and it should preferably NOT touch
## its grandchildren.
extends Node3D

## The anchor node. Attach cameras & other things that are meant to be stationary here.
@export var anchor_node: Node3D

## TerrainManager handles everything related to terrain <3 which happens to be A LOT. It handles
## mesh deformation and vertex coloring.
@export var terrain_manager: TerrainManager:
	set(value):
		terrain_manager = value
		if terrain_manager != null and quadsphere != null:
			terrain_manager.quadsphere = quadsphere

## QuadSphere resource. this is the base geometry of our scene.
@export var quadsphere: QuadSphere:
	set(value):
		quadsphere = value
		if terrain_manager != null:
			terrain_manager.quadsphere = value

## the animation player that controls rotation of the planetoid.
## For any element that you want to have animated, use the animation player to manage it.
@export var animation_player: AnimationPlayer

## WaterManager owns the ocean sphere and the water level.
@export var water_manager: WaterManager

## controls how temperature is applied to the albedo of water.
@export var water_gradient: GradientTexture1D

## BiomeManager decides the biome of each spot and builds the "biome" map.
@export var biome_manager: BiomeManager

@export var atmosphere: MeshInstance3D

## All planet maps by name ("height", "humidity", "biome", ...), each a [PlanetMap].
## Children own their maps; Planetoid collects them here so any system can look them up.
var maps: Dictionary = {}

## Persistence metadata populated when saved to or loaded from [PlanetStorage].
var save_id := ""
var saved_midi_paths: PackedStringArray = PackedStringArray()

var _initial_water_fill := 0.35
var _initial_temperature := 0.5
var _initial_humidity := 0.5

var _source_mesh_instance: MeshInstance3D
var _source_mesh_was_visible := true


func _ready() -> void:
	_ensure_hierarchy()
	if quadsphere == null:
		_cache_quadsphere_source()
		if _source_mesh_instance != null:
			quadsphere = _source_mesh_instance.mesh as QuadSphere
	else:
		_cache_quadsphere_source()

	if terrain_manager != null and quadsphere != null:
		terrain_manager.quadsphere = quadsphere
		if terrain_manager.get_chunks().is_empty():
			terrain_manager.rebuild_chunks()
		_update_source_mesh_visibility(terrain_manager.get_chunks().size())
	if animation_player != null and not animation_player.is_playing() and animation_player.has_animation("revolution"):
		animation_player.play("revolution")

	if water_manager != null and terrain_manager != null:
		water_manager.set_planet_info(
			terrain_manager.get_base_radius(),
			terrain_manager.get_min_height(),
			terrain_manager.get_max_height())

	_register_child_maps()

	if not Engine.is_editor_hint():
		_cache_initial_values()

#region Maps
## Adds or replaces a map under a name.
func register_map(map_name: String, map: PlanetMap) -> void:
	maps[map_name] = map


## Returns the map with this name, or null if there is none.
func get_map(map_name: String) -> PlanetMap:
	return maps.get(map_name, null)


## Builds a new map by running [param rule] on every pixel of the planet.
## [param rule] is called as rule(dir: Vector3, values: Array) -> float, where values holds
## the input maps' values at that spot, in the same order as [param input_names].
## Returns null if an input map is missing.
## Example: process_maps(["height"], func(dir, v): return 1.0 if v[0] > 0.0 else 0.0)
func process_maps(input_names: Array[String], rule: Callable, resolution: int = -1) -> PlanetMap:
	var inputs: Array[PlanetMap] = []
	for map_name in input_names:
		var m := get_map(map_name)
		if m == null:
			push_error("Planetoid.process_maps: no map named '%s'" % map_name)
			return null
		inputs.append(m)

	# output resolution: given, else same as the first input, else 64
	var res := resolution
	if res <= 0:
		res = inputs[0].resolution if not inputs.is_empty() else 64

	var out := PlanetMap.new(res)
	var values := []
	values.resize(inputs.size())
	for face in 6:
		for y in res:
			for x in res:
				var dir := out.pixel_to_dir(face, x, y)
				for i in inputs.size():
					var input := inputs[i]
					# same layout: read the pixel directly (fast); different size: sample by direction
					values[i] = input.faces[face].get_pixel(x, y).r if input.resolution == res else input.sample(dir)
				out.faces[face].set_pixel(x, y, Color(rule.call(dir, values), 0, 0))
	return out


## Collects the maps owned by children. Children are ready before us, so their maps exist.
func _register_child_maps() -> void:
	if terrain_manager != null and terrain_manager.heightmap != null:
		register_map("height", terrain_manager.heightmap)


## Water surface as a height offset, or -INF if there's no water.
func get_water_level() -> float:
	return water_manager.get_water_level() if water_manager != null else -INF


## Radius of the undeformed planet.
func get_base_radius() -> float:
	return terrain_manager.get_base_radius() if terrain_manager != null else 1.0


func get_mantle() -> Mantle:
	return get_node_or_null("TerrainManager/Mantle") as Mantle


## Rebuilds the biome map from the current terrain and water, and registers it as "biome".
func refresh_biomes() -> void:
	if biome_manager == null:
		push_warning("Planetoid.refresh_biomes: no BiomeManager")
		return
	var map := biome_manager.update(self)
	if map != null:
		register_map("biome", map)
		if terrain_manager != null:
			terrain_manager.apply_biome_colors(map, biome_manager)

#endregion

#region Reset
## Remembers the starting water and climate, so reset() can go back to them.
func _cache_initial_values() -> void:
	if water_manager != null:
		_initial_water_fill = water_manager.water_fill
	if biome_manager != null:
		_initial_temperature = biome_manager.temperature
		_initial_humidity = biome_manager.humidity


## Clears everything players did: terrain, water, climate, biomes, plants and held notes.
func reset() -> void:
	stop_input()
	save_id = ""
	saved_midi_paths = PackedStringArray()
	var plant_manager := get_node_or_null("PlantManager") as PlantManager
	if plant_manager != null:
		plant_manager.clear()

	if water_manager != null:
		water_manager.set_water_fill(_initial_water_fill)
	if biome_manager != null:
		biome_manager.temperature = _initial_temperature
		biome_manager.humidity = _initial_humidity
		biome_manager.biome_map = null

	var climate := get_node_or_null("ClimateController") as ClimateController
	if climate != null:
		climate._biomes_dirty = false
		climate.sync_from_planetoid()

	if terrain_manager != null:
		terrain_manager.heightmap = Heightmap.new(terrain_manager.heightmap_resolution)
		terrain_manager._biome_map = null
		terrain_manager._biome_manager = null
		terrain_manager.rebuild_chunks() # new chunks = flat planet, no biome colours
	maps.clear()
	_register_child_maps()


## Stops all held notes (strokes, groves, climate notes) without changing the planet.
func stop_input() -> void:
	var sculpt := get_node_or_null("SculptController") as SculptController
	if sculpt != null:
		sculpt._strokes.clear()
	var plant_controller := get_node_or_null("PlantController") as PlantController
	if plant_controller != null:
		plant_controller._groves.clear()
	var climate := get_node_or_null("ClimateController") as ClimateController
	if climate != null:
		climate._clear_active_notes()
	var mantle := get_mantle()
	if mantle != null:
		mantle.stop_input()
#endregion


# helper function for making sure that we have everything ready :)
# ai generated.
func _ensure_hierarchy() -> void:
	if anchor_node == null:
		anchor_node = get_node_or_null("Anchor") as Node3D
	if anchor_node == null:
		anchor_node = Node3D.new()
		anchor_node.name = "Anchor"
		add_child(anchor_node)
		_set_editor_owner(anchor_node)

	if terrain_manager == null:
		terrain_manager = get_node_or_null("TerrainManager") as TerrainManager
	if terrain_manager == null:
		terrain_manager = TerrainManager.new()
		terrain_manager.name = "TerrainManager"
		add_child(terrain_manager)
		_set_editor_owner(terrain_manager)
	if not terrain_manager.chunks_rebuilt.is_connected(_on_chunks_rebuilt):
		terrain_manager.chunks_rebuilt.connect(_on_chunks_rebuilt)

	if animation_player == null:
		animation_player = get_node_or_null("AnimationPlayer") as AnimationPlayer

	if water_manager == null:
		water_manager = get_node_or_null("WaterManager") as WaterManager

	if biome_manager == null:
		biome_manager = get_node_or_null("BiomeManager") as BiomeManager


# ai generated. kinda pointless? like this is gonna run at most once.
func _find_quadsphere_source(node: Node) -> MeshInstance3D:
	for child in node.get_children():
		if child is TerrainManager:
			continue
		var mesh_instance := child as MeshInstance3D
		if mesh_instance != null and mesh_instance.mesh is QuadSphere:
			return mesh_instance
		var nested_source := _find_quadsphere_source(child)
		if nested_source != null:
			return nested_source
	return null

# pointless? ai generated
func _cache_quadsphere_source() -> void:
	if _source_mesh_instance != null and is_instance_valid(_source_mesh_instance):
		return
	_source_mesh_instance = _find_quadsphere_source(self)
	if _source_mesh_instance != null:
		_source_mesh_was_visible = _source_mesh_instance.visible

# pointless? ai generated
func _update_source_mesh_visibility(chunk_count: int) -> void:
	if _source_mesh_instance != null and _source_mesh_instance.mesh == quadsphere:
		_source_mesh_instance.visible = _source_mesh_was_visible and chunk_count == 0


func _on_chunks_rebuilt(chunk_count: int) -> void:
	_cache_quadsphere_source()
	_update_source_mesh_visibility(chunk_count)
	if water_manager != null and terrain_manager != null:
		water_manager.set_planet_info(
			terrain_manager.get_base_radius(),
			terrain_manager.get_min_height(),
			terrain_manager.get_max_height())


func _set_editor_owner(node: Node) -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	var scene_tree := get_tree()
	if scene_tree == null:
		return
	var edited_scene_root := scene_tree.edited_scene_root
	if edited_scene_root != null:
		node.owner = edited_scene_root


func _on_biome_manager_humid_change(old_val: Variant, new_val: Variant) -> void:
	var target_density = (1 - new_val) * 6 + 1

	atmosphere.set_instance_shader_parameter("density_falloff", target_density)


func _on_biome_manager_temp_change(old_val: Variant, new_val: Variant) -> void:
	atmosphere.set_instance_shader_parameter("temperature", new_val)
	water_manager.water_material.albedo_color = water_gradient.gradient.sample(new_val)
