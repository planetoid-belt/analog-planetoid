class_name PlanetStorage
extends RefCounted
## Saves and loads Planetoid state (maps, terrain/water/climate settings, plants, orbit, and MIDI).
##
## Each saved planet lives in its own folder under user://planets/<id>/:
## - meta.json       (scalar values, plant transforms, orbit metadata, map/midi references)
## - maps/<name>.bin (raw 6-face PlanetMap / Heightmap image buffers)
## - midi/*.mid      (Standard MIDI files from MidiRecorder)

const PLANETS_DIR := "user://planets"
const FORMAT_VERSION := 1
const MAP_MAGIC := "PMAP"
const MAP_FILE_VERSION := 1


static func list_saved_planet_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(PLANETS_DIR)):
		return ids

	var dir := DirAccess.open(PLANETS_DIR)
	if dir == null:
		return ids

	var entries: Array[Dictionary] = []
	for folder in dir.get_directories():
		if folder.begins_with("."):
			continue
		var meta_path := PLANETS_DIR.path_join(folder).path_join("meta.json")
		if not FileAccess.file_exists(meta_path):
			continue
		var meta := _read_json(meta_path)
		var created_unix := float(meta.get("created_unix", 0.0)) if not meta.is_empty() else 0.0
		entries.append({
			"id": folder,
			"created_unix": created_unix,
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["created_unix"]), float(b["created_unix"])):
			return float(a["created_unix"]) < float(b["created_unix"])
		return String(a["id"]) < String(b["id"])
	)

	for entry in entries:
		ids.append(String(entry["id"]))
	return ids


