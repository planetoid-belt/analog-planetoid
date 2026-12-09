@icon("res://midi_input/src/controller.svg")

extends Node
## MIDI Controller
##
## MIDI controller controls sound mapping for a singular physical controller
class_name MidiController

signal raw_midi_event(event: InputEventMIDI)
signal mapped_midi_event(event: InputEventMIDI)
signal capture_note(event: InputEventMIDI)
signal mapping_changed(targets: PackedInt32Array)
signal normalized_note_event(pitch: float, velocity: int, note_down: bool, note_id: StringName)

const CONFIG_VERSION := 1

## Remaps the keyboard
## Leave empty to accept events from any MIDI input.
@export var midi_input_name: String = ""

var _device_id := -1
var _input_name_resolved := true

## Leave empty to use the identity map.
@export_file("*.json") var mapping_path: String = ""

@export_subgroup("Normalized Note Output")
## Lowest mapped MIDI note normalized to pitch 0.0.
@export_range(0, 127, 1) var normalized_pitch_low: int = 0
## Highest mapped MIDI note normalized to pitch 1.0.
@export_range(0, 127, 1) var normalized_pitch_high: int = 127

@export_subgroup("Debug")
## Disable this in the mapper scene to prevent learned keys from playing.
@export var play_sound := true
@export var emit_raw := false
@export var print_midi := false

@export_category("Node connections")
## Node path to input hub, is shared if multiple controllers
@export_node_path("Node") var input_hub_path: NodePath

## Node path to the shared MidiPlayer that owns the SoundFont for this scene.
@export_node_path("MidiPlayer") var midi_player_path: NodePath

@export_subgroup("Soundfont selections")

## MIDI channel to send mapped events to (0-15). Give each instrument controller
## a separate channel when they share one MidiPlayer.
@export_range(0, 15, 1) var output_channel: int = 0

## SoundFont preset program (0-127) selected for this controller's channel.
@export_range(0, 127, 1) var preset_number: int = 0

## SoundFont bank selected for this controller's channel (0-16383).
@export_range(0, 16383, 1) var bank_number: int = 0


@onready var midi_player: MidiPlayer = get_node_or_null(midi_player_path) as MidiPlayer

var _input_hub: MidiInputHub
var _has_pitch_mapping := false
var _pitch_targets := _identity_map()
var _capture_mode := false

# Source note key -> target pitches queued at note-on. This preserves the
# note-on mapping until matching note-off events arrive.
var _active_note_targets: Dictionary = {}


func _ready() -> void:
	if not mapping_path.is_empty():
		if load_mapping(mapping_path):
			_has_pitch_mapping = true
		else:
			push_warning(
				"Could not load MIDI mapping '%s'; using identity map."
				% mapping_path
			)

	_input_hub = get_node_or_null(input_hub_path) as MidiInputHub
	if _input_hub == null:
		push_error(
			"MidiController needs input_hub_path set to a MidiInputHub node."
		)
		return

	if not _input_hub.midi_event.is_connected(_on_midi_event):
		_input_hub.midi_event.connect(_on_midi_event)
	if not _input_hub.release_active_notes.is_connected(_release_active_notes):
		_input_hub.release_active_notes.connect(_release_active_notes)

	if not midi_input_name.is_empty():
		_device_id = _input_hub._connected_midi_inputs.find(midi_input_name)
		_input_name_resolved = _device_id >= 0
		print(_input_name_resolved)
		if not _input_name_resolved:
			push_warning(
				"MIDI input '%s' is not connected; this controller will ignore MIDI events."
				% midi_input_name
			)

	_configure_output_channel()

	if play_sound:
		if midi_player == null:
			push_warning(
				"Sound playback is enabled, but midi_player_path does not point "
				+ "to a shared MidiPlayer."
			)
		elif midi_player.bank == null:
			push_warning("The shared MidiPlayer has no loaded SoundFont.")


