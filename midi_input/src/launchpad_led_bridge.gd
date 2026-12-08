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


func _ready() -> void:
	_controller = get_node_or_null(midi_controller_path) as MidiController
	if _controller == null:
		push_error("LaunchpadLedBridge needs midi_controller_path set.")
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
	var pressed := (
		event.message == MIDI_MESSAGE_NOTE_ON
		and event.velocity > 0
	)
	var released := (
		event.message == MIDI_MESSAGE_NOTE_OFF
		or (
			event.message == MIDI_MESSAGE_NOTE_ON
			and event.velocity == 0
		)
	)

	if not pressed and not released:
		return

	_queue_json_line({
		"pitch": event.pitch,
		"channel": event.channel,
		"pressed": pressed,
	})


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
