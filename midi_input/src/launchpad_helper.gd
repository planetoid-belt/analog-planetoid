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

func _ready() -> void:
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


func pad_cell_from_pitch(pitch: int) -> Vector2i:
	var row_from_bottom := floori(float(pitch) / 10.0) - 1
	var column := pitch % 10 - 1

	if row_from_bottom < 0 or row_from_bottom > 7 or column < 0 or column > 7:
		return Vector2i(-1, -1)

	# x is column; y is row counted upward from the bottom.
	return Vector2i(column, row_from_bottom)


func region_for_cell(cell: Vector2i) -> StringName:
	if cell.y <= 1:
		return &"melody"

	match cell.x:
		0, 1:
			return &"water"
		2, 3:
			return &"humidity"
		4, 5:
			return &"temperature"
		6, 7:
			return &"reserved"
		_:
			return &""


func _exit_tree() -> void:
	if (
		is_instance_valid(_controller)
		and _controller.raw_midi_event.is_connected(_on_raw_midi_event)
	):
		_controller.raw_midi_event.disconnect(_on_raw_midi_event)
