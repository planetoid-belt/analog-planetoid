#!/usr/bin/env python3
"""Forward pad press/release events from Godot to a Launchpad's LEDs.

Godot sends one JSON object per line over TCP:
    {"pitch": 60, "channel": 0, "pressed": true}

The LED note and MIDI output channel may need to be adapted for your
Launchpad model and operating mode.
"""

import argparse
import json
import socket
import sys

import rtmidi


HOST = "127.0.0.1"
PORT = 8765

# Optional input-pitch to LED-note translation.
# Leave empty if the pad's input pitch is also its LED note.
LED_NOTE_MAP: dict[int, int] = {}


def choose_output_port(midi_out: rtmidi.MidiOut, requested_name: str) -> int:
    ports = midi_out.get_ports()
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
    for pitch in tuple(lit_pads):
        try:
            send_led(midi_out, pitch, 0, channel)
        except rtmidi.RtMidiError as error:
            print(f"Could not clear LED for note {pitch}: {error}", file=sys.stderr)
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
        print("Received shutdown command; stopping bridge.")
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

    send_led(midi_out, pitch, velocity, channel)

    if velocity > 0:
        lit_pads.add(pitch)
    else:
        lit_pads.discard(pitch)

    return True


def main() -> int:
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
    args = parser.parse_args()

    if not 1 <= args.channel <= 16:
        parser.error("--channel must be from 1 to 16")
    if not 1 <= args.on_velocity <= 127:
        parser.error("--on-velocity must be from 1 to 127")

    midi_out = rtmidi.MidiOut()
    lit_pads: set[int] = set()
    output_open = False

    try:
        midi_port_index = choose_output_port(midi_out, args.port)
        midi_out.open_port(midi_port_index)
        output_open = True
        print(f"Opened MIDI output: {midi_out.get_ports()[midi_port_index]}")

        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as server:
            server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            server.bind((HOST, PORT))
            server.listen()
            print(f"Waiting for Godot at {HOST}:{PORT}")

            while True:
                connection, address = server.accept()
                print(f"Godot connected: {address}")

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
                                    print(f"Ignoring invalid event: {error}", file=sys.stderr)
                finally:
                    # Clear any LEDs that might have been left on when the
                    # Godot connection ended.
                    clear_lit_pads(midi_out, lit_pads, args.channel)
                    print("Godot disconnected; cleared lit pads and stopping bridge.")

                # The Godot node owns this helper process. Exit after a client
                # disconnect so a forced game shutdown cannot leave an orphan.
                # While Godot is still running, its process supervisor relaunches
                # the helper if this connection ended unexpectedly.
                break

    except KeyboardInterrupt:
        print("\nStopping.")
    except (OSError, RuntimeError, rtmidi.RtMidiError) as error:
        print(f"Bridge error: {error}", file=sys.stderr)
        return 1
    finally:
        clear_lit_pads(midi_out, lit_pads, args.channel)
        if output_open:
            midi_out.close_port()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
