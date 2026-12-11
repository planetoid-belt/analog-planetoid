@tool
class_name WaterManager
extends Node3D
## The planet's ocean: a sphere whose radius is base_radius + water_level.
##
## water_level uses the same unit as the heightmap (height offset from the base sphere),
## so "underwater" is simply height < water_level.
## Control it with [member water_fill]: 0 = no water (below the lowest possible terrain),
## 1 = fully submerged (above the highest possible terrain).

signal water_level_changed(water_level: float) ## Emitted whenever the water level changes.

#region Exports
## How full the planet is: 0 = no water, 1 = everything submerged.
@export_range(0.0, 1.0, 0.005) var water_fill := 0.35:
	set(value):
		water_fill = clampf(value, 0.0, 1.0)
		_update_sphere()
		water_level_changed.emit(get_water_level())

## Extra distance below the lowest / above the highest terrain at fill 0 / 1,
## as a fraction of the planet radius, so the extremes are really dry / really covered.
@export var range_margin_ratio := 0.01

## Material for the water sphere. Leave empty for a simple transparent blue placeholder.
@export var water_material: StandardMaterial3D:
	set(value):
		water_material = value
		_update_sphere()
#endregion


#region State
var _base_radius := 1.0
var _min_height := -0.15 ## lowest possible terrain height, set by Planetoid
var _max_height := 0.25  ## highest possible terrain height, set by Planetoid
var _mesh_instance: MeshInstance3D
var _sphere := SphereMesh.new()
var _placeholder_material: StandardMaterial3D
#endregion


#region Lifecycle
func _ready() -> void:
	_sphere.radial_segments = 64
	_sphere.rings = 32
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "WaterSphere"
	_mesh_instance.mesh = _sphere
	add_child(_mesh_instance) # no owner: generated, never saved into the scene
	_update_sphere()

#endregion


#region Water Level
## Called by Planetoid: planet size and the terrain's possible height range.
func set_planet_info(base_radius: float, min_height: float, max_height: float) -> void:
	_base_radius = base_radius
	_min_height = min_height
	_max_height = max_height
	_update_sphere()
	water_level_changed.emit(get_water_level())


## Sets how full the planet is (0 = dry, 1 = submerged). Use this from instruments.
func set_water_fill(fill: float) -> void:
	water_fill = fill # the setter clamps, updates the sphere and emits the signal


## Water surface as a height offset, same unit as the heightmap. height < this = underwater.
func get_water_level() -> float:
	var margin := range_margin_ratio * _base_radius
	return lerpf(_min_height - margin, _max_height + margin, water_fill)


## Resizes the sphere and applies the material.
func _update_sphere() -> void:
	if _mesh_instance == null:
		return # not ready yet

	if water_material != null:
		_mesh_instance.material_override = water_material
	else:
		if _placeholder_material == null:
			_placeholder_material = _default_material()
		_mesh_instance.material_override = _placeholder_material

	var r := maxf(_base_radius + get_water_level(), 0.001)
	_sphere.radius = r
	_sphere.height = r * 2.0


func _default_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.15, 0.4, 0.8, 0.6)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.2
	return mat
#endregion
