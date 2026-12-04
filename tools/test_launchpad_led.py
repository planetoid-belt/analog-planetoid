#!/usr/bin/env python3
"""Check Launchpad MK2 MIDI input, then sweep its 8x8 LEDs."""

import argparse
import sys
import time

import rtmidi


SESSION_LAYOUT = [0xF0, 0x00, 0x20, 0x29, 0x02, 0x18, 0x22, 0x00, 0xF7]
GRID_NOTES = [
    row * 10 + column
    for row in range(1, 9)
    for column in range(1, 9)
]


def select_port(ports: list[str], match: str, explicit_index: int | None, kind: str) -> int:
    if explicit_index is not None:
        if not 0 <= explicit_index < len(ports):
            raise ValueError(f"{kind} port index {explicit_index} is out of range")
        return explicit_index

    matches = [
        index
        for index, name in enumerate(ports)
        if match.casefold() in name.casefold()
    ]

    if len(matches) != 1:
        raise ValueError(
            f"Expected one {kind} port matching {match!r}, found {len(matches)}. "
            f"Use --{kind}-index to choose one."
        )

    return matches[0]


def poll_input(midi_in: rtmidi.MidiIn, seconds: float) -> None:
    print(f"\nPress and release a few pads during the next {seconds:g} seconds...")
    end_time = time.monotonic() + seconds

    while time.monotonic() < end_time:
        result = midi_in.get_message()
        if result:
            message, delta_time = result
            data = " ".join(f"{byte:02X}" for byte in message)
            print(f"IN: [{data}]  delta={delta_time:.4f}s")
        else:
            time.sleep(0.005)


def sweep_output(midi_out: rtmidi.MidiOut, seconds_per_pad: float) -> None:
    print("\nSwitching to Session layout, then sweeping the grid...")
    midi_out.send_message(SESSION_LAYOUT)
    time.sleep(0.1)

    for note in GRID_NOTES:
        midi_out.send_message([0x90, note, 21])  # Channel 1, green
        time.sleep(seconds_per_pad)
        midi_out.send_message([0x90, note, 0])   # Turn that LED off

    print("LED sweep finished.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--match", default="Launchpad MK2", help="Text in the Launchpad port name")
    parser.add_argument("--input-index", type=int, help="Choose the MIDI input port by index")
    parser.add_argument("--output-index", type=int, help="Choose the MIDI output port by index")
    parser.add_argument("--listen-seconds", type=float, default=10.0)
    parser.add_argument("--pad-seconds", type=float, default=0.12)
    args = parser.parse_args()

    midi_in = rtmidi.MidiIn()
    midi_out = rtmidi.MidiOut()
    input_open = False
    output_open = False

    try:
        input_ports = midi_in.get_ports()
        output_ports = midi_out.get_ports()

        print("MIDI input ports:")
        for index, name in enumerate(input_ports):
            print(f"  {index}: {name!r}")

        print("\nMIDI output ports:")
        for index, name in enumerate(output_ports):
            print(f"  {index}: {name!r}")

        input_index = select_port(input_ports, args.match, args.input_index, "input")
        output_index = select_port(output_ports, args.match, args.output_index, "output")

        print(f"\nOpening input:  {input_ports[input_index]!r}")
        midi_in.open_port(input_index)
        input_open = True

        print(f"Opening output: {output_ports[output_index]!r}")
        midi_out.open_port(output_index)
        output_open = True

        poll_input(midi_in, args.listen_seconds)
        sweep_output(midi_out, args.pad_seconds)

    except (OSError, RuntimeError, ValueError, rtmidi.RtMidiError) as error:
        print(f"\nDiagnostic failed: {error}", file=sys.stderr)
        return 1
    finally:
        if output_open:
            for note in GRID_NOTES:
                try:
                    midi_out.send_message([0x90, note, 0])
                except rtmidi.RtMidiError:
                    pass
            midi_out.close_port()

        if input_open:
            midi_in.close_port()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())