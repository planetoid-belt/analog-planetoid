@tool
class_name PlantType
extends Resource
## One plant species: what it looks like and where it may grow.
##
## [method suitability] gives a 0..1 chance for a spot (0 = can't grow, 1 = perfect).
## Biome weight × altitude curve (like adaptability parameters from Torres do Nascimento et al.
## Underwater plants are just species whose only non-zero biome weight is SEABED.
##
## Mesh convention: 1 unit tall, origin at the base (where it touches the ground), growing along +Y.
## It is scaled to [member height_ratio] × planet radius when placed.

enum Category { TREE, SHRUB }

@export var display_name := "Plant"
## Which player input spawns it.
@export var category := Category.TREE
## The model (1 unit tall, origin at the base). Its own material is used.
@export var mesh: Mesh

@export_group("Size")
## Height as a fraction of the planet radius.
@export var height_ratio := 0.04
## Random size change per plant: 0.3 = 70%..130%.
@export_range(0.0, 1.0) var size_variation := 0.3
## Free space this plant needs around it, in degrees of the planet.
@export var spacing_deg := 2.0

@export_group("Where It Grows")
## True: the altitude curve's x is depth below the water instead of height above it.
@export var aquatic := false
## Preference by altitude: x = 0 at the water line, 1 = highest possible terrain
## (or deepest possible seabed if aquatic). y = 0..1 multiplier. Empty = no preference.
@export var altitude_curve: Curve

@export_subgroup("Biome Weights")
@export_range(0.0, 1.0) var seabed := 0.0
@export_range(0.0, 1.0) var beach := 0.0
@export_range(0.0, 1.0) var grassland := 0.0
@export_range(0.0, 1.0) var forest := 0.0
@export_range(0.0, 1.0) var desert := 0.0
@export_range(0.0, 1.0) var rock := 0.0
@export_range(0.0, 1.0) var snow := 0.0


## How much this species likes a biome (0..1).
func biome_weight(biome_id: int) -> float:
	match biome_id:
		BiomeManager.Biome.SEABED: return seabed
		BiomeManager.Biome.BEACH: return beach
		BiomeManager.Biome.GRASSLAND: return grassland
		BiomeManager.Biome.FOREST: return forest
		BiomeManager.Biome.DESERT: return desert
		BiomeManager.Biome.ROCK: return rock
		BiomeManager.Biome.SNOW: return snow
	return 0.0


## Chance (0..1) that this species grows at a spot.
## [param altitude01]: 0 at the water line, 1 at the highest terrain (deepest seabed if aquatic).
func suitability(biome_id: int, altitude01: float) -> float:
	var s := biome_weight(biome_id)
	if s <= 0.0:
		return 0.0
	if altitude_curve != null:
		s *= clampf(altitude_curve.sample(clampf(altitude01, 0.0, 1.0)), 0.0, 1.0)
	return s


#region Placeholders
## The 5 placeholder trees. Used by PlantManager when no species are assigned.
static func placeholder_trees() -> Array[PlantType]:
	var kelp := _placeholder("Kelp", Color(0.25, 0.3, 0.1), _capsule(0.08), 0.07)
	kelp.aquatic = true
	kelp.seabed = 1.0
	kelp.altitude_curve = _curve([Vector2(0, 1), Vector2(1, 0.2)]) # prefers shallow water

	var palm := _placeholder("Palm", Color(0.75, 0.6, 0.35), _capsule(0.08), 0.05)
	palm.beach = 1.0
	palm.grassland = 0.15
	palm.altitude_curve = _curve([Vector2(0, 1), Vector2(0.3, 0)]) # only near the water

	var broadleaf := _placeholder("Broadleaf", Color(0.2, 0.55, 0.15), _capsule(0.2), 0.045)
	broadleaf.grassland = 0.5
	broadleaf.forest = 1.0
	broadleaf.altitude_curve = _curve([Vector2(0, 1), Vector2(1, 0.3)])

	var cactus := _placeholder("Cactus", Color(0.5, 0.75, 0.35), _box(0.12), 0.03)
	cactus.desert = 1.0

	var pine := _placeholder("Pine", Color(0.08, 0.3, 0.15), _cone(0.18), 0.05)
	pine.rock = 0.7
	pine.snow = 0.4
	pine.forest = 0.2
	pine.altitude_curve = _curve([Vector2(0, 0.3), Vector2(1, 1)]) # likes high ground

	return [kelp, palm, broadleaf, cactus, pine]


static func _placeholder(p_name: String, color: Color, prim: PrimitiveMesh, p_height_ratio: float) -> PlantType:
	var t := PlantType.new()
	t.display_name = p_name
	t.category = Category.TREE
	t.height_ratio = p_height_ratio
	t.mesh = _base_at_origin(prim, color)
	return t


## Primitive meshes are centred; shift up by half so the origin is at the base, and colour it.
static func _base_at_origin(prim: PrimitiveMesh, color: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.append_from(prim, 0, Transform3D(Basis(), Vector3(0, 0.5, 0)))
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mesh.surface_set_material(0, mat)
	return mesh


static func _capsule(radius: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = 1.0
	return m


static func _cone(radius: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.0
	m.bottom_radius = radius
	m.height = 1.0
	return m


static func _box(width: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(width, 1.0, width)
	return m


static func _curve(points: Array[Vector2]) -> Curve:
	var c := Curve.new()
	for p in points:
		c.add_point(p)
	return c
#endregion
