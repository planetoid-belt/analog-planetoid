class_name PlantManager
extends Node3D
## Places plants on valid spots and draws them with one MultiMesh per species.
##
## Give [method plant] a category and some candidate directions (e.g. random spots on the
## visible side). For each candidate it picks the species of that category that fits best, then:[br]
## 1. score = species suitability (biome × altitude) × closeness to [param preferred_elevation][br]
## 2. candidates too close to existing plants of the same category are dropped[br]
## 3. the first candidate whose score beats a random roll is planted (patchy, natural look)[br]
## 4. if none wins the roll, the best-scoring valid candidate is planted[br]
## 5. if no candidate is valid at all, [signal placement_failed] is emitted
##
## Needs the "height" and "biome" maps, so biomes must have been refreshed (phase 2) first.

signal plant_placed(species: PlantType, dir: Vector3) ## A plant was placed.
signal placement_failed(category: PlantType.Category) ## No valid spot among the candidates.

#region Exports
## The planet to plant on.
@export var planetoid: Planetoid
## Species that can be planted. Empty = the placeholder trees from [method PlantType.placeholder_trees].
@export var species: Array[PlantType] = []
## Maximum plants per species (MultiMesh buffer size).
@export var max_per_species := 1000
## Sinks plants slightly into the ground (fraction of planet radius), so they don't float on slopes.
@export var sink_ratio := 0.004
## How strongly preferred_elevation (e.g. pitch) steers placement. 0 = ignored, higher = stricter.
@export var elevation_preference_strength := 3.0
#endregion


#region State
var _instances: Array[MultiMeshInstance3D] = [] ## one per species, same order as species
var _counts := PackedInt32Array()               ## plants per species
var _placed_dirs: Array = []      ## per category: Array of Vector3 (directions of placed plants)
var _placed_spacing: Array = []   ## per category: Array of float (their spacing, radians)

# cached per plant() call
var _height_map: PlanetMap
var _biome_map: PlanetMap
var _water := 0.0
var _min_h := 0.0
var _max_h := 0.0
#endregion


#region Lifecycle
func _ready() -> void:
	if species.is_empty():
		species = PlantType.placeholder_trees()
	_counts.resize(species.size())
	for t in species:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D # must be set before instance_count
		mm.mesh = t.mesh
		mm.instance_count = max_per_species
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.name = t.display_name
		mmi.multimesh = mm
		add_child(mmi) # no owner: generated, never saved into the scene
		_instances.append(mmi)
	for c in PlantType.Category.size():
		_placed_dirs.append([])
		_placed_spacing.append([])


## Follows the terrain, so plants rotate with the planet.
func _process(_delta: float) -> void:
	if planetoid != null and planetoid.terrain_manager != null:
		global_transform = planetoid.terrain_manager.global_transform

#endregion


#region API
## Plants one plant of [param category] at the best of [param candidates].
## [param preferred_elevation]: 0 = deepest seabed .. 1 = highest peak (e.g. from pitch); -1 = no preference.
## Returns the planted direction, or Vector3.ZERO if no candidate is valid
## (then [signal placement_failed] is emitted, unless [param emit_failed] is false).
func plant(category: PlantType.Category, candidates: Array[Vector3], preferred_elevation: float = -1.0,
		emit_failed: bool = true) -> Vector3:
	if not _cache_planet_info():
		if emit_failed:
			placement_failed.emit(category)
		return Vector3.ZERO

	var best_dir := Vector3.ZERO
	var best_species := -1
	var best_score := 0.0
	for dir in candidates:
		var e := _evaluate(dir.normalized(), category, preferred_elevation)
		if e.is_empty():
			continue
		if e["score"] >= randf(): # stochastic accept: good spots win often, poor spots sometimes
			return dir.normalized() if _place(e["species"], dir.normalized()) else Vector3.ZERO
		if e["score"] > best_score:
			best_score = e["score"]
			best_species = e["species"]
			best_dir = dir.normalized()

	if best_species >= 0: # nobody won the roll: take the best valid spot
		return best_dir if _place(best_species, best_dir) else Vector3.ZERO
	if emit_failed:
		placement_failed.emit(category)
	return Vector3.ZERO


