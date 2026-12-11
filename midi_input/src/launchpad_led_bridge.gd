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
var _server: TCPServer
var _python_log_path := ""
var _python_log_pos: int = 0
var _last_peer_status: int = -1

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

	_python_log_path = ProjectSettings.globalize_path("user://launchpad_led_bridge.log")
	print(
		"[LaunchpadLedBridge] Ready. controller=%s helper=%s log=%s"
		% [_controller.name, _helper.name, _python_log_path]
	)
	
	if not _controller.raw_midi_event.is_connected(_on_raw_midi_event):
		_controller.raw_midi_event.connect(_on_raw_midi_event)

	if _start_server():
		_start_python_bridge()


func _process(delta: float) -> void:
	_poll_python_log()

	if _server == null or not _server.is_listening():
		_retry_in -= delta
		if _retry_in <= 0.0 and _start_server():
			_start_python_bridge()
		return

	if _python_pid > 0 and not OS.is_process_running(_python_pid):
		push_warning(
			"[LaunchpadLedBridge] Python process %d exited; restarting in %.1fs."
			% [_python_pid, reconnect_delay]
		)
		_python_pid = -1
		_python_retry_in = reconnect_delay
	elif _python_pid <= 0:
		_python_retry_in -= delta
		if _python_retry_in <= 0.0:
			_start_python_bridge()

	if _peer != null:
		var poll_error: Error = _peer.poll()
		var peer_status := _peer.get_status()
		if peer_status != _last_peer_status:
			print(
				"[LaunchpadLedBridge] Peer status changed: %d -> %d (poll_error=%d)"
				% [_last_peer_status, peer_status, poll_error]
			)
			_last_peer_status = peer_status

		if poll_error != OK \
		or peer_status == StreamPeerTCP.STATUS_ERROR \
		or peer_status == StreamPeerTCP.STATUS_NONE:
			_drop_connection()

	if _peer == null and _server.is_connection_available():
		_peer = _server.take_connection()
		_was_connected = false
		_last_peer_status = -1
		print("[LaunchpadLedBridge] Accepted incoming TCP connection from Python.")
		if _peer != null:
			_peer.poll()
			_last_peer_status = _peer.get_status()
			print("[LaunchpadLedBridge] Initial accepted peer status: %d" % _last_peer_status)

	if _peer == null:
		return

	var status := _peer.get_status()
	if status == StreamPeerTCP.STATUS_CONNECTED:
		if not _was_connected:
			print(
				"[LaunchpadLedBridge] Connected to Python bridge on %s:%d."
				% [host, _server.get_local_port()]
			)
			_was_connected = true
			_queue_initial_layout()

		_refresh_water_layout_if_needed()
		_flush_pending_lines()


func _start_server() -> bool:
	if _server != null:
		_server.stop()

	_server = TCPServer.new()
	var listen_error: Error = _server.listen(port, host)
	if listen_error != OK:
		push_error(
			"[LaunchpadLedBridge] Could not start TCP server on %s:%d (error %d)."
			% [host, port, listen_error]
		)
		_server = null
		_retry_in = reconnect_delay
		return false

	print(
		"[LaunchpadLedBridge] TCP server listening on %s:%d."
		% [host, _server.get_local_port()]
	)
	return true


