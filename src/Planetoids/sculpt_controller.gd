class_name SculptController
extends Node
## Decides when and where the terrain is sculpted, and forwards it to the TerrainManager.
##
## Any instrument starts and ends strokes with [method start_stroke] / [method end_stroke]
## (a held note = one stroke). Pitch below 0.5 digs, above raises; further from 0.5 = bigger.
## Held strokes grow every [member growth_interval] seconds at a random visible location.

## How the sculpt location is chosen.
enum Placement { CENTER, RANDOM_VISIBLE }

const MAX_PLACEMENT_TRIES := 20
const NUM_SLOTS := 6 ## number of keyboard keys (actions sculpt_1..sculpt_N)

#region Exports
## The TerrainManager this controller sculpts.
@export var terrain_manager: TerrainManager

@export_group("Placement")
## CENTER = always the point facing the camera. RANDOM_VISIBLE = random spot on the visible side.
@export var placement: Placement = Placement.RANDOM_VISIBLE
## How far from the camera-facing point a sculpt may land, in degrees. 90 = the horizon.
@export_range(0.0, 90.0) var visible_angle_deg: float = 55.0
## Sculpts stay between this latitude north and south (the camera sits at the equator).
@export_range(0.0, 90.0) var max_latitude_deg: float = 60.0

@export_group("Brush")
## Brush size for the smallest change (notes near the middle), in degrees.
@export var min_radius_deg: float = 6.0
## Brush size for the biggest change (lowest and highest notes), in degrees.
@export var max_radius_deg: float = 15.0

@export_group("Growth")
## How fast a held note raises or lowers the terrain, as a fraction of the planet radius per second.
@export var growth_rate: float = 0.1
## Seconds between growth steps while notes are held. Lower = smoother but more work.
@export var growth_interval: float = 0.1
#endregion


#region State
## Active strokes (held notes): id -> { "dir": Vector3, "radius": float, "strength": float }
var _strokes: Dictionary = {}
var _tick_timer := 0.0
#endregion


#region Lifecycle & Input
## Keyboard adapter: Q W E R T Y (actions sculpt_1..6) act as a 6-note instrument.
## Q = biggest dig ... Y = biggest raise.
func _unhandled_input(event: InputEvent) -> void:
	for i in range(1, NUM_SLOTS + 1):
		var action := "sculpt_%d" % i
		if event.is_action_pressed(action):
			start_stroke("keys_%d" % i, _slot_to_pitch(i))
		elif event.is_action_released(action):
			end_stroke("keys_%d" % i)

## Grows every held stroke a little, once per growth_interval.
func _process(delta: float) -> void:
	if _strokes.is_empty():
		_tick_timer = 0.0
		return
	_tick_timer += delta
	if _tick_timer < growth_interval:
		return
	_tick_timer -= growth_interval

	var base := terrain_manager.get_base_radius()
	for stroke in _strokes.values():
		var amount: float = stroke["strength"] * growth_rate * growth_interval * base
		terrain_manager.apply_brush(stroke["dir"], stroke["radius"], amount)


## Stops all strokes when the window loses focus, since the key release would never arrive.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_strokes.clear()
#endregion


#region Strokes
## Starts sculpting for a held note. Pitch below 0.5 digs, above raises.
func start_stroke(id: String, pitch: float, strength: float = 1.0) -> void:
	# print(id, ": ", pitch, ", ", strength)
	
	var offset := pitch - 0.5                         # -0.5 (lowest) .. +0.5 (highest)
	var direction := -1.0 if offset < 0.0 else 1.0    # below middle digs, above raises
	var size := absf(offset) * 2.0                    # 0 at the middle, 1 at the ends
	_strokes[id] = {
		"dir": pick_target_dir(),
		"radius": radius_for_pitch(size),
		"strength": strength * direction,
	}


## Stops sculpting for a released note.
func end_stroke(id: String) -> void:
	_strokes.erase(id)


## Maps a normalized pitch (0 = lowest, 1 = highest) to a brush radius in degrees.
func radius_for_pitch(pitch: float) -> float:
	return lerpf(min_radius_deg, max_radius_deg, pitch)


## Normalized pitch for keyboard slot 1..NUM_SLOTS (slot 1 = 0.0, last slot = 1.0).
func _slot_to_pitch(slot: int) -> float:
	return float(slot - 1) / float(NUM_SLOTS - 1)
#endregion


#region Placement
## Returns the direction where the next sculpt should happen.
func pick_target_dir() -> Vector3:
	var cam_dir := PlanetPlacement.camera_dir(terrain_manager)
	if placement == Placement.CENTER:
		return cam_dir
	return PlanetPlacement.random_visible_dir(cam_dir, visible_angle_deg, max_latitude_deg, MAX_PLACEMENT_TRIES)
#endregion


func _on_normalized_midi_note(pitch: float, velocity: int, note_down: bool, note_id: StringName) -> void:
	if StateManager.state != StateManager.curr_state.TerrainPass:
		return
	if note_down:
		var strength := float(velocity) / 127.0
		start_stroke(String(note_id), pitch, strength)
	else:
		end_stroke(String(note_id))
	
	
func _print_midi_info(midi_event):
	print(midi_event)
	print("Channel ", midi_event.channel, " Message ", midi_event.message)
	print("Pitch ", midi_event.pitch, " Velocity ", midi_event.velocity)
	#print("Instrument ", midi_event.instrument)
	print("Pressure ", midi_event.pressure)
	#print("Controller number: ", midi_event.controller_number)
	#print("Controller value: ", midi_event.controller_value)