static func save_planetoid(
	planetoid: Planetoid,
	midi_chunks: Array[SMF.SMFData] = [],
	orbit_node: Node = null
) -> String:
	if planetoid == null or not is_instance_valid(planetoid):
		return ""

	var save_id := planetoid.save_id.strip_edges()
	if save_id.is_empty():
		save_id = _generate_save_id(planetoid.name)

	var planet_dir := PLANETS_DIR.path_join(save_id)
	var maps_dir := planet_dir.path_join("maps")
	var midi_dir := planet_dir.path_join("midi")

	for dir_path in [planet_dir, maps_dir, midi_dir]:
		var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
		if err != OK:
			push_error("PlanetStorage: could not create directory '%s' (error %d)." % [dir_path, err])
			return ""

	planetoid.save_id = save_id

	if planetoid.terrain_manager != null and planetoid.terrain_manager.heightmap != null:
		planetoid.register_map("height", planetoid.terrain_manager.heightmap)
	if planetoid.biome_manager != null and planetoid.biome_manager.biome_map != null:
		planetoid.register_map("biome", planetoid.biome_manager.biome_map)

	var map_entries: Dictionary = {}
	for map_name_var in planetoid.maps.keys():
		var map_name := String(map_name_var)
		var planet_map := planetoid.maps[map_name_var] as PlanetMap
		if planet_map == null:
			continue
		var safe_name := _sanitize_filename(map_name)
		var rel_path := "maps/%s.bin" % safe_name
		var abs_path := planet_dir.path_join(rel_path)
		if _write_planet_map(abs_path, planet_map):
			map_entries[map_name] = rel_path

	var midi_rel_paths: Array[String] = []
	var midi_user_paths := PackedStringArray()
	if not midi_chunks.is_empty():
		var writer := SMF.new()
		for i in range(midi_chunks.size()):
			var chunk := midi_chunks[i]
			if chunk == null:
				continue
			var bytes: PackedByteArray = writer.write(chunk)
			if bytes.is_empty():
				push_warning("PlanetStorage: skipped empty MIDI chunk %d for '%s'." % [i, save_id])
				continue
			var rel_midi := "midi/chunk_%03d.mid" % (i + 1)
			var user_midi := planet_dir.path_join(rel_midi)
			var midi_file := FileAccess.open(user_midi, FileAccess.WRITE)
			if midi_file == null:
				push_warning(
					"PlanetStorage: could not write MIDI file '%s' (%s)."
					% [user_midi, error_string(FileAccess.get_open_error())]
				)
				continue
			midi_file.store_buffer(bytes)
			midi_file.close()
			midi_rel_paths.append(rel_midi)
			midi_user_paths.append(user_midi)
	elif not planetoid.saved_midi_paths.is_empty():
		for existing_path in planetoid.saved_midi_paths:
			if FileAccess.file_exists(existing_path):
				midi_user_paths.append(existing_path)
				if existing_path.begins_with(planet_dir + "/"):
					midi_rel_paths.append(existing_path.trim_prefix(planet_dir + "/"))
				else:
					midi_rel_paths.append(existing_path)

	planetoid.saved_midi_paths = midi_user_paths

	var terrain_data: Dictionary = {}
	if planetoid.terrain_manager != null:
		var tm := planetoid.terrain_manager
		terrain_data = {
			"heightmap_resolution": tm.heightmap_resolution,
			"min_height_ratio": tm.min_height_ratio,
			"max_height_ratio": tm.max_height_ratio,
			"chunking_factor": tm.chunking_factor,
		}

	var water_data: Dictionary = {}
	if planetoid.water_manager != null:
		var wm := planetoid.water_manager
		water_data = {
			"water_fill": wm.water_fill,
			"range_margin_ratio": wm.range_margin_ratio,
		}

	var climate_data: Dictionary = {}
	if planetoid.biome_manager != null:
		var bm := planetoid.biome_manager
		climate_data = {
			"temperature": bm.temperature,
			"humidity": bm.humidity,
			"humidity_variation": bm.humidity_variation,
			"humidity_noise_frequency": bm.humidity_noise_frequency,
			"humidity_noise_seed": bm.get_humidity_noise_seed(),
		}

	var resolved_orbit := orbit_node if orbit_node != null else planetoid.get_node_or_null("Orbit")
	var orbit_data: Dictionary = {}
	if resolved_orbit != null:
		orbit_data = {
			"speed": float(resolved_orbit.get("speed")),
			"kep_exp": float(resolved_orbit.get("kep_exp")),
			"angle": float(resolved_orbit.get("angle")),
			"radius": float(resolved_orbit.get("radius")),
		}

	var plants_data: Dictionary = {}
	var plant_manager := planetoid.get_node_or_null("PlantManager") as PlantManager
	if plant_manager != null:
		plants_data = plant_manager.export_saved_data()

	var meta := {
		"version": FORMAT_VERSION,
		"id": save_id,
		"name": planetoid.name,
		"created_at": Time.get_datetime_string_from_system(true, false),
		"created_unix": Time.get_unix_time_from_system(),
		"terrain": terrain_data,
		"water": water_data,
		"climate": climate_data,
		"orbit": orbit_data,
		"maps": map_entries,
		"plants": plants_data,
		"midi_files": midi_rel_paths,
	}

	var meta_path := planet_dir.path_join("meta.json")
	var meta_file := FileAccess.open(meta_path, FileAccess.WRITE)
	if meta_file == null:
		push_error(
			"PlanetStorage: could not write metadata '%s' (%s)."
			% [meta_path, error_string(FileAccess.get_open_error())]
		)
		return ""
	meta_file.store_string(JSON.stringify(meta, "\t"))
	meta_file.close()

	print("PlanetStorage: saved '%s' to %s" % [planetoid.name, ProjectSettings.globalize_path(planet_dir)])
	return save_id


