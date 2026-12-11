extends Node

const NOTE_NAMES: Array[String] = [
	"C", "C#", "D", "D#", "E", "F",
	"F#", "G", "G#", "A", "A#", "B",
]

const CONFIG_VERSION := 1

@onready var controller: MidiController = $MidiInputHub/MidiController
@onready var _mapping_rows_container: VBoxContainer = (
	$UI/Mapper/Layout/MappingScroll/MappingRows
)
@onready var _connected_label: Label = $UI/Controller/Layout/ConnectedLabel
@onready var _status_label: Label = $UI/Controller/Layout/StatusLabel
@onready var _key_status: Label = $UI/Controller/Layout/KeyStatusLabel
@onready var _import_dialog: FileDialog = $ImportDialog
@onready var _export_dialog: FileDialog = $ExportDialog

var _mapping_source_containers: Array[HFlowContainer] = []
var _capture_target_pitch := -1

var _pitch_targets := _identity_map()

func _ready() -> void:
	controller.raw_midi_event.connect(_on_raw_midi_event)
	controller.capture_note.connect(_on_capture_note)
	controller.mapping_changed.connect(_on_mapping_changed)

	_connected_label.text = "Connected MIDI inputs: %s" % str(
		OS.get_connected_midi_inputs()
	)

	_build_mapping_rows()
	_pitch_targets = controller.get_pitch_targets()
	_refresh_mapping_list()


# Mapping UI

func _build_mapping_rows() -> void:

	for target_pitch in range(128):
		var panel := PanelContainer.new()
		_mapping_rows_container.add_child(panel)

		var row := HBoxContainer.new()
		panel.add_child(row)

		var note_label := Label.new()
		note_label.text = "Note %s" % _note_name(target_pitch)
		note_label.custom_minimum_size.x = 90
		row.add_child(note_label)

		_style_note_row(panel, note_label, target_pitch)

		var mapped_sources := HFlowContainer.new()
		mapped_sources.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(mapped_sources)
		_mapping_source_containers.append(mapped_sources)

		var map_button := Button.new()
		map_button.text = "Map"
		map_button.pressed.connect(_start_key_capture.bind(target_pitch))
		row.add_child(map_button)

		var reset_button := Button.new()
		reset_button.text = "X"
		reset_button.pressed.connect(_reset_row_mapping.bind(target_pitch))
		row.add_child(reset_button)


func _refresh_mapping_list() -> void:
	if _mapping_source_containers.size() != 128:
		return

	var targets := _pitch_targets

	for target_pitch in range(128):
		var container := _mapping_source_containers[target_pitch]

		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()

		var sources := _sources_for_target(targets, target_pitch)

		if sources.is_empty():
			var empty_label := Label.new()
			empty_label.text = "--"
			container.add_child(empty_label)
			continue

		for source_pitch in sources:
			var reset_button := Button.new()
			reset_button.text = "%s (%d)" % [
				_note_name(source_pitch),
				source_pitch,
			]
			reset_button.tooltip_text = "Reset this input to its default note"
			reset_button.pressed.connect(
				_reset_source_mapping.bind(source_pitch)
			)
			container.add_child(reset_button)

			# var remove_button := Button.new()
			# remove_button.text = "x"
			# remove_button.tooltip_text = "Disable this MIDI input"
			# remove_button.pressed.connect(
			# 	_unmap_source_mapping.bind(source_pitch)
			# )
			# container.add_child(remove_button)

func _reset_source_mapping(source_pitch: int) -> void:
	_pitch_targets[source_pitch] = source_pitch
	_refresh_mapping_list()

func _sources_for_target(
	targets: PackedInt32Array,
	target_pitch: int
) -> PackedInt32Array:
	var sources := PackedInt32Array()

	for source_pitch in range(128):
		if targets[source_pitch] == target_pitch:
			sources.append(source_pitch)

	return sources


# Key capture

func _start_key_capture(target_pitch: int) -> void:
	_capture_target_pitch = target_pitch
	controller.begin_capture()
	_status_label.text = (
		"Press a MIDI key to map it to %s."
		% _note_name(target_pitch)
	)


