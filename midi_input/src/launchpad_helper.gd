extends Node
class_name LaunchpadHelper

signal pad_event(
	region: StringName,
	pitch: int,
	column: int,
	pressed: bool,
	velocity: int,
	note_id: StringName
)

var _controller: MidiController
@export var climate_controller: ClimateController

const TEMPERATURE_ROW_COLORS: PackedInt32Array = [69, 45, 90, 73, 13, 9, 106, 72]
const WATER_ROW_COLORS: PackedInt32Array = [49, 69, 67, 45, 79, 41, 40, 3]
const HUMIDITY_ROW_COLORS: PackedInt32Array = [9, 126, 109, 8, 73, 86, 88, 87]

signal water_level_pad_event(pitch: float, velocity: int, note_down: bool, note_id: StringName)
signal humidity_pad_event(pitch: float, velocity: int, note_down: bool, note_id: StringName)
signal temperature_pad_event(pitch: float, velocity: int, note_down: bool, note_id: StringName)

func _ready() -> void:
	# This guy MUST be under a midi controller
	_controller = get_parent() as MidiController

	if _controller == null:
		push_error("LaunchpadHelper must be a child of a MidiController.")
		return

	if not _controller.raw_midi_event.is_connected(_on_raw_midi_event):
		_controller.raw_midi_event.connect(_on_raw_midi_event)


func _on_raw_midi_event(event: InputEventMIDI) -> void:
	var pressed := event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0
	var released := (
		event.message == MIDI_MESSAGE_NOTE_OFF
		or (event.message == MIDI_MESSAGE_NOTE_ON and event.velocity == 0)
	)

	if not pressed and not released:
		return

	var cell := pad_cell_from_pitch(event.pitch)
	if cell.x < 0:
		return

	var region := region_for_cell(cell)
	var note_id := StringName(
		"launchpad:%d:%d:%d" % [event.device, event.channel, event.pitch]
	)

	pad_event.emit(region, event.pitch, cell.x, pressed, event.velocity, note_id)

	var normalized_pitch := float(cell.y) / 7.0

	match cell.x:
		2:
			temperature_pad_event.emit(normalized_pitch, event.velocity, pressed, note_id)
		3, 4:
			water_level_pad_event.emit(normalized_pitch, event.velocity, pressed, note_id)
		5:
			humidity_pad_event.emit(normalized_pitch, event.velocity, pressed, note_id)


func pad_cell_from_pitch(pitch: int) -> Vector2i:
	var row_from_bottom := floori(float(pitch) / 10.0) - 1
	var column := pitch % 10 - 1

	if row_from_bottom < 0 or row_from_bottom > 7 or column < 0 or column > 7:
		return Vector2i(-1, -1)

	# x is column; y is row counted upward from the bottom.
	return Vector2i(column, row_from_bottom)


func region_for_cell(cell: Vector2i) -> StringName:
	match cell.x:
		0, 7:
			return &"c4"
		2, 5:
			return &"c5"
		1:
			return &"temperature"
		3, 4:
			return &"water"
		6:
			return &"humidity"
		_:
			return &""

func water_velocity(row: int, water_level: float) -> int:
	var lit_count := roundi(clampf(water_level, 0.0, 1.0) * 8.0)
	if row >= lit_count:
		return 0

	var color_index := row + WATER_ROW_COLORS.size() - lit_count
	return WATER_ROW_COLORS[color_index]


func velocity_for_cell(cell: Vector2i, water_level_override: float = -1.0) -> int:
	match cell.x:
		0, 7:
			return 48
		2, 5:
			return 60
		1:
			return TEMPERATURE_ROW_COLORS[cell.y]
		3, 4:
			var water_level := 0.5
			if is_instance_valid(climate_controller):
				water_level = climate_controller.water_level
			if water_level_override >= 0.0:
				water_level = water_level_override
			return water_velocity(cell.y, water_level)
		6:
			return HUMIDITY_ROW_COLORS[cell.y]
		_:
			return 0
func _exit_tree() -> void:
	if (
		is_instance_valid(_controller)
		and _controller.raw_midi_event.is_connected(_on_raw_midi_event)
	):
		_controller.raw_midi_event.disconnect(_on_raw_midi_event)
