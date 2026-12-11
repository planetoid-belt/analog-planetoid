extends Node
## GamepadController
##
## GamepadController is not very smart
class_name GamepadController

signal raw_controller_event(event: InputEvent)
signal mapped_midi_event(event: InputEventMIDI)
signal normalized_note_event(pitch: float, velocity: int, note_down: bool, note_id: StringName)


## Leave empty to accept events from any MIDI input.
@export var midi_input_name: String = "guitar"

var key_inputs = ["guitar_green", "guitar_red", "guitar_yellow", "guitar_blue", "guitar_orange"]
var key_to_pitch: Dictionary = {
	"guitar_green":  12,
	"guitar_red":    24,
	"guitar_yellow": 36,
	"guitar_blue":   48,
	"guitar_orange": 60,
} 

var normalized_pitch_low := 12

var normalized_pitch_high := 60

## Node path to the shared MidiPlayer that owns the SoundFont for this scene.
@export_node_path("MidiPlayer") var midi_player_path: NodePath

## MIDI channel to send mapped events to (0-15). Give each instrument controller
## a separate channel when they share one MidiPlayer.
@export_range(0, 15, 1) var output_channel: int = 0

## SoundFont preset program (0-127) selected for this controller's channel.
@export_range(0, 127, 1) var preset_number: int = 0

## SoundFont bank selected for this controller's channel (0-16383).
@export_range(0, 16383, 1) var bank_number: int = 0

## Disable this in the mapper scene to prevent learned keys from playing.
@export var play_sound := true
@export var print_midi := false

@onready var midi_player: MidiPlayer = get_node_or_null(midi_player_path) as MidiPlayer

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_configure_output_channel()

	if play_sound:
		if midi_player == null:
			push_warning(
				"Sound playback is enabled, but midi_player_path does not point "
				+ "to a shared MidiPlayer."
			)
		elif midi_player.bank == null:
			push_warning("The shared MidiPlayer has no loaded SoundFont.")

func _configure_output_channel() -> void:
	if midi_player == null:
		return
	if output_channel < 0 or output_channel >= midi_player.channel_status.size():
		push_warning("Output MIDI channel must be between 0 and 15.")
		return

	var channel_status = midi_player.channel_status[output_channel]
	channel_status.program = preset_number
	channel_status.bank = bank_number

func _input(event: InputEvent) -> void:
	if event.is_action("guitar_strum"):
		raw_controller_event.emit(event)
	
		if event.is_pressed():
			_strum_notes_on()
			return

		if event.is_released():
			_strum_notes_off()
			return
	
	if 	Input.is_action_pressed("guitar_strum"):
		for key in key_inputs:
			if event.is_action_released(key):
				_forward_note(key, false)
				return

func _strum_notes_on() -> void:
	for key in key_inputs:
		if Input.is_action_pressed(key):
			_forward_note(key, true)

func _strum_notes_off() -> void:
	for key in key_inputs:
		_forward_note(key, false)

func _forward_note(key: String, on: bool) -> void:
	var target_pitch: int = key_to_pitch[key]
	var event: InputEventMIDI = InputEventMIDI.new()
	event.channel = output_channel
	event.pitch = target_pitch
	event.velocity = 127
	event.message = MIDI_MESSAGE_NOTE_OFF
	if on:
		event.message = MIDI_MESSAGE_NOTE_ON
	
	if print_midi:
		var source_name := midi_input_name
		if source_name.is_empty():
			source_name = "Any MIDI input"
		print("[%s] %s" % [source_name, event])

	# -1 disables this source pitch.
	if target_pitch < 0:
		return
	_forward_mapped_event(event)
	_emit_normalized_note(event, on, event)
	
func _forward_mapped_event(event: InputEventMIDI) -> void:
	var output_event := event.duplicate() as InputEventMIDI
	output_event.channel = output_channel

	# The controller's inspector settings own the shared channel's instrument.
	# Ignore incoming program and bank changes so one physical controller cannot
	# change another controller's instrument or replace its configured preset.
	if output_event.message == MIDI_MESSAGE_PROGRAM_CHANGE:
		return
	if (
		output_event.message == MIDI_MESSAGE_CONTROL_CHANGE
		and output_event.controller_number in [0, 32]
	):
		return

	mapped_midi_event.emit(output_event)

	if play_sound and midi_player != null:
		midi_player.receive_raw_midi_message(output_event)

func _emit_normalized_note(mapped_event: InputEventMIDI, note_down: bool, event: InputEventMIDI) -> void:
	var pitch_span := normalized_pitch_high - normalized_pitch_low
	if pitch_span <= 0:
		push_warning(
            "normalized_pitch_high must be greater than normalized_pitch_low "
			+ "on %s." % name
		)
		return

	var normalized_pitch := clampf(
		float(mapped_event.pitch - normalized_pitch_low) / float(pitch_span),
		0.0,
		1.0
	)
	var note_id := StringName("gamepad:%d:%d" % [get_instance_id(), event.pitch])

	normalized_note_event.emit(
		normalized_pitch,
		clampi(event.velocity, 0, 127),
		note_down,
		note_id
	)
