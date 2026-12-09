#!/usr/bin/env python3
"""Connect to Godot's LED bridge TCP server and forward LED updates to a Launchpad.

Godot listens on a TCP host/port, starts this script with --host and --tcp-port,
and sends one JSON object per line over TCP:
    {"pitch": 60, "velocity": 21}
or
    {"command": "shutdown"}

The LED note and MIDI output channel may need to be adapted for your
Launchpad model and operating mode.
"""

import argparse
import json
import socket
import sys
import time
import traceback
from typing import TextIO


def _extract_log_file(argv: list[str]) -> str | None:
    for index, arg in enumerate(argv):
        if arg == "--log-file" and index + 1 < len(argv):
            return argv[index + 1]
        if arg.startswith("--log-file="):
            return arg.split("=", 1)[1]
    return None


class _TeeStream:
    def __init__(self, primary: TextIO, log_file: TextIO) -> None:
        self._primary = primary
        self._log_file = log_file

    def write(self, data: str) -> int:
        written = self._primary.write(data)
        self._primary.flush()
        if not self._log_file.closed:
            self._log_file.write(data)
            self._log_file.flush()
        return written

    def flush(self) -> None:
        self._primary.flush()
        if not self._log_file.closed:
            self._log_file.flush()


_LOG_HANDLE: TextIO | None = None
_LOG_PATH = _extract_log_file(sys.argv[1:])
if _LOG_PATH:
    try:
        _LOG_HANDLE = open(_LOG_PATH, "a", encoding="utf-8", buffering=1)
        sys.stdout = _TeeStream(sys.stdout, _LOG_HANDLE)  # type: ignore[assignment]
        sys.stderr = _TeeStream(sys.stderr, _LOG_HANDLE)  # type: ignore[assignment]
    except OSError as error:
        print(f"Could not open log file {_LOG_PATH!r}: {error}", file=sys.stderr, flush=True)

try:
    import rtmidi
except Exception:
    print(f"Failed to import rtmidi under {sys.executable}:", file=sys.stderr, flush=True)
    traceback.print_exc()
    raise SystemExit(1)


HOST = "127.0.0.1"
PORT = 8765

# Optional input-pitch to LED-note translation.
# Leave empty if the pad's input pitch is also its LED note.
LED_NOTE_MAP: dict[int, int] = {}


def choose_output_port(midi_out: rtmidi.MidiOut, requested_name: str) -> int:
    ports = midi_out.get_ports()
    print(f"Available MIDI outputs ({len(ports)}): {ports}", flush=True)
    matches = [
        index
        for index, name in enumerate(ports)
        if requested_name.casefold() in name.casefold()
    ]

    if len(matches) == 1:
        return matches[0]

    if not matches:
        raise RuntimeError(
            f"No MIDI output contains {requested_name!r}. "
            f"Available outputs: {ports}"
        )

    matching_names = [ports[index] for index in matches]
    raise RuntimeError(
        f"Port name {requested_name!r} matches multiple outputs: "
        f"{matching_names}. Use a more specific name."
    )


def send_led(midi_out: rtmidi.MidiOut, pitch: int, velocity: int, channel: int) -> None:
    led_note = LED_NOTE_MAP.get(pitch, pitch)
    status = 0x90 | (channel - 1)
    midi_out.send_message([status, led_note, velocity])


def clear_lit_pads(
    midi_out: rtmidi.MidiOut,
    lit_pads: set[int],
    channel: int,
) -> None:
    print(f"Clearing {len(lit_pads)} lit pad(s).", flush=True)
    for pitch in tuple(lit_pads):
        try:
            send_led(midi_out, pitch, 0, channel)
        except rtmidi.RtMidiError as error:
            print(f"Could not clear LED for note {pitch}: {error}", file=sys.stderr, flush=True)
        lit_pads.discard(pitch)


def handle_event(
    line: str,
    midi_out: rtmidi.MidiOut,
    lit_pads: set[int],
    channel: int,
    on_velocity: int,
) -> bool:
    event = json.loads(line)
    if not isinstance(event, dict):
        raise ValueError("event must be a JSON object")

    if event.get("command") == "shutdown":
        clear_lit_pads(midi_out, lit_pads, channel)
        print("Received shutdown command; stopping bridge.", flush=True)
        return False

    pitch = event.get("pitch")
    if type(pitch) is not int or not 0 <= pitch <= 127:
        raise ValueError(f"pitch must be an integer from 0 to 127: {pitch!r}")

    velocity = event.get("velocity")

    # Accept legacy press/release messages during the protocol change.
    if velocity is None:
        pressed = event.get("pressed")
        if type(pressed) is not bool:
            raise ValueError("event needs an integer velocity or boolean pressed value")
        velocity = on_velocity if pressed else 0

    if type(velocity) is not int or not 0 <= velocity <= 127:
        raise ValueError(f"velocity must be an integer from 0 to 127: {velocity!r}")

    led_note = LED_NOTE_MAP.get(pitch, pitch)
    status = 0x90 | (channel - 1)
    print(
        f"RX {line.strip()} -> MIDI [0x{status:02X}, {led_note}, {velocity}]",
        flush=True,
    )
    send_led(midi_out, pitch, velocity, channel)

    if velocity > 0:
        lit_pads.add(pitch)
    else:
        lit_pads.discard(pitch)

    return True


