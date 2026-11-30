class_name SculptController
extends Node
## Decides when and where the terrain is sculpted, and forwards it to the TerrainManager.
##
## Input (keyboard for now, MIDI later) calls [method sculpt]. This script picks the location
## and brush settings; [TerrainManager] does the actual terrain change.

@export var terrain_manager: TerrainManager

## Angular size of the sculpting brush, in degrees
@export var brush_radius_deg: float = 15.0
## How much one press raises/lowers the terrain, as a fraction of the planet radius.
@export var brush_strength: float = 0.03
## Enables the Up/Down keyboard test (raise/lower where the camera looks).
@export var debug_keys: bool = true

## How far from the camera-facing point a sculpt may land, in degrees. 90 = the horizon.
@export_range(0.0, 90.0) var visible_angle_deg: float = 55.0
## Sculpts stay between this latitude north and south (the camera sits at the equator).
@export_range(0.0, 90.0) var max_latitude_deg: float = 60.0

## How the sculpt location is chosen.
enum Placement { CENTER, RANDOM_VISIBLE }
## CENTER = always the point facing the camera. RANDOM_VISIBLE = random spot on the visible side.
@export var placement: Placement = Placement.RANDOM_VISIBLE
const MAX_PLACEMENT_TRIES := 20

## Direction from the planet centre toward the camera, in TerrainManager space.
func _camera_dir() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.FORWARD
	return terrain_manager.to_local(cam.global_position).normalized()

## True if dir is on the visible side and inside the latitude band.
func is_visible(dir: Vector3) -> bool:
	dir = dir.normalized()
	var facing := dir.dot(_camera_dir()) >= cos(deg_to_rad(visible_angle_deg))
	var in_band := absf(dir.y) <= sin(deg_to_rad(max_latitude_deg))
	return facing and in_band

## Returns the direction where the next sculpt should happen.
func pick_target_dir() -> Vector3:
	var cam_dir := _camera_dir()
	if placement == Placement.CENTER:
		return cam_dir
	for i in MAX_PLACEMENT_TRIES:
		var d := random_dir_in_cap(cam_dir, visible_angle_deg)
		if is_visible(d):
			return d
	return cam_dir # fallback: centre is always visible
	
## Returns a random direction within angle_deg of center
func random_dir_in_cap(center: Vector3, angle_deg: float) -> Vector3:
	center = center.normalized()
	# two directions perpendicular to center (and to each other)
	var helper := Vector3.UP if absf(center.y) < 0.99 else Vector3.RIGHT
	var tangent := center.cross(helper).normalized()
	var bitangent := center.cross(tangent)

	var cos_theta := randf_range(cos(deg_to_rad(angle_deg)), 1.0) # uniform in cos → even spread
	var sin_theta := sqrt(1.0 - cos_theta * cos_theta)
	var phi := randf() * TAU                                       # TAU = 2π = full circle

	return (center * cos_theta + (tangent * cos(phi) + bitangent * sin(phi)) * sin_theta).normalized()

## Raises (strength > 0) or lowers (strength < 0) the terrain at the picked location.
## strength 1.0 = one normal press. radius_deg <= 0 uses brush_radius_deg.
func sculpt(strength: float, radius_deg: float = -1.0) -> void:
	if radius_deg <= 0:
		radius_deg = brush_radius_deg
	var amount := strength * brush_strength * terrain_manager.get_base_radius()
	terrain_manager.apply_brush(pick_target_dir(), radius_deg, amount)
	
## Keyboard test: Up raises, Down lowers. Only active when debug_keys is on.
func _unhandled_input(event: InputEvent) -> void:
	if not debug_keys:
		return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_UP:
			sculpt(1.0)
		elif event.keycode == KEY_DOWN:
			sculpt(-1.0)		

func _ready() -> void:
	# TEST random_dir_in_cap (remove after)
	var c := _camera_dir()
	var min_dot := 1.0
	for i in 1000:
		var d := random_dir_in_cap(c, 30.0)
		min_dot = minf(min_dot, d.dot(c))
	print("widest sample: ", rad_to_deg(acos(min_dot)), "°")   # just under 30