## Removes all plants.
func clear() -> void:
	for i in species.size():
		_counts[i] = 0
		_instances[i].multimesh.visible_instance_count = 0
	for c in PlantType.Category.size():
		_placed_dirs[c].clear()
		_placed_spacing[c].clear()


## Number of placed plants of a category.
func get_count(category: PlantType.Category) -> int:
	return _placed_dirs[category].size()


## Serializes all placed MultiMesh transforms and spacing metadata for saving.
func export_saved_data() -> Dictionary:
	var species_out: Dictionary = {}
	for i in range(mini(species.size(), _instances.size())):
		var count := _counts[i] if i < _counts.size() else 0
		if count <= 0:
			continue
		var mm := _instances[i].multimesh
		var transforms_out: Array = []
		for j in range(count):
			var xf := mm.get_instance_transform(j)
			var b := xf.basis
			var o := xf.origin
			transforms_out.append([
				b.x.x, b.x.y, b.x.z,
				b.y.x, b.y.y, b.y.z,
				b.z.x, b.z.y, b.z.z,
				o.x, o.y, o.z,
			])
		species_out[species[i].display_name] = transforms_out

	var categories_out: Array = []
	for c in range(mini(PlantType.Category.size(), _placed_dirs.size())):
		var dirs_out: Array = []
		for dir_var in _placed_dirs[c]:
			var d := dir_var as Vector3
			dirs_out.append([d.x, d.y, d.z])
		var spacings_out: Array = []
		if c < _placed_spacing.size():
			for sp in _placed_spacing[c]:
				spacings_out.append(float(sp))
		categories_out.append({
			"dirs": dirs_out,
			"spacings": spacings_out,
		})

	return {
		"species": species_out,
		"categories": categories_out,
	}


## Restores saved MultiMesh transforms and spacing metadata.
func import_saved_data(data: Dictionary) -> void:
	clear()
	if data.is_empty():
		return

	var species_by_name: Dictionary = {}
	for i in range(species.size()):
		var name_key := species[i].display_name
		if not species_by_name.has(name_key):
			species_by_name[name_key] = i

	var species_data: Variant = data.get("species", {})
	if species_data is Dictionary:
		for name_var in species_data.keys():
			var name_key := String(name_var)
			if not species_by_name.has(name_key):
				push_warning("PlantManager: saved species '%s' not found, skipping." % name_key)
				continue
			var idx := int(species_by_name[name_key])
			if idx < 0 or idx >= _instances.size():
				continue
			var raw_transforms: Variant = species_data[name_var]
			if not (raw_transforms is Array):
				continue
			var mm := _instances[idx].multimesh
			var count := 0
			for item in raw_transforms:
				if count >= max_per_species:
					break
				if not (item is Array) or item.size() < 12:
					continue
				var bx := Vector3(float(item[0]), float(item[1]), float(item[2]))
				var by := Vector3(float(item[3]), float(item[4]), float(item[5]))
				var bz := Vector3(float(item[6]), float(item[7]), float(item[8]))
				var origin := Vector3(float(item[9]), float(item[10]), float(item[11]))
				mm.set_instance_transform(count, Transform3D(Basis(bx, by, bz), origin))
				count += 1
			_counts[idx] = count
			mm.visible_instance_count = count

	var categories_data: Variant = data.get("categories", [])
	if categories_data is Array:
		var cat_limit := mini(categories_data.size(), mini(PlantType.Category.size(), _placed_dirs.size()))
		for c in range(cat_limit):
			var cat_entry: Variant = categories_data[c]
			if not (cat_entry is Dictionary):
				continue
			var dirs: Variant = cat_entry.get("dirs", [])
			var spacings: Variant = cat_entry.get("spacings", [])
			if not (dirs is Array) or not (spacings is Array):
				continue
			var pair_count := mini(dirs.size(), spacings.size())
			for k in range(pair_count):
				var d_arr: Variant = dirs[k]
				if d_arr is Array and d_arr.size() >= 3:
					_placed_dirs[c].append(Vector3(float(d_arr[0]), float(d_arr[1]), float(d_arr[2])))
					_placed_spacing[c].append(float(spacings[k]))
