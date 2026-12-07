@icon("res://midi_input/src/led.svg")

extends Node
class_name LaunchpadLedBridge

@export_node_path("MidiController") var midi_controller_path: NodePath
@export var host := "127.0.0.1"
@export_range(1, 65535, 1) var port := 8765
@export_range(0.1, 10.0, 0.1) var reconnect_delay := 1.0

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

	if not _controller.raw_midi_event.is_connected(_on_raw_midi_event):
		_controller.raw_midi_event.connect(_on_raw_midi_event)

	_connect_to_python()


func _process(delta: float) -> void:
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
		_peer.disconnect_from_host()
		_peer = null