func _on_capture_note(event: InputEventMIDI) -> void:
	if _capture_target_pitch < 0:
		return

	var source_pitch := event.pitch
	var target_pitch := _capture_target_pitch
	_pitch_targets[source_pitch] = target_pitch

	controller.end_capture()
	_capture_target_pitch = -1
	_refresh_mapping_list()

	_status_label.text = "Mapped %s (%d) to %s (%d)." % [
		_note_name(source_pitch),
		source_pitch,
		_note_name(target_pitch),
		target_pitch,
	]


func _cancel_capture() -> void:
	controller.end_capture()
	_capture_target_pitch = -1


# Mapping edits


func _reset_row_mapping(target_pitch: int) -> void:
	for source_pitch in range(128):
		if _pitch_targets[source_pitch] == target_pitch:
			_pitch_targets[source_pitch] = source_pitch

	_cancel_capture()
	_refresh_mapping_list()


func _on_reset_map_button_pressed() -> void:
	_pitch_targets = _identity_map()
	_cancel_capture()
	_refresh_mapping_list()

func _style_note_row(
	panel: PanelContainer,
	note_label: Label,
	pitch: int
) -> void:
	var is_black_key := pitch % 12 in [1, 3, 6, 8, 10]

	var style := StyleBoxFlat.new()
	style.bg_color = (
		Color(0.16, 0.17, 0.20)
		if is_black_key
		else Color(0.92, 0.91, 0.87)
	)
	style.set_content_margin_all(4.0)
	panel.add_theme_stylebox_override("panel", style)

	note_label.add_theme_color_override(
		"font_color",
		Color.WHITE if is_black_key else Color(0.12, 0.12, 0.14)
	)

func _on_mapping_changed(_targets: PackedInt32Array) -> void:
	_refresh_mapping_list()


# MIDI status display

func _on_raw_midi_event(event: InputEventMIDI) -> void:
	_key_status.text = "Received: \n %s" % str(event).split(":", true, 1)[1]


# Import and export

func _open_import_dialog() -> void:
	_import_dialog.popup_centered(Vector2i(900, 600))


func _open_export_dialog() -> void:
	_export_dialog.current_file = "midi_mapping.json"
	_export_dialog.popup_centered(Vector2i(900, 600))


func _import_mapping_file(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_status_label.text = "Could not import that MIDI mapping JSON."
		return

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or parsed.get("version") != CONFIG_VERSION:
		_status_label.text = "Could not import that MIDI mapping JSON."
		return

	var raw_targets: Variant = parsed.get("pitch_targets")
	if not raw_targets is Array or raw_targets.size() != 128:
		_status_label.text = "Could not import that MIDI mapping JSON."
		return

	var imported := PackedInt32Array()
	imported.resize(128)

	for source_pitch in range(128):
		var value: Variant = raw_targets[source_pitch]
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			_status_label.text = "Could not import that MIDI mapping JSON."
			return

		var target_pitch := int(value)
		if target_pitch < -1 or target_pitch > 127:
			_status_label.text = "Could not import that MIDI mapping JSON."
			return

		imported[source_pitch] = target_pitch

	_pitch_targets = imported
	_cancel_capture()
	_refresh_mapping_list()
	_status_label.text = "Imported mapping from %s." % path


func _export_mapping_file(path: String) -> void:
	var destination := path
	if not destination.to_lower().ends_with(".json"):
		destination += ".json"

	var document := {
		"version": CONFIG_VERSION,
		"pitch_targets": Array(_pitch_targets),
	}
	var file := FileAccess.open(destination, FileAccess.WRITE)
	if file == null:
		_status_label.text = "Could not export that MIDI mapping JSON."
		return

	file.store_string(JSON.stringify(document, "\t"))
	_status_label.text = "Exported mapping to %s." % destination


# Helpers

func _note_name(pitch: int) -> String:
	if pitch < 0 or pitch > 127:
		return "Disabled"

	var octave := floori(float(pitch) / 12.0) - 1
	return "%s%d" % [NOTE_NAMES[pitch % 12], octave]

func _identity_map() -> PackedInt32Array:
	var targets := PackedInt32Array()
	targets.resize(128)

	for pitch in range(128):
		targets[pitch] = pitch

	return targets
