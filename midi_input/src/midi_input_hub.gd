@icon("res://midi_input/src/hub.svg")

extends Node
## MIDI Input hub
##
## Reads all MIDI input controllers and serializes them accordingly. Receives MIDI inputs and propagates them down to respective controller children
class_name MidiInputHub

signal midi_event(event: InputEventMIDI)
signal release_active_notes

var _was_in_create := false

var _midi_inputs_open := false
var _connected_midi_inputs := []

func _ready() -> void:
	_was_in_create = StateManager.state == StateManager.curr_state.Create
	StateManager.change_state.connect(_on_state_changed)


func _enter_tree() -> void:
	if _midi_inputs_open:
		return

	OS.open_midi_inputs()
	_midi_inputs_open = true
	_connected_midi_inputs = OS.get_connected_midi_inputs()
	print("Connected MIDI inputs: ", _connected_midi_inputs)


func _input(event: InputEvent) -> void:
	if not event is InputEventMIDI:
		return

	var midi_input_event := event as InputEventMIDI
	if midi_input_event.message == 248:
		return
	if StateManager.state != StateManager.curr_state.Create and StateManager.state != StateManager.curr_state.Attract:
		return

	midi_event.emit(midi_input_event)


func _on_state_changed(new_state: int) -> void:
	# what does this do?
	var entering_create := new_state == StateManager.curr_state.Create
	if _was_in_create and not entering_create:
		release_active_notes.emit()
	_was_in_create = entering_create

func _exit_tree() -> void:
	if _midi_inputs_open:
		OS.close_midi_inputs()
		_midi_inputs_open = false
