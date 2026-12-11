@icon("res://midi_input/src/recorder.svg")

extends Node
class_name MidiRecorder

signal chunk_completed(chunk_index: int, midi_data: SMF.SMFData)
signal chunk_saved(chunk_index: int, path: String, success: bool)

const SAVE_DIRECTORY := "user://recordings"

const CHUNK_DURATION_SECONDS := 60.0
const MIDI_TIMEBASE := 480
const DEFAULT_TEMPO_US_PER_QUARTER := 625_000 # 96 BPM

## MIDI controller nodes to be recorded
@export var midi_input_hub: MidiInputHub

@export var recording_track_id := "planetoid_default"

var _controllers: Array[MidiController] = []
var completed_chunks: Array[SMF.SMFData] = []

var _recording := false
var _chunk_started_ms := 0
var _chunk_events: Array[Dictionary] = []

var _recording_session_dir := ""

func _ready() -> void:
	if midi_input_hub == null:
		push_error("MidiRecorder needs a MidiInputHub reference.")
		return

	var callback := Callable(self, "_on_mapped_midi_event")

	for child in midi_input_hub.get_children():
		if child is MidiController:
			var controller := child as MidiController
			_controllers.append(controller)

			if not controller.mapped_midi_event.is_connected(callback):
				controller.mapped_midi_event.connect(callback)

	if _controllers.is_empty():
		push_warning("MidiRecorder found no MidiController children on the MIDI hub.")

	if not midi_input_hub.release_active_notes.is_connected(_on_create_stage_ended):
		midi_input_hub.release_active_notes.connect(_on_create_stage_ended)
	if not StateManager.change_state.is_connected(_on_state_changed):
		StateManager.change_state.connect(_on_state_changed)

	if StateManager.is_pass_state(StateManager.state):
		start_recording()


func _process(_delta: float) -> void:
	if _recording and _chunk_elapsed_seconds() >= CHUNK_DURATION_SECONDS:
		_finish_chunk()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("start_recording"):
		start_recording()
	elif event.is_action_pressed("stop_recording"):
		stop_recording()
	elif event.is_action_pressed("save_recording (debug)"):
		if not save_latest_chunk():
			push_warning(
				"No completed MIDI chunk to save. Stop recording with M first, "
				+ "and make sure MIDI input was received."
			)


func is_recording() -> bool:
	return _recording


func _new_recording_session_dir() -> String:
	var track_id := recording_track_id.strip_edges()
	track_id = track_id.replace("/", "_").replace("\\", "_").replace("..", "_")
	if track_id.is_empty():
		track_id = "unassigned"

	var timestamp := Time.get_datetime_string_from_system(true, false)
	timestamp = timestamp.replace(":", "-")
	var take_id := "take_%s_%d" % [timestamp, Time.get_ticks_msec()]

	return SAVE_DIRECTORY.path_join(track_id).path_join(take_id)


func _on_state_changed(new_state: int) -> void:
	if StateManager.is_pass_state(new_state as StateManager.curr_state):
		start_recording()


func _on_create_stage_ended() -> void:
	stop_recording()


func start_recording() -> void:
	if not StateManager.is_pass_state(StateManager.state):
		return
	if _controllers.is_empty() or _recording:
		return

	completed_chunks.clear()
	_recording_session_dir = _new_recording_session_dir()
	_recording = true
	_begin_chunk()
	print("Recording in progress: ", _recording_session_dir)


func stop_recording() -> void:
	if not _recording:
		return

	_recording = false
	print("Recording stopped")

	if not _chunk_events.is_empty():
		_finish_chunk()

func save_chunk(index: int, path: String = "") -> bool:
	if index < 0 or index >= completed_chunks.size():
		return false

	if path.is_empty():
		if not _recording_session_dir.is_empty():
			path = _recording_session_dir.path_join(
				"chunk_%03d.mid" % (index + 1)
			)
		else:
			path = _next_available_chunk_path()
	elif FileAccess.file_exists(path):
		chunk_saved.emit(index, path, false)
		push_warning("Refusing to overwrite existing MIDI file: %s" % path)
		return false

	var target_directory := path.get_base_dir()
	if target_directory.is_empty():
		target_directory = SAVE_DIRECTORY
	var absolute_directory := ProjectSettings.globalize_path(target_directory)
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_directory)
	if directory_error != OK:
		chunk_saved.emit(index, path, false)
		push_error("Could not create MIDI recording directory: %s" % absolute_directory)
		return false

	var writer := SMF.new()
	var bytes: PackedByteArray = writer.write(completed_chunks[index])
	if bytes.is_empty():
		chunk_saved.emit(index, path, false)
		push_error("Could not encode MIDI chunk %d." % index)
		return false

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		chunk_saved.emit(index, path, false)
		push_error("Could not save MIDI file '%s'. Error: %s" % [
			path,
			error_string(FileAccess.get_open_error())
		])
		return false

	file.store_buffer(bytes)
	file.close()
	chunk_saved.emit(index, path, true)
	print("Saved MIDI recording: ", ProjectSettings.globalize_path(path))
	return true


