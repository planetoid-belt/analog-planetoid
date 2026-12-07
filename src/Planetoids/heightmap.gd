@tool
class_name Heightmap
extends PlanetMap
## Terrain height per pixel: offset from the base sphere in world units (0 = untouched).

func _init(res: int = 64) -> void:
	super(res)

## Height at a direction (nearest pixel).
func get_height(dir: Vector3) -> float:
	return get_value(dir)

## Stores a height at a direction (nearest pixel).
func set_height(dir: Vector3, h: float) -> void:
	set_value(dir, h)