#endregion


#region Rules
## Reads maps and heights once per plant() call. False if the biome map doesn't exist yet.
func _cache_planet_info() -> bool:
	_height_map = planetoid.get_map("height")
	_biome_map = planetoid.get_map("biome")
	if _height_map == null or _biome_map == null:
		push_warning("PlantManager: no biome map yet, refresh biomes first")
		return false
	_water = planetoid.get_water_level()
	_min_h = planetoid.terrain_manager.get_min_height()
	_max_h = planetoid.terrain_manager.get_max_height()
	return true


## Best species of the category for this spot and its score, or {} if nothing can grow here.
func _evaluate(dir: Vector3, category: PlantType.Category, preferred_elevation: float) -> Dictionary:
	var h := _height_map.sample(dir)
	var biome := int(_biome_map.get_value(dir)) # IDs: nearest pixel, never blended

	var best := -1
	var best_s := 0.0
	for i in species.size():
		var t := species[i]
		if t.category != category:
			continue
		var alt01: float
		if t.aquatic:
			alt01 = (_water - h) / maxf(_water - _min_h, 0.0001) # depth below the water
		else:
			alt01 = (h - _water) / maxf(_max_h - _water, 0.0001) # height above the water
		var s := t.suitability(biome, alt01)
		if s > best_s:
			best_s = s
			best = i
	if best < 0 or _too_close(dir, category, species[best].spacing_deg):
		return {}

	var score := best_s
	if preferred_elevation >= 0.0:
		var elevation := inverse_lerp(_min_h, _max_h, h) # 0 deepest .. 1 highest
		score *= pow(1.0 - absf(elevation - preferred_elevation), elevation_preference_strength)
	if score <= 0.0:
		return {}
	return {"species": best, "score": score}


## True if a plant needing spacing_deg would be too close to an existing plant of the category.
func _too_close(dir: Vector3, category: PlantType.Category, spacing_deg: float) -> bool:
	var own := deg_to_rad(spacing_deg)
	var dirs: Array = _placed_dirs[category]
	var spacings: Array = _placed_spacing[category]
	for i in dirs.size():
		if dir.angle_to(dirs[i]) < maxf(own, spacings[i]):
			return true
	return false
#endregion


#region Placing
## Adds one plant of species[index] at dir: on the surface, pointing outward, random turn and size.
## False if the species is full (max_per_species).
func _place(index: int, dir: Vector3) -> bool:
	if _counts[index] >= max_per_species:
		push_warning("PlantManager: max_per_species reached for %s" % species[index].display_name)
		return false
	var t := species[index]
	var r := planetoid.get_base_radius()
	var h := _height_map.sample(dir)
	var size := t.height_ratio * r * randf_range(1.0 - t.size_variation, 1.0 + t.size_variation)

	# basis: y = outward (dir), x/z = tangent directions with a random turn around y
	var helper := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var tangent := dir.cross(helper).normalized()
	var bitangent := dir.cross(tangent)
	var a := randf() * TAU
	var x := tangent * cos(a) + bitangent * sin(a)
	var z := x.cross(dir)
	var basis := Basis(x * size, dir * size, z * size)
	var pos := _surface_point(dir, r + h) - dir * sink_ratio * r

	var mm := _instances[index].multimesh
	mm.set_instance_transform(_counts[index], Transform3D(basis, pos))
	_counts[index] += 1
	mm.visible_instance_count = _counts[index]

	_placed_dirs[t.category].append(dir)
	_placed_spacing[t.category].append(deg_to_rad(t.spacing_deg))
	plant_placed.emit(t, dir)
	return true


## Exact point on the terrain mesh along dir, found by a raycast against the chunk collision.
## Falls back to the heightmap radius if the ray misses (e.g. collision not baked yet).
func _surface_point(dir: Vector3, fallback_radius: float) -> Vector3:
	var tm := planetoid.terrain_manager
	var from := tm.to_global(dir * (planetoid.get_base_radius() + _max_h) * 1.5) # outside the planet
	var to := tm.to_global(Vector3.ZERO)                                         # the centre
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return dir * fallback_radius
	return tm.to_local(hit["position"])
#endregion
