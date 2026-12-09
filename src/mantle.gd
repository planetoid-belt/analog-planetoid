extends Node3D

@export var terrain_manager: TerrainManager
@export var planetoid: Planetoid
@export var shore_margin: float = 0.01
@export var surface_clearance: float = 0.01

const TEST_DOT_COUNT := 24
const MAX_SPAWN_ATTEMPTS := 100

# Called when the node enters the scene tree for the first time.
var _spawn_started := false

func _ready() -> void:
	var sphere := terrain_manager.quadsphere
	if sphere == null:
		push_error("Mantle: TerrainManager has no QuadSphere")
		return

	sphere.changed.connect(_on_source_mesh_changed, CONNECT_ONE_SHOT)

func _on_source_mesh_changed() -> void:
	terrain_manager.chunks_rebuilt.connect(_on_final_chunks_rebuilt, CONNECT_ONE_SHOT)

func _on_final_chunks_rebuilt(chunk_count: int) -> void:
	if chunk_count <= 0:
		return

	call_deferred("_spawn_test_dots")

func _spawn_test_dots() -> void:
	var spawned := 0
	var attempts_total := 0
	
	var height: float = terrain_manager.heightmap.sample(Vector3.UP)
	var water_level: float = planetoid.get_water_level()
	print("height=", height, " water=", water_level, " threshold=", water_level + shore_margin)

	var arrays: Array = terrain_manager.quadsphere.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	print("manager base radius: ", terrain_manager.get_base_radius())
	print("source mesh vertex radius: ", vertices[0].length())

	var top: Variant = try_place_on_land(Vector3.UP)
	if top != null:
		print("dot world radius: ", to_global(top).distance_to(planetoid.global_position))
		print("mesh world radius: ", terrain_manager.to_global(vertices[0]).distance_to(planetoid.global_position))
	print("sample top radius: ", top.length() if top != null else "underwater")
	print("top world radius: ", to_global(top).distance_to(planetoid.global_position) if top != null else "underwater")

	for i in TEST_DOT_COUNT:
		var placed := false

		for attempt in MAX_SPAWN_ATTEMPTS:
			attempts_total += 1
			var point: Variant = try_place_on_land(_random_direction())
			if point == null:
				continue

			print("Creating dot ", i, " at ", point)
			_create_debug_dot(point)
			spawned += 1
			placed = true
			break

		if not placed:
			push_warning("Couldn't place dot %d" % i)

	print("Spawned ", spawned, " of ", TEST_DOT_COUNT, " dots in ", attempts_total, " attempts")
	print("Heightmap: ", terrain_manager.heightmap, "; water level: ", planetoid.get_water_level())

func _random_direction() -> Vector3:
	var y := randf_range(-1.0, 1.0)
	var angle := randf_range(0.0, TAU)
	var ring_radius := sqrt(1.0 - y * y)
	return Vector3(ring_radius * cos(angle), y, ring_radius * sin(angle))


func _create_debug_dot(point: Vector3) -> void:
	var dot := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.08
	mesh.height = 0.16

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.MAGENTA
	dot.material_override = material
	dot.mesh = mesh
	add_child(dot)
	dot.position = point


## Placement helpet
func try_place_on_land(direction: Vector3) -> Variant:
	var dir := direction.normalized()
	var height: float = terrain_manager.heightmap.sample(dir)

	if height < planetoid.get_water_level() + shore_margin:
		return null

	return dir * (planetoid.get_base_radius() + height + surface_clearance)
