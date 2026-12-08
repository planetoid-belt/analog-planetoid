class_name PlanetPlacement
extends RefCounted
## Static helpers for picking spots on the planet's visible side (used by sculpting and plants).
##
## Directions are unit vectors from the planet centre, in the local space of the node you pass
## to [method camera_dir] (usually the TerrainManager), so they match the heightmap and maps.


## Direction from the planet centre toward the active camera, in [param space]'s local coordinates.
static func camera_dir(space: Node3D) -> Vector3:
	var cam := space.get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.FORWARD
	return space.to_local(cam.global_position).normalized()


## True if [param dir] is within [param visible_angle_deg] of [param cam_dir]
## and between [param max_latitude_deg] north and south.
static func is_visible(dir: Vector3, cam_dir: Vector3, visible_angle_deg: float, max_latitude_deg: float) -> bool:
	dir = dir.normalized()
	var facing := dir.dot(cam_dir) >= cos(deg_to_rad(visible_angle_deg))
	var in_band := absf(dir.y) <= sin(deg_to_rad(max_latitude_deg))
	return facing and in_band


## Random direction within [param angle_deg] of [param center], evenly spread over that cap.
static func random_dir_in_cap(center: Vector3, angle_deg: float) -> Vector3:
	center = center.normalized()
	# two directions perpendicular to center (and to each other)
	var helper := Vector3.UP if absf(center.y) < 0.99 else Vector3.RIGHT
	var tangent := center.cross(helper).normalized()
	var bitangent := center.cross(tangent)

	var cos_theta := randf_range(cos(deg_to_rad(angle_deg)), 1.0) # uniform in cos → even spread
	var sin_theta := sqrt(1.0 - cos_theta * cos_theta)
	var phi := randf() * TAU                                       # TAU = 2π = full circle

	return (center * cos_theta + (tangent * cos(phi) + bitangent * sin(phi)) * sin_theta).normalized()


## Random visible direction. Falls back to [param cam_dir] (always visible) after [param tries] misses.
static func random_visible_dir(cam_dir: Vector3, visible_angle_deg: float, max_latitude_deg: float, tries: int = 20) -> Vector3:
	for i in tries:
		var d := random_dir_in_cap(cam_dir, visible_angle_deg)
		if is_visible(d, cam_dir, visible_angle_deg, max_latitude_deg):
			return d
	return cam_dir