def connect_to_godot(
    host: str,
    tcp_port: int,
    retry_timeout: float = 3.0,
    retry_interval: float = 0.1,
) -> socket.socket:
    deadline = time.monotonic() + retry_timeout
    attempts = 0
    while True:
        attempts += 1
        try:
            connection = socket.create_connection((host, tcp_port), timeout=5.0)
            connection.settimeout(None)
            return connection
        except ConnectionRefusedError as error:
            if time.monotonic() >= deadline:
                raise
            if attempts == 1:
                print(
                    f"Connection to {host}:{tcp_port} refused ({error}); retrying...",
                    flush=True,
                )
            time.sleep(retry_interval)


def main() -> int:
    print(
        f"Starting launchpad_led_bridge.py with {sys.executable} (Python {sys.version.split()[0]})",
        flush=True,
    )
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--port",
        required=True,
        help="Case-insensitive text to match the Launchpad MIDI output port name",
    )
    parser.add_argument(
        "--channel",
        type=int,
        default=1,
        help="Launchpad MIDI output channel, from 1 to 16 (default: 1)",
    )
    parser.add_argument(
        "--on-velocity",
        type=int,
        required=True,
        help="LED color/brightness value for a pressed pad, from 1 to 127",
    )
    parser.add_argument(
        "--host",
        default=HOST,
        help=f"Godot LED server TCP host (default: {HOST})",
    )
    parser.add_argument(
        "--tcp-port",
        type=int,
        default=PORT,
        help=f"Godot LED server TCP port (default: {PORT})",
    )
    parser.add_argument(
        "--log-file",
        default=None,
        help="Optional path to mirror stdout/stderr logs",
    )
    args = parser.parse_args()

    print(
        f"Args: port={args.port!r} channel={args.channel} on_velocity={args.on_velocity} "
        f"host={args.host!r} tcp_port={args.tcp_port}",
        flush=True,
    )

    if not 1 <= args.channel <= 16:
        parser.error("--channel must be from 1 to 16")
    if not 1 <= args.on_velocity <= 127:
        parser.error("--on-velocity must be from 1 to 127")
    if not 1 <= args.tcp_port <= 65535:
        parser.error("--tcp-port must be from 1 to 65535")

    midi_out = rtmidi.MidiOut()
    lit_pads: set[int] = set()
    output_open = False

    try:
        midi_port_index = choose_output_port(midi_out, args.port)
        midi_out.open_port(midi_port_index)
        output_open = True
        print(f"Opened MIDI output [{midi_port_index}]: {midi_out.get_ports()[midi_port_index]}", flush=True)

        print(f"Connecting to Godot LED server at {args.host}:{args.tcp_port}", flush=True)
        connection = connect_to_godot(args.host, args.tcp_port)
        print(f"Connected to Godot: {args.host}:{args.tcp_port}", flush=True)

        try:
            with connection:
                stream = connection.makefile(
                    "r", encoding="utf-8", newline="\n"
                )
                with stream:
                    for line in stream:
                        if not line.strip():
                            continue
                        try:
                            should_continue = handle_event(
                                line,
                                midi_out,
                                lit_pads,
                                args.channel,
                                args.on_velocity,
                            )
                            if not should_continue:
                                break
                        except (json.JSONDecodeError, ValueError) as error:
                            print(f"Ignoring invalid event {line!r}: {error}", file=sys.stderr, flush=True)
        finally:
            # Clear any LEDs that might have been left on when the
            # Godot connection ended.
            clear_lit_pads(midi_out, lit_pads, args.channel)
            print("Godot disconnected; cleared lit pads and stopping bridge.", flush=True)

    except KeyboardInterrupt:
        print("\nStopping.", flush=True)
    except (OSError, RuntimeError, rtmidi.RtMidiError) as error:
        print(f"Bridge error: {error}", file=sys.stderr, flush=True)
        traceback.print_exc()
        return 1
    finally:
        clear_lit_pads(midi_out, lit_pads, args.channel)
        if output_open:
            midi_out.close_port()
        if _LOG_HANDLE is not None:
            sys.stdout = sys.__stdout__
            sys.stderr = sys.__stderr__
            _LOG_HANDLE.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