func _exit_tree() -> void:
	if is_instance_valid(_input_hub):
		if _input_hub.midi_event.is_connected(_on_midi_event):
			_input_hub.midi_event.disconnect(_on_midi_event)
		if _input_hub.release_active_notes.is_connected(_release_active_notes):
			_input_hub.release_active_notes.disconnect(_release_active_notes)


# Mapping API

func get_pitch_targets() -> PackedInt32Array:
	return _pitch_targets.duplicate()


func set_pitch_targets(targets: PackedInt32Array) -> bool:
	if targets.size() != 128:
		push_warning("A MIDI mapping must contain exactly 128 values.")
		return false

	for target in targets:
		if target < -1 or target > 127:
			push_warning("MIDI mapping values must be between -1 and 127.")
			return false

	_pitch_targets = targets.duplicate()
	mapping_changed.emit(get_pitch_targets())
	return true

func reset_mapping() -> void:
	_pitch_targets = _identity_map()
	mapping_changed.emit(get_pitch_targets())


func set_pitch_mapping(source_pitch: int, target_pitch: int) -> bool:
	if source_pitch < 0 or source_pitch > 127:
		push_warning("Source MIDI pitch must be between 0 and 127.")
		return false
	if target_pitch < -1 or target_pitch > 127:
		push_warning("Target MIDI pitch must be between -1 and 127.")
		return false

	_pitch_targets[source_pitch] = target_pitch
	mapping_changed.emit(get_pitch_targets())
	return true


# Capture API

func begin_capture() -> void:
	_capture_mode = true


func end_capture() -> void:
	_capture_mode = false


# Mapping file API