func save_latest_chunk() -> bool:
	if completed_chunks.is_empty():
		return false
	return save_chunk(completed_chunks.size() - 1)


func _next_available_chunk_path() -> String:
	var file_number := 1
	var candidate := "%s/chunk_%03d.mid" % [SAVE_DIRECTORY, file_number]
	while FileAccess.file_exists(candidate):
		file_number += 1
		candidate = "%s/chunk_%03d.mid" % [SAVE_DIRECTORY, file_number]
	return candidate


func _on_mapped_midi_event(event: InputEventMIDI) -> void:
	if not _recording:
		return

	var elapsed := _chunk_elapsed_seconds()
	_chunk_events.append({
		"seconds": elapsed,
		"event": event.duplicate() as InputEventMIDI,
	})


func _begin_chunk() -> void:
	_chunk_started_ms = Time.get_ticks_msec()
	_chunk_events.clear()


func _chunk_elapsed_seconds() -> float:
	return float(Time.get_ticks_msec() - _chunk_started_ms) / 1000.0


func _finish_chunk() -> void:
	var chunk := _build_smf_chunk()
	if chunk != null:
		var index := completed_chunks.size()
		completed_chunks.append(chunk)

		if not save_chunk(index):
			push_warning("Could not save recorded MIDI chunk %d." % index)

		chunk_completed.emit(index, chunk)

	_begin_chunk()


func _build_smf_chunk() -> SMF.SMFData:
	if _chunk_events.is_empty():
		return null

	var events: Array[SMF.MIDIEventChunk] = []

	events.append(SMF.MIDIEventChunk.new(
		0,
		0,
		SMF.MIDIEventSystemEvent.new({
			"type": SMF.MIDISystemEventType.set_tempo,
			"bpm": DEFAULT_TEMPO_US_PER_QUARTER,
		})
	))

	_append_controller_setup_events(events)

	for item in _chunk_events:
		var event := item["event"] as InputEventMIDI
		var absolute_tick := int(round(
			float(item["seconds"]) * 1_000_000.0
			/ DEFAULT_TEMPO_US_PER_QUARTER
			* MIDI_TIMEBASE
		))
		var midi_event := _to_smf_event(event)
		if midi_event == null:
			continue

		events.append(SMF.MIDIEventChunk.new(
			absolute_tick,
			clampi(event.channel, 0, 15),
			midi_event
		))

	# SMF.MIDIEventChunk.time is absolute time in ticks.
	var track := SMF.MIDITrack.new(0, events)
	return SMF.SMFData.new(SMF.SMFFormat.format_0, 1, MIDI_TIMEBASE, [track])

func _append_controller_setup_events(
	events: Array[SMF.MIDIEventChunk]
) -> void:
	var configured_channels: Dictionary = {}

	for controller in _controllers:
		if not is_instance_valid(controller):
			continue
		var channel := controller.output_channel

		if configured_channels.has(channel):
			push_warning(
				"Multiple MIDI controllers use output channel %d. "
				% channel
				+ "Each instrument needs its own channel for correct playback."
			)
			continue

		configured_channels[channel] = true

		var bank_msb := (controller.bank_number >> 7) & 0x7F
		var bank_lsb := controller.bank_number & 0x7F

		# Bank Select MSB (CC 0), then LSB (CC 32), then Program Change.
		events.append(SMF.MIDIEventChunk.new(
			0,
			channel,
			SMF.MIDIEventControlChange.new(0, bank_msb)
		))
		events.append(SMF.MIDIEventChunk.new(
			0,
			channel,
			SMF.MIDIEventControlChange.new(32, bank_lsb)
		))
		events.append(SMF.MIDIEventChunk.new(
			0,
			channel,
			SMF.MIDIEventProgramChange.new(controller.preset_number)
		))

func _to_smf_event(event: InputEventMIDI) -> SMF.MIDIEvent:
	match event.message:
		MIDI_MESSAGE_NOTE_ON:
			if event.velocity == 0:
				return SMF.MIDIEventNoteOff.new(event.pitch, 0)
			return SMF.MIDIEventNoteOn.new(event.pitch, event.velocity)
		MIDI_MESSAGE_NOTE_OFF:
			return SMF.MIDIEventNoteOff.new(event.pitch, event.velocity)
		MIDI_MESSAGE_CONTROL_CHANGE:
			return SMF.MIDIEventControlChange.new(
				event.controller_number,
				event.controller_value
			)
		MIDI_MESSAGE_PROGRAM_CHANGE:
			return SMF.MIDIEventProgramChange.new(event.instrument)
		MIDI_MESSAGE_CHANNEL_PRESSURE:
			return SMF.MIDIEventChannelPressure.new(event.pressure)
		MIDI_MESSAGE_PITCH_BEND:
			return SMF.MIDIEventPitchBend.new(event.pitch)
		_:
			return null