static func load_planetoid(save_id: String, planetoid: Planetoid) -> bool:
	if planetoid == null or not is_instance_valid(planetoid) or save_id.is_empty():
		return false

	var planet_dir := PLANETS_DIR.path_join(save_id)
	var meta_path := planet_dir.path_join("meta.json")
	var meta := _read_json(meta_path)
	if meta.is_empty():
		push_warning("PlanetStorage: missing or invalid meta.json for '%s'." % save_id)
		return false
	if int(meta.get("version", 0)) != FORMAT_VERSION:
		push_warning("PlanetStorage: unsupported save version in '%s'." % meta_path)
		return false

	planetoid.save_id = save_id
	var saved_name := String(meta.get("name", ""))
	if not saved_name.is_empty():
		var parent := planetoid.get_parent()
		var existing := parent.get_node_or_null(NodePath(saved_name)) if parent != null else null
		if existing == null or existing == planetoid:
			planetoid.name = saved_name

	# 1. Restore TerrainManager parameters before applying heightmap.
	var tm := planetoid.terrain_manager
	if tm != null:
		tm.fill_test_terrain_on_start = false
		var terrain_data: Dictionary = meta.get("terrain", {})
		if terrain_data.has("min_height_ratio"):
			tm.min_height_ratio = float(terrain_data["min_height_ratio"])
		if terrain_data.has("max_height_ratio"):
			tm.max_height_ratio = float(terrain_data["max_height_ratio"])
		if terrain_data.has("heightmap_resolution"):
			tm.heightmap_resolution = int(terrain_data["heightmap_resolution"])
		if terrain_data.has("chunking_factor"):
			var saved_chunking := int(terrain_data["chunking_factor"])
			if saved_chunking != tm.chunking_factor:
				tm.chunking_factor = saved_chunking

	# 2. Load all saved PlanetMaps.
	planetoid.maps.clear()
	var map_entries: Dictionary = meta.get("maps", {})
	for map_name_var in map_entries.keys():
		var map_name := String(map_name_var)
		var rel_path := String(map_entries[map_name_var])
		var abs_path := planet_dir.path_join(rel_path)
		var loaded_map := _read_planet_map(abs_path, map_name == "height")
		if loaded_map == null:
			continue
		planetoid.register_map(map_name, loaded_map)
		if map_name == "height" and tm != null and loaded_map is Heightmap:
			tm.heightmap = loaded_map as Heightmap

	if tm != null:
		if tm.heightmap == null:
			tm.heightmap = Heightmap.new(tm.heightmap_resolution)
			planetoid.register_map("height", tm.heightmap)
		tm.apply_heightmap()

	# 3. Restore WaterManager.
	var wm := planetoid.water_manager
	if wm != null:
		var water_data: Dictionary = meta.get("water", {})
		if water_data.has("range_margin_ratio"):
			wm.range_margin_ratio = float(water_data["range_margin_ratio"])
		if tm != null:
			wm.set_planet_info(tm.get_base_radius(), tm.get_min_height(), tm.get_max_height())
		if water_data.has("water_fill"):
			wm.set_water_fill(float(water_data["water_fill"]))

	# 4. Restore BiomeManager & apply biome colors.
	var bm := planetoid.biome_manager
	if bm != null:
		var climate_data: Dictionary = meta.get("climate", {})
		if climate_data.has("temperature"):
			bm.temperature = float(climate_data["temperature"])
		if climate_data.has("humidity"):
			bm.humidity = float(climate_data["humidity"])
		if climate_data.has("humidity_variation"):
			bm.humidity_variation = float(climate_data["humidity_variation"])
		if climate_data.has("humidity_noise_frequency"):
			bm.humidity_noise_frequency = float(climate_data["humidity_noise_frequency"])
		if climate_data.has("humidity_noise_seed"):
			bm.set_humidity_noise_seed(int(climate_data["humidity_noise_seed"]))

		var loaded_biome := planetoid.get_map("biome")
		if loaded_biome != null:
			bm.biome_map = loaded_biome
			if tm != null:
				tm.apply_biome_colors(loaded_biome, bm)
		else:
			planetoid.refresh_biomes()

	var climate_controller := planetoid.get_node_or_null("ClimateController") as ClimateController
	if climate_controller != null:
		climate_controller._biomes_dirty = false
		climate_controller.sync_from_planetoid()

	# 5. Restore PlantManager placed transforms.
	var plant_manager := planetoid.get_node_or_null("PlantManager") as PlantManager
	if plant_manager != null:
		var plants_data: Variant = meta.get("plants", {})
		if plants_data is Dictionary:
			plant_manager.import_saved_data(plants_data)

	# 6. Resolve MIDI file paths.
	var midi_paths := PackedStringArray()
	var raw_midi: Variant = meta.get("midi_files", [])
	if raw_midi is Array:
		for item in raw_midi:
			var rel_midi := String(item)
			var candidate := rel_midi if rel_midi.begins_with("user://") or rel_midi.begins_with("res://") else planet_dir.path_join(rel_midi)
			if FileAccess.file_exists(candidate):
				midi_paths.append(candidate)
	planetoid.saved_midi_paths = midi_paths

	# 7. Restore Orbit phase & speed if present (keep orbit radius managed by PlanetoidManager).
	var orbit_node := planetoid.get_node_or_null("Orbit")
	var orbit_data: Dictionary = meta.get("orbit", {})
	if orbit_node != null and not orbit_data.is_empty():
		if orbit_data.has("speed"):
			orbit_node.set("speed", float(orbit_data["speed"]))
		if orbit_data.has("kep_exp"):
			orbit_node.set("kep_exp", float(orbit_data["kep_exp"]))
		var radius := float(orbit_node.get("radius"))
		if radius > 0.0:
			var speed_val := float(orbit_node.get("speed"))
			var kep_val := float(orbit_node.get("kep_exp"))
			orbit_node.set("rad_vel", deg_to_rad(speed_val) * pow(radius / 100.0, -kep_val))
		if orbit_data.has("angle"):
			orbit_node.set("angle", float(orbit_data["angle"]))
			var center_node := orbit_node.get("center") as Node3D
			if center_node != null and radius > 0.0:
				var angle := float(orbit_data["angle"])
				planetoid.global_position = center_node.global_position + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

	return true


