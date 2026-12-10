@icon("res://midi_input/src/player.svg")

extends Node
class_name MidiFileInput

signal playback_started(path: String)
signal playback_finished
signal playback_failed(path: String)

@export var play_midi := true
@export_file("*.mid") var midi_file_path := ""
## Midiplayer for playback
@export var midi_player: MidiPlayer
## MidiRecorder node to receive direct playback from
@export var midi_recorder: MidiRecorder
## Optional PlanetoidManager used to play saved MIDI files for loaded/focused planetoids
@export var planetoid_manager: PlanetoidManager

var _pending_chunks: Array[SMF.SMFData] = []

func _ready() -> void:
	if not play_midi:
		return

	if midi_player == null:
		push_error("MidiFileInput needs a MidiPlayer reference.")
		return
	if midi_recorder == null:
		push_error("MidiFileInput needs a MidiRecorder reference.")
		return
	if planetoid_manager == null:
		planetoid_manager = get_node_or_null("../../PlanetoidManager") as PlanetoidManager

	midi_player.finished.connect(_on_player_finished)
	midi_recorder.chunk_completed.connect(_on_recording_chunk_completed)
	StateManager.change_state.connect(_on_state_changed)

	# Handle a scene that starts in Finished with a recording or saved planet already available.
	if StateManager.state == StateManager.curr_state.Finished:
		if not midi_recorder.completed_chunks.is_empty():
			play_recording(midi_recorder.completed_chunks)
		else:
			_play_finished_if_idle.call_deferred()


func _on_state_changed(new_state: int) -> void:
	if not play_midi or midi_player == null:
		return
	if new_state != StateManager.curr_state.Finished:
		_pending_chunks.clear()
		midi_player.stop()
	else:
		_play_finished_if_idle.call_deferred()


func play_file(path: String) -> bool:
	if midi_player == null:
		return false
	if path.is_empty():
		playback_failed.emit(path)
		push_error("No MIDI file path was configured.")
		return false

	var probe := FileAccess.open(path, FileAccess.READ)
	if probe == null:
		playback_failed.emit(path)
		push_error("MIDI file is missing or unreadable: %s" % path)
		return false
	probe.close()

	_pending_chunks.clear()
	midi_player.stop()
	midi_player.file = path
	midi_player.smf_data = null
	midi_player.play()

	if not midi_player.playing:
		playback_failed.emit(path)
		return false

	playback_started.emit(path)
	return true


func play_files(paths: PackedStringArray) -> bool:
	if midi_player == null or paths.is_empty():
		return false

	var chunks: Array[SMF.SMFData] = []
	var reader := SMF.new()
	for path in paths:
		if path.is_empty():
			continue
		var probe := FileAccess.open(path, FileAccess.READ)
		if probe == null:
			push_warning("MidiFileInput: saved MIDI file missing or unreadable: %s" % path)
			continue
		probe.close()
		var parsed := reader.read_file(path)
		if parsed.error != OK or parsed.data == null:
			push_warning("MidiFileInput: could not parse MIDI file '%s' (err=%d)." % [path, parsed.error])
			continue
		chunks.append(parsed.data)

	if chunks.is_empty():
		playback_failed.emit(paths[0])
		return false

	if not play_recording(chunks):
		return false

	playback_started.emit(paths[0])
	return true


func play_planetoid(planetoid: Planetoid) -> bool:
	if planetoid == null or planetoid.saved_midi_paths.is_empty():
		return false
	return play_files(planetoid.saved_midi_paths)


func _on_player_finished() -> void:
	if not _pending_chunks.is_empty():
		_play_next_chunk()
	else:
		playback_finished.emit()


func _to_input_event(channel: int, smf_event: SMF.MIDIEvent) -> InputEventMIDI:
	var event := InputEventMIDI.new()
	event.channel = channel + 1

	match smf_event.type:
		SMF.MIDIEventType.note_on:
			var note := smf_event as SMF.MIDIEventNoteOn
			event.message = MIDI_MESSAGE_NOTE_ON
			event.pitch = note.note
			event.velocity = note.velocity

		SMF.MIDIEventType.note_off:
			var note := smf_event as SMF.MIDIEventNoteOff
			event.message = MIDI_MESSAGE_NOTE_OFF
			event.pitch = note.note
			event.velocity = note.velocity

		SMF.MIDIEventType.control_change:
			var cc := smf_event as SMF.MIDIEventControlChange
			event.message = MIDI_MESSAGE_CONTROL_CHANGE
			event.controller_number = cc.number
			event.controller_value = cc.value

		_:
			return null

	return event


func _on_recording_chunk_completed(
	_chunk_index: int,
	_chunk: SMF.SMFData
) -> void:
	if StateManager.state != StateManager.curr_state.Finished:
		return

	play_recording(midi_recorder.completed_chunks)


func _play_finished_if_idle() -> void:
	if not play_midi or midi_player == null:
		return
	if StateManager.state != StateManager.curr_state.Finished:
		return
	if midi_player.playing:
		return

	if midi_recorder != null and not midi_recorder.completed_chunks.is_empty():
		play_recording(midi_recorder.completed_chunks)
	elif planetoid_manager != null:
		var focus := planetoid_manager.get_focus_planetoid()
		if focus != null and not focus.saved_midi_paths.is_empty():
			play_files(focus.saved_midi_paths)


func play_recording(chunks: Array[SMF.SMFData]) -> bool:
	if midi_player == null or chunks.is_empty():
		return false

	_pending_chunks = chunks.duplicate()
	return _play_next_chunk()


func _play_next_chunk() -> bool:
	if _pending_chunks.is_empty():
		return false

	var chunk: SMF.SMFData = _pending_chunks.pop_front()
	midi_player.stop()
	midi_player.file = ""
	midi_player.smf_data = chunk
	midi_player.play()

	if not midi_player.playing:
		_pending_chunks.clear()
		playback_failed.emit("recorded MIDI")
		return false

	return true
