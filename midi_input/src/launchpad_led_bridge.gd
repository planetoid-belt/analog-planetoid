@icon("res://midi_input/src/led.svg")

extends Node
class_name LaunchpadLedBridge

@export_category("Python")
@export_file("*.py") var python_script_path := "res://tools/launchpad_led_bridge.py"
@export var python_executable := "py.exe"
@export var python_args: PackedStringArray = ["-3.10"]

@export_category("Launchpad MIDI output")
@export var midi_output_port_name := "Launchpad MK2"
@export_range(1, 16, 1) var midi_output_channel := 1
@export_range(1, 127, 1) var led_on_velocity := 21

@export_node_path("MidiController") var midi_controller_path: NodePath
@export var host := "127.0.0.1"
@export_range(1, 65535, 1) var port := 8765
@export_range(0.1, 10.0, 0.1) var reconnect_delay := 1.0

var _python_pid: int = -1
var _python_retry_in := 0.0

const MAX_QUEUED_LINES := 128

var _controller: MidiController
var _peer: StreamPeerTCP
var _retry_in := 0.0
var _pending_lines: Array[PackedByteArray] = []
var _was_connected := false

const PRESSED_WHITE_VELOCITY := 3

var _pressed_pitches: Dictionary = {}
var _last_water_lit_count := -1

# C4 major [0] - bottom lowest color 48
# C5 major [1] - 60
# Temperature column [2] : Coldest blue 69, 38 to warmest red 72
# Waterlevel column (spans two columns) [3:4]: Column "mirrors" the water level (e.g. water level of 0.5 bottom 4 pads are blue top 4 are off), lit pads have gradient of bottom deepest blue 45 to light shallowest blue 36
# Humidity column [5] : Dryest yellow / brown / orange 126, to most humid green 25
# C5 major [6] - 60
# C4 major [7] - bottom lowest color 48

var _helper: LaunchpadHelper


func _ready() -> void:
	_controller = get_node_or_null(midi_controller_path) as MidiController
	if _controller == null:
		push_error("LaunchpadLedBridge needs midi_controller_path set.")
		set_process(false)
		return
	
	_helper = _controller.get_node_or_null("LaunchpadHelper") as LaunchpadHelper
	if _helper == null:
		push_error("LaunchpadLedBridge needs a LaunchpadHelper child.")
		set_process(false)
		return
	
	_start_python_bridge()
	
	if not _controller.raw_midi_event.is_connected(_on_raw_midi_event):
		_controller.raw_midi_event.connect(_on_raw_midi_event)

	_connect_to_python()


func _process(delta: float) -> void:
	if _python_pid > 0 and not OS.is_process_running(_python_pid):
		_python_pid = -1
		_python_retry_in = reconnect_delay
	elif _python_pid <= 0:
		_python_retry_in -= delta
		if _python_retry_in <= 0.0:
			_start_python_bridge()

	if _peer == null:
		_retry_in -= delta
		if _retry_in <= 0.0:
			_connect_to_python()
		return

	var poll_error: Error = _peer.poll()
	var status := _peer.get_status()

	if poll_error != OK \
	or status == StreamPeerTCP.STATUS_ERROR \
	or status == StreamPeerTCP.STATUS_NONE:
		_drop_connection()
		return

	if status == StreamPeerTCP.STATUS_CONNECTED:
		if not _was_connected:
			print("Connected to the Python Launchpad LED bridge.")
			_was_connected = true
			_queue_initial_layout()

		_refresh_water_layout_if_needed()
		_flush_pending_lines()

func _start_python_bridge() -> void:
	var script_path := ProjectSettings.globalize_path(python_script_path)
	var args: PackedStringArray = python_args.duplicate()
	args.append(script_path)
	args.append_array([
		"--port", midi_output_port_name,
		"--channel", str(midi_output_channel),
		"--on-velocity", str(led_on_velocity),
	])

	_python_pid = OS.create_process(python_executable, args)
	if _python_pid <= 0:
		push_error(
			"Could not start Python bridge with '%s'."
			% python_executable
		)
		_python_retry_in = reconnect_delay

