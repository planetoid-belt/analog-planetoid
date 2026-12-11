@tool
class_name BiomeManager
extends Node
## Decides which biome each spot of the planet is, and builds the "biome" map.
##
## Rules use height above the water, latitude and two global climate inputs
## (humidity and temperature). First matching rule wins:
## seabed → beach → snow → rock → desert → forest → grassland.
## The map stores one biome ID per pixel (never blend/sample it, read pixels or get_value).

enum Biome { SEABED, BEACH, GRASSLAND, FOREST, DESERT, ROCK, SNOW }

signal temp_change(old_val, new_val)
signal humid_change(old_val, new_val)

#region Exports
@export_group("Climate")
## Global temperature, 0 = cold (lots of snow), 1 = hot (no snow, more desert).
@export_range(0.0, 1.0) var temperature := 0.5:
	set(value):
		temp_change.emit(temperature, value)
		temperature = value

## Global humidity, 0 = very dry (deserts), 1 = very wet (forests).
@export_range(0.0, 1.0) var humidity := 0.5:
	set(value):
		humid_change.emit(humidity, value)
		humidity = value

## How much humidity varies across the planet (dry and wet regions). 0 = uniform.
@export_range(0.0, 1.0) var humidity_variation := 0.35
## Size of the dry/wet regions. Higher = more, smaller regions.
@export var humidity_noise_frequency := 1.5
## Give each planet its own pattern of dry and wet regions.
@export var randomize_humidity_pattern := true

@export_group("Rules")
## Beach only on land this low above the water (fraction of planet radius)...
@export var beach_max_height_ratio := 0.03
## ...and within this many degrees of water.
@export var beach_width_deg := 4.0
## Land this high above the water is rock (fraction of planet radius).
@export var rock_height_ratio := 0.15
## How much colder it gets from equator to pole.
@export var latitude_cooling := 0.4
## How much colder it gets per (fraction of radius) of altitude.
@export var altitude_cooling := 1.5
## Below this local temperature: snow.
@export var snow_temperature := 0.15
## Extra humidity right at the coast, fading out inland.
@export var coast_wetness := 0.3
## How far above the water the coast wetness reaches (fraction of planet radius).
@export var coast_range_ratio := 0.08
## Desert where it's warmer than this...
@export var desert_min_temperature := 0.4
## ...and drier than this.
@export var desert_max_humidity := 0.35
## Forest where it's wetter than this.
@export var forest_min_humidity := 0.6
## Pixels per cube-face edge of the biome map. Lower = faster refresh, coarser biome borders.
@export var biome_resolution := 32

@export_group("Colors")
@export var seabed_color := Color(0.15, 0.25, 0.35)
@export var beach_color := Color(0.96, 0.859, 0.202, 1.0)
@export var grassland_color := Color(0.222, 0.562, 0.09, 1.0)
@export var forest_color := Color(0.018, 0.22, 0.058, 1.0)
@export var desert_color := Color(1.0, 0.537, 0.165, 1.0)
@export var rock_color := Color(0.4, 0.263, 0.212)
@export var snow_color := Color(0.95, 0.95, 0.97)

#endregion

## The last built biome map (null until update() runs).
var biome_map: PlanetMap
var _height_map: PlanetMap
var _humidity_noise := FastNoiseLite.new()

func _ready() -> void:
	if randomize_humidity_pattern and not Engine.is_editor_hint():
		_humidity_noise.seed = randi()


func get_humidity_noise_seed() -> int:
	return _humidity_noise.seed


func set_humidity_noise_seed(seed_value: int) -> void:
	_humidity_noise.seed = seed_value

#region Biomes
## Builds the biome map from the planet's "height" map and water level
func update(planetoid: Planetoid) -> PlanetMap:
	_height_map = planetoid.get_map("height")
	_humidity_noise.frequency = humidity_noise_frequency
	var water := planetoid.get_water_level()
	var radius := planetoid.get_base_radius()
	biome_map = planetoid.process_maps(["height"], func(dir: Vector3, v: Array) -> float:
		return float(classify(dir, v[0], water, radius)), biome_resolution)
	return biome_map


## True if any spot within beach_width_deg of dir is underwater (= dir is at a coast).
func _near_water(dir: Vector3, water_level: float) -> bool:
	var helper := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var tangent := dir.cross(helper).normalized()
	var bitangent := dir.cross(tangent)
	var a := deg_to_rad(beach_width_deg)
	for k in 6: # 6 points on a small ring around dir
		var phi := TAU * k / 6.0
		var d := dir * cos(a) + (tangent * cos(phi) + bitangent * sin(phi)) * sin(a)
		if _height_map.get_value(d.normalized()) < water_level:
			return true
	return false


## Returns the biome at one spot of the planet.
## [param dir] = direction from the planet centre, [param height] = heightmap value there,
## [param water_level] = current water level (same unit as height), [param radius] = base planet radius.
##
## Local climate is computed first:[br]
## - altitude = height above the water, as a fraction of the radius[br]
## - local temperature = [member temperature] − colder toward the poles ([member latitude_cooling])
##   − colder with altitude ([member altitude_cooling])[br]
## - local humidity = [member humidity] + wetter near the coast ([member coast_wetness])
##   ± dry/wet regions from noise ([member humidity_variation])
##
## Then the first matching rule wins:[br]
## 1. SEABED: below the water[br]
## 2. BEACH: lower than [member beach_max_height_ratio] and water within [member beach_width_deg][br]
## 3. SNOW: local temperature below [member snow_temperature][br]
## 4. ROCK: higher than [member rock_height_ratio][br]
## 5. DESERT: warmer than [member desert_min_temperature] and drier than [member desert_max_humidity][br]
## 6. FOREST: wetter than [member forest_min_humidity][br]
## 7. GRASSLAND: everything else
func classify(dir: Vector3, height: float, water_level: float, radius: float) -> Biome:
	if height < water_level:
		return Biome.SEABED

	var altitude := (height - water_level) / radius # height above the water, as a fraction of the radius
	var latitude := absf(dir.y)                       # 0 at the equator, 1 at the poles
	var local_temp := temperature - latitude_cooling * latitude - altitude_cooling * altitude
	var coast := 1.0 - clampf(altitude / coast_range_ratio, 0.0, 1.0) # 1 at the shore, 0 inland
	#var local_humidity := humidity + coast_wetness * coast
	var local_humidity := humidity + coast_wetness * coast \
			+ humidity_variation * 2.0 * _humidity_noise.get_noise_3dv(dir) # noise ~ ±0.5, so ×2

	if altitude < beach_max_height_ratio and _near_water(dir, water_level):
		return Biome.BEACH
	if local_temp < snow_temperature:
		return Biome.SNOW
	if altitude > rock_height_ratio:
		return Biome.ROCK
	if local_temp > desert_min_temperature and local_humidity < desert_max_humidity:
		return Biome.DESERT
	if local_humidity > forest_min_humidity:
		return Biome.FOREST
	return Biome.GRASSLAND


## The display colour of a biome ID (as stored in the biome map).
func color_for(biome_id: int) -> Color:
	match biome_id:
		Biome.SEABED: return seabed_color
		Biome.BEACH: return beach_color
		Biome.FOREST: return forest_color
		Biome.DESERT: return desert_color
		Biome.ROCK: return rock_color
		Biome.SNOW: return snow_color
	return grassland_color
#endregion