func _start_python_bridge() -> void:
	if _server == null or not _server.is_listening():
		push_warning("[LaunchpadLedBridge] Skipping Python launch; TCP server is not listening.")
		return

	var script_path := ProjectSettings.globalize_path(python_script_path)
	if not FileAccess.file_exists(script_path):
		push_error("[LaunchpadLedBridge] Python script not found at '%s'." % script_path)
		_python_retry_in = reconnect_delay
		return

	var log_file := FileAccess.open(_python_log_path, FileAccess.WRITE)
	if log_file != null:
		log_file.close()
	_python_log_pos = 0

	var listen_port := _server.get_local_port()
	var launch_executable := python_executable
	var exe_name := launch_executable.get_file().to_lower()
	var is_py_launcher := (exe_name == "py" or exe_name == "py.exe")
	var args := PackedStringArray()
	for arg in python_args:
		# -3.x is a Windows py.exe launcher flag and causes python3 to exit with error 2.
		if not is_py_launcher and arg.begins_with("-3."):
			continue
		args.append(arg)
	args.append(script_path)
	args.append_array([
		"--port", midi_output_port_name,
		"--channel", str(midi_output_channel),
		"--on-velocity", str(led_on_velocity),
		"--host", host,
		"--tcp-port", str(listen_port),
		"--log-file", _python_log_path,
	])

	if FileAccess.file_exists("/.flatpak-info"):
		var host_args := PackedStringArray(["--host", launch_executable])
		host_args.append_array(args)
		launch_executable = "flatpak-spawn"
		args = host_args

	print(
		"[LaunchpadLedBridge] Starting Python: %s %s"
		% [launch_executable, " ".join(args)]
	)
	_python_pid = OS.create_process(launch_executable, args)
	if _python_pid <= 0:
		push_error(
			"[LaunchpadLedBridge] Could not start Python bridge with '%s'."
			% launch_executable
		)
		_python_retry_in = reconnect_delay
	else:
		print("[LaunchpadLedBridge] Python bridge started (PID %d)." % _python_pid)


func _poll_python_log() -> void:
	if _python_log_path.is_empty() or not FileAccess.file_exists(_python_log_path):
		return

	var log_file := FileAccess.open(_python_log_path, FileAccess.READ)
	if log_file == null:
		return

	var file_len := log_file.get_length()
	if file_len <= _python_log_pos:
		log_file.close()
		return

	log_file.seek(_python_log_pos)
	var chunk := log_file.get_buffer(file_len - _python_log_pos).get_string_from_utf8()
	_python_log_pos = file_len
	log_file.close()

	#for line in chunk.split("\n", false):
		#var trimmed := line.strip_edges(false, true)
		#if not trimmed.is_empty():
			#print("[LaunchpadLedBridge/Python] %s" % trimmed)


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
		print(
			"[LaunchpadLedBridge] Ignoring non-grid raw MIDI pitch=%d message=%d vel=%d"
			% [event.pitch, event.message, event.velocity]
		)
		return

	if pressed:
		_pressed_pitches[event.pitch] = true
	else:
		_pressed_pitches.erase(event.pitch)

	var velocity := PRESSED_WHITE_VELOCITY if pressed else _helper.velocity_for_cell(cell)
	print(
		"[LaunchpadLedBridge] Pad event pitch=%d cell=%s pressed=%s -> velocity=%d"
		% [event.pitch, cell, pressed, velocity]
	)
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
	print(
		"[LaunchpadLedBridge] Queued initial 8x8 layout (pending=%d, water_lit=%d)."
		% [_pending_lines.size(), _last_water_lit_count]
	)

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
	var sent_count := 0
	var sent_bytes := 0
	while not _pending_lines.is_empty():
		var payload: PackedByteArray = _pending_lines[0]
		var send_error: Error = _peer.put_data(payload)
		if send_error != OK:
			push_warning(
				"[LaunchpadLedBridge] Could not send a pad event to the Python bridge (error %d)."
				% send_error
			)
			_drop_connection()
			return

		sent_count += 1
		sent_bytes += payload.size()
		_pending_lines.pop_front()

	#if sent_count > 0:
		#print(
			#"[LaunchpadLedBridge] Sent %d LED message(s) (%d bytes)."
			#% [sent_count, sent_bytes]
		#)


func _drop_connection() -> void:
	print("[LaunchpadLedBridge] Dropping TCP peer connection.")
	if _peer != null:
		_peer.disconnect_from_host()

	_peer = null
	_was_connected = false
	_last_peer_status = -1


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

	if _server != null:
		_server.stop()
		_server = null

	_poll_python_log()
