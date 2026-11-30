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

## Returns the direction (in TerrainManager space) where the next sculpt should happen.
func pick_target_dir() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.FORWARD
	return terrain_manager.to_local(cam.global_position).normalized()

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