func _on_raw_midi_event(event: InputEventMIDI) -> void:
	var pressed := event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0
	var released := (
		event.message == MIDI_MESSAGE_NOTE_OFF
		or (event.message == MIDI_MESSAGE_NOTE_ON and event.velocity == 0)
	)

	if not pressed and not released:
		return

	var cell := _helper.pad_cell_from_pitch(event.pitch)
	if cell.x < 0:
		return

	if pressed:
		_pressed_pitches[event.pitch] = true
	else:
		_pressed_pitches.erase(event.pitch)

	var velocity := PRESSED_WHITE_VELOCITY if pressed else _helper.velocity_for_cell(cell)
	_queue_json_line({
		"pitch": event.pitch,
		"velocity": velocity,
	})


func _queue_initial_layout() -> void:
	for row in range(1, 9):
		for column in range(1, 9):
			var pitch := row * 10 + column
			var velocity := _led_velocity_for_pitch(pitch)
			_queue_json_line({
				"pitch": pitch,
				"velocity": velocity,
			})
	_last_water_lit_count = _current_water_lit_count()

func _refresh_water_layout_if_needed() -> void:
	var water_level := 0.5
	if is_instance_valid(_helper.climate_controller):
		water_level = _helper.climate_controller.water_level

	var lit_count := roundi(clampf(water_level, 0.0, 1.0) * 8.0)
	if lit_count == _last_water_lit_count:
		return

	_last_water_lit_count = lit_count

	for row in range(8):
		for column in range(3, 5):
			var pitch := (row + 1) * 10 + column + 1
			if _pressed_pitches.has(pitch):
				continue

			var cell := Vector2i(column, row)
			_queue_json_line({
				"pitch": pitch,
				"velocity": _helper.velocity_for_cell(cell, water_level),
			})


func _current_water_lit_count() -> int:
	var water_level := 0.5
	if is_instance_valid(_helper.climate_controller):
		water_level = _helper.climate_controller.water_level
	return roundi(clampf(water_level, 0.0, 1.0) * 8.0)


func _led_velocity_for_pitch(pitch: int, pressed: bool = false) -> int:
	var cell := _helper.pad_cell_from_pitch(pitch)
	if cell.x < 0:
		return 0

	return _helper.velocity_for_cell(cell)


func _queue_json_line(message: Dictionary) -> void:
	var line := (JSON.stringify(message) + "\n").to_utf8_buffer()
	_pending_lines.append(line)

	if _pending_lines.size() > MAX_QUEUED_LINES:
		_pending_lines.pop_front()


func _flush_pending_lines() -> void:
	while not _pending_lines.is_empty():
		var send_error: Error = _peer.put_data(_pending_lines[0])
		if send_error != OK:
			push_warning("Could not send a pad event to the Python bridge.")
			_drop_connection()
			return

		_pending_lines.pop_front()


func _connect_to_python() -> void:
	_peer = StreamPeerTCP.new()
	var connect_error: Error = _peer.connect_to_host(host, port)

	if connect_error != OK:
		_peer = null
		_retry_in = reconnect_delay
		return


func _drop_connection() -> void:
	if _peer != null:
		_peer.disconnect_from_host()

	_peer = null
	_was_connected = false
	_retry_in = reconnect_delay


func _exit_tree() -> void:
	if (
		is_instance_valid(_controller)
		and _controller.raw_midi_event.is_connected(_on_raw_midi_event)
	):
		_controller.raw_midi_event.disconnect(_on_raw_midi_event)

	if _peer != null:
		if _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			var shutdown := {"command": "shutdown"}
			_peer.put_data((JSON.stringify(shutdown) + "\n").to_utf8_buffer())
		_peer.disconnect_from_host()
		_peer = null
