@icon("res://midi_input/src/player.svg")

extends Node
class_name MidiFileInput

signal playback_started(path: String)
signal playback_finished
signal playback_failed(path: String)

@export var play_midi := true
@export_file("*.mid") var midi_file_path := ""
@export_node_path("MidiPlayer") var midi_player_path: NodePath
@export_node_path("MidiController") var midi_controller_path: NodePath

var _player: MidiPlayer
var _controller: MidiController


func _ready() -> void:
	if not play_midi:
		return
	_player = get_node_or_null(midi_player_path) as MidiPlayer
	_controller = get_node_or_null(midi_controller_path) as MidiController

	if _player == null or _controller == null:
		push_error("MidiFileInput needs valid player and controller paths.")
		return

	_player.midi_event.connect(_on_player_midi_event)
	_player.finished.connect(_on_player_finished)
	StateManager.change_state.connect(_on_state_changed)

	# Handle the case where the game starts in Finished.
	if StateManager.state == StateManager.curr_state.Finished:
		play_file(midi_file_path)


func _on_state_changed(new_state: int) -> void:
	if new_state == StateManager.curr_state.Finished:
		play_file(midi_file_path)
	else:
		_player.stop()


func play_file(path: String) -> bool:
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

	_player.stop()
	_player.file = path
	_player.smf_data = null
	_player.play()

	if not _player.playing:
		playback_failed.emit(path)
		return false

	playback_started.emit(path)
	return true


func _on_player_midi_event(channel: int, smf_event: SMF.MIDIEvent) -> void:
	var event := _to_input_event(channel, smf_event)
	if event != null:
		_controller.receive_replay_event(event)


func _on_player_finished() -> void:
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
