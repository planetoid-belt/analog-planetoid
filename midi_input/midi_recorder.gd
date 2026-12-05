extends Node
class_name MidiRecorder

signal chunk_completed(chunk_index: int, midi_data: SMF.SMFData)
signal chunk_saved(chunk_index: int, path: String, success: bool)
const SAVE_DIRECTORY := "res://recordings"

const CHUNK_DURATION_SECONDS := 60.0
const MIDI_TIMEBASE := 480
const DEFAULT_TEMPO_US_PER_QUARTER := 625_000 # 96 BPM

@export_node_path("MidiController") var midi_controller_path: NodePath

var completed_chunks: Array[SMF.SMFData] = []

var _controller: MidiController
var _recording := false
var _chunk_started_ms := 0
var _chunk_events: Array[Dictionary] = []


func _ready() -> void:
	_controller = get_node_or_null(midi_controller_path) as MidiController
	if _controller == null:
		push_error("MidiRecorder needs midi_controller_path set.")
		return

	_controller.raw_midi_event.connect(_on_raw_midi_event)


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


func start_recording() -> void:
	if _controller == null or _recording:
		return
	print("Recording in progress")
	_recording = true
	_begin_chunk()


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
		path = _next_available_chunk_path()
	elif FileAccess.file_exists(path):
		chunk_saved.emit(index, path, false)
		push_warning("Refusing to overwrite existing MIDI file: %s" % path)
		return false

	var absolute_directory := ProjectSettings.globalize_path(SAVE_DIRECTORY)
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


func _on_raw_midi_event(event: InputEventMIDI) -> void:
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
			clampi(event.channel - 1, 0, 15),
			midi_event
		))

	# SMF.MIDIEventChunk.time is absolute time in ticks.
	var track := SMF.MIDITrack.new(0, events)
	return SMF.SMFData.new(SMF.SMFFormat.format_0, 1, MIDI_TIMEBASE, [track])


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