static func _write_planet_map(path: String, planet_map: PlanetMap) -> bool:
	if planet_map == null or planet_map.faces.size() != 6:
		return false

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("PlanetStorage: could not write map '%s' (%s)." % [path, error_string(FileAccess.get_open_error())])
		return false

	file.store_buffer(MAP_MAGIC.to_ascii_buffer())
	file.store_32(MAP_FILE_VERSION)
	file.store_32(maxi(planet_map.resolution, 1))
	file.store_32(int(planet_map.faces[0].get_format()))
	file.store_32(planet_map.faces.size())

	for face_img in planet_map.faces:
		var data := face_img.get_data()
		file.store_32(data.size())
		file.store_buffer(data)

	file.close()
	return true


static func _read_planet_map(path: String, as_heightmap: bool) -> PlanetMap:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("PlanetStorage: could not read map '%s'." % path)
		return null

	var magic := file.get_buffer(4).get_string_from_ascii()
	if magic != MAP_MAGIC:
		push_warning("PlanetStorage: invalid map header in '%s'." % path)
		file.close()
		return null

	var version := int(file.get_32())
	if version != MAP_FILE_VERSION:
		push_warning("PlanetStorage: unsupported map version %d in '%s'." % [version, path])
		file.close()
		return null

	var res := int(file.get_32())
	var format := int(file.get_32()) as Image.Format
	var face_count := int(file.get_32())
	if res <= 0 or face_count != 6:
		push_warning("PlanetStorage: invalid dimensions (%dx%d faces=%d) in '%s'." % [res, res, face_count, path])
		file.close()
		return null

	var map: PlanetMap = Heightmap.new(res) if as_heightmap else PlanetMap.new(res)
	for f in range(face_count):
		var byte_len := int(file.get_32())
		var data := file.get_buffer(byte_len)
		if data.size() != byte_len:
			push_warning("PlanetStorage: truncated face %d in '%s'." % [f, path])
			file.close()
			return null
		var img := Image.create_from_data(res, res, false, format, data)
		if img == null or img.is_empty():
			push_warning("PlanetStorage: failed to decode face %d in '%s'." % [f, path])
			file.close()
			return null
		map.faces[f] = img

	file.close()
	return map


static func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed as Dictionary if parsed is Dictionary else {}


static func _generate_save_id(planet_name: String) -> String:
	var clean_name := _sanitize_filename(planet_name).to_lower()
	if clean_name.is_empty():
		clean_name = "planetoid"
	var timestamp := Time.get_datetime_string_from_system(true, false).replace(":", "-")
	var base := "%s_%s_%04d" % [clean_name, timestamp, Time.get_ticks_msec() % 10000]
	var candidate := base
	var suffix := 1
	while DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(PLANETS_DIR.path_join(candidate))):
		suffix += 1
		candidate = "%s_%d" % [base, suffix]
	return candidate


static func _sanitize_filename(raw: String) -> String:
	var safe := raw.strip_edges()
	for bad in ["/", "\\", "..", ":", "*", "?", "\"", "<", ">", "|", " "]:
		safe = safe.replace(bad, "_")
	return safe
