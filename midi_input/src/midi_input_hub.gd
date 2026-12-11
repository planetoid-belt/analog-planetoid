@icon("res://midi_input/src/hub.svg")

extends Node
## MIDI Input hub
##
## Reads all MIDI input controllers and serializes them accordingly. Receives MIDI inputs and propagates them down to respective controller children
class_name MidiInputHub


signal midi_event(event: InputEventMIDI)
signal release_active_notes

@export var accept_midi_in_all_states := false

var _previous_state: StateManager.curr_state = StateManager.curr_state.Galaxy

var _midi_inputs_open := false
var _connected_midi_inputs := []

func _ready() -> void:
	_previous_state = StateManager.state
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

	if not accept_midi_in_all_states:
		var state_accepts_midi: bool = (
			StateManager.is_pass_state(StateManager.state)
			or StateManager.state == StateManager.curr_state.Attract
		)
		if not state_accepts_midi:
			return

	var midi_input_event := event as InputEventMIDI
	if midi_input_event.message == 248:
		return

	#print(midi_input_event)
	midi_event.emit(midi_input_event)


func _on_state_changed(new_state: int) -> void:
	var next_state := new_state as StateManager.curr_state
	var leaving_attract := (
		_previous_state == StateManager.curr_state.Attract
		and next_state != StateManager.curr_state.Attract
	)
	var leaving_pass := (
		StateManager.is_pass_state(_previous_state)
		and not StateManager.is_pass_state(next_state)
	)
	if leaving_attract or leaving_pass:
		release_active_notes.emit()
	_previous_state = next_state

func _exit_tree() -> void:
	if _midi_inputs_open:
		OS.close_midi_inputs()
		_midi_inputs_open = false