func load_mapping(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return false
	if parsed.get("version", null) != CONFIG_VERSION:
		return false

	var raw_targets: Variant = parsed.get("pitch_targets", null)
	if not raw_targets is Array:
		return false
	if raw_targets.size() != 128:
		return false

	var loaded_targets := PackedInt32Array()
	loaded_targets.resize(128)

	for pitch in range(128):
		var value: Variant = raw_targets[pitch]
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return false

		var target := int(value)
		if target < -1 or target > 127:
			return false

		loaded_targets[pitch] = target

	_pitch_targets = loaded_targets
	mapping_changed.emit(get_pitch_targets())
	return true


func save_mapping(path: String = "") -> bool:
	var destination := path
	if destination.is_empty():
		destination = mapping_path
	if destination.is_empty():
		return false

	var document := {
		"version": CONFIG_VERSION,
		"pitch_targets": Array(_pitch_targets),
	}

	var file := FileAccess.open(destination, FileAccess.WRITE)
	if file == null:
		push_error("Could not write MIDI mapping: %s" % destination)
		return false

	file.store_string(JSON.stringify(document, "\t"))
	return true

# MIDI input pipeline

func _on_midi_event(event: InputEventMIDI) -> void:
	if not _input_name_resolved:
		return
	if _device_id != -1 and event.device != _device_id:
		return

	_process_controller_event(event, emit_raw)


func receive_replay_event(event: InputEventMIDI) -> void:
	_process_controller_event(event, false)


func _process_controller_event(event: InputEventMIDI, emit_raw: bool) -> void:
	if print_midi:
		_debug_print_event("source", event)

	if emit_raw:
		raw_midi_event.emit(event)

	if _capture_mode:
		if emit_raw and _is_note_on(event):
			capture_note.emit(event)
		return

	if _is_note_on(event):
		_forward_note_event(event, true)
	elif _is_note_off(event):
		_forward_note_event(event, false)
	else:
		_forward_mapped_event(event)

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

	var note_id := StringName(
		"midi:%d:%d:%d:%d"
		% [get_instance_id(), event.device, event.channel, event.pitch]
	)

	var normalized_velocity := clampi(event.velocity, 0, 127)

	if print_midi:
		print(
			"[%s] normalized pseudo MIDI event: %s"
			% [
				midi_input_name if not midi_input_name.is_empty() else "Any MIDI input",
				{
					"type": "normalized_note",
					"pitch": normalized_pitch,
					"velocity": normalized_velocity,
					"note_down": note_down,
					"note_id": note_id,
				},
			]
		)

	normalized_note_event.emit(
		normalized_pitch,
		normalized_velocity,
		note_down,
		note_id
	)

func _forward_note_event(source_event: InputEventMIDI, note_down: bool) -> void:
	var note_key := _make_note_key(source_event)
	var target_pitch := source_event.pitch

	if note_down:
		if _has_pitch_mapping:
			target_pitch = _pitch_targets[source_event.pitch]
			if target_pitch < 0:
				return

		if not _active_note_targets.has(note_key):
			_active_note_targets[note_key] = []

		var queued_targets: Array = _active_note_targets[note_key]
		queued_targets.append(target_pitch)
	else:
		if not _active_note_targets.has(note_key):
			return

		var queued_targets: Array = _active_note_targets[note_key]
		target_pitch = int(queued_targets.pop_front())

		if queued_targets.is_empty():
			_active_note_targets.erase(note_key)

	var output_event := _forward_mapped_event(source_event, target_pitch, not note_down)
	
	if output_event == null:
		return

	_emit_normalized_note(output_event, note_down, source_event)


func _forward_mapped_event(source_event: InputEventMIDI, target_pitch: int = -1, force_note_off: bool = false) -> InputEventMIDI:
	var output_event := source_event.duplicate() as InputEventMIDI

	if target_pitch >= 0:
		output_event.pitch = target_pitch

	output_event.channel = output_channel

	if force_note_off:
		output_event.message = MIDI_MESSAGE_NOTE_OFF

	if output_event.message == MIDI_MESSAGE_PROGRAM_CHANGE:
		return null
	if (
		output_event.message == MIDI_MESSAGE_CONTROL_CHANGE
		and output_event.controller_number in [0, 32]
	):
		return null

	if print_midi and _has_pitch_mapping:
		_debug_print_event("mapped", output_event)

	mapped_midi_event.emit(output_event)

	if play_sound and midi_player != null:
		midi_player.receive_raw_midi_message(output_event)

	return output_event


func _configure_output_channel() -> void:
	if midi_player == null:
		return
	if output_channel < 0 or output_channel >= midi_player.channel_status.size():
		push_warning("Output MIDI channel must be between 0 and 15.")
		return

	var channel_status = midi_player.channel_status[output_channel]
	channel_status.program = preset_number
	channel_status.bank = bank_number

func _release_active_notes() -> void:
	for note_key in _active_note_targets.keys():
		var parts := str(note_key).split(":")
		if parts.size() != 3:
			continue

		var source_event := InputEventMIDI.new()
		source_event.device = int(parts[0])
		source_event.channel = int(parts[1])
		source_event.pitch = int(parts[2])
		source_event.message = MIDI_MESSAGE_NOTE_OFF
		source_event.velocity = 0

		var queued_targets: Array = _active_note_targets[note_key].duplicate()
		for _i in range(queued_targets.size()):
			_forward_note_event(source_event, false)

# Helpers

func _is_note_on(event: InputEventMIDI) -> bool:
	return event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0


func _is_note_off(event: InputEventMIDI) -> bool:
	return (
		event.message == MIDI_MESSAGE_NOTE_OFF
		or (
			event.message == MIDI_MESSAGE_NOTE_ON
			and event.velocity == 0
		)
	)

func _debug_print_event(label: String, event: InputEventMIDI) -> void:
	var source_name := (
		midi_input_name if not midi_input_name.is_empty() else "Any MIDI input"
	)
	print("[%s] %s MIDI event: %s" % [source_name, label, event])

func _make_note_key(event: InputEventMIDI) -> String:
	return "%d:%d:%d" % [event.device, event.channel, event.pitch]


func _identity_map() -> PackedInt32Array:
	var targets := PackedInt32Array()
	targets.resize(128)

	for pitch in range(128):
		targets[pitch] = pitch

	return targets
