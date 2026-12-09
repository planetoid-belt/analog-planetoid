# Godot Launchpad MK2 LED Bridge

Godot receives Launchpad input. The existing `LaunchpadLedBridge` node starts a local TCP server, launches the Python helper pointed at that host and port, forwards pad LED events over TCP on loopback, and supervises the helper process. Python connects to Godot's port, owns MIDI output, and changes the Launchpad LEDs.

```mermaid
flowchart LR
    A[Godot starts] --> D[LaunchpadLedBridge listens on 127.0.0.1:8765]
    D --> B[LaunchpadLedBridge starts Python helper]
    B --> C[Python opens Launchpad MIDI output]
    B --> L[Python connects to Godot on 127.0.0.1:8765]
    E[Pad press or release] --> F[Godot MIDI input]
    F --> G[raw_midi_event before pitch mapping]
    G --> H[JSON line over loopback TCP]
    H --> I[Python converts event to LED MIDI]
    C --> J[Launchpad LED]
    I --> J
    B --> K[Godot monitors helper and restarts it if it exits]
```

Godot listens on `127.0.0.1:8765` (configurable via `host` and `port`, with `port = 0` allowing an OS-assigned port) and passes `--host` and `--tcp-port` to the Python helper so it connects to the same port. Each event is a newline-delimited JSON object containing the physical MIDI pitch and LED velocity (or legacy pressed state). Python uses the pitch and velocity (or its configured output channel and velocity) to send the LED message. The connection stays on the same machine.

## Godot integration

The main runtime scene already contains a `LaunchpadLedBridge` child under `MidiInputHub`, wired to `LaunchPadMidiController`. The bridge script is [midi_input/src/launchpad_led_bridge.gd](../midi_input/src/launchpad_led_bridge.gd). It listens to `raw_midi_event`, so it forwards the physical pad pitch before any controller pitch mapping.

At startup the node opens a `TCPServer` on `host:port`, launches `tools/launchpad_led_bridge.py` with `--host` and `--tcp-port` set to the active listening port, and accepts the helper's incoming connection. It monitors the helper process and starts it again if it exits unexpectedly. On normal scene shutdown, Godot sends a shutdown message; Python clears any lit pads and exits. If Godot is force-closed, Python sees the server connection close, clears the pads, and exits rather than staying orphaned. Godot's `OS.create_process()` call is non-blocking, so Python startup does not freeze the game.

Default settings are:

- MIDI output name contains `Launchpad MK2`
- MIDI output channel is 1
- Press velocity is 21 (green on the MK2 Session layout)
- TCP port is 8765

## Windows development from WSL

These commands use Windows Python 3.10 through WSL interop. Install the dependency once:

```bash
py.exe -3.10 -m pip install python-rtmidi
```

Check that Python can see the Launchpad output:

```bash
py.exe -3.10 -c 'import rtmidi; m=rtmidi.MidiOut(); print(*enumerate(m.get_ports()), sep="\n"); del m'
```

The standalone hardware check lights a pad briefly and turns it off:

```bash
py.exe -3.10 "$(wslpath -w "$PWD/tools/test_launchpad_led.py")" --port "Launchpad MK2"
```

When running the project from the Windows editor, the bridge starts `py.exe -3.10` automatically. There is no need to run the server in a separate terminal. To diagnose the helper directly from WSL while Godot is running and listening on `127.0.0.1:8765`, run:

```bash
py.exe -3.10 "$(wslpath -w "$PWD/tools/launchpad_led_bridge.py")" --port "Launchpad MK2" --channel 1 --on-velocity 21 --host 127.0.0.1 --tcp-port 8765
```

## Linux exhibition deployment

Export the Godot project for Linux and place the helper beside the exported game:

```text
release/
  analog-planetoid.x86_64
  bridge/
    launchpad_led_bridge.py
    .venv/
```

Create the virtual environment in the final install location so its interpreter path remains valid:

```bash
cd /path/to/release/bridge
python3 -m venv .venv
./.venv/bin/python -m pip install python-rtmidi
```

Copy `tools/launchpad_led_bridge.py` into `release/bridge/`. Start `analog-planetoid.x86_64` normally; the bridge node resolves the sidecar script and virtual-environment interpreter relative to the game executable, then starts the helper itself. The exhibition operator does not need to start a terminal server.

Before the exhibition, run the game as the same Linux account that will operate it. Confirm that Godot can see the Launchpad input and that the Python helper can open its MIDI output. Set `midi_input_name` on `LaunchPadMidiController` to the exact device name Godot reports on that machine. The Python helper selects an output whose name contains `Launchpad MK2`; change the bridge node's `output_device_name` if that substring does not uniquely match the device.

The helper uses `python-rtmidi` with the Linux MIDI backend. Depending on the target architecture and installed Python version, pip may need native build dependencies. Prepare the environment on the exhibition machine or on a compatible Linux system, and verify it with the standalone LED test before the event. See the [python-rtmidi installation guide](https://spotlightkid.github.io/python-rtmidi/installation.html).

## Troubleshooting

- If Godot reports that it cannot start the helper, check that `bridge/.venv/bin/python` is executable and that `bridge/launchpad_led_bridge.py` exists beside the exported game. The node's interpreter and helper-path override fields can point to another install location.
- If the helper starts but cannot connect, confirm Godot's `LaunchpadLedBridge` started its TCP server on the expected `host` and `port` and that no other process is already occupying that port.
- If the bridge connects but no LED changes, check the selected output name, Launchpad Session layout, MIDI channel 1, and the incoming note pitch.
- The Python package exposes `rtmidi.RtMidiError`; the helper catches that exception type.
- If the helper starts but cannot see the hardware, check MIDI access and backend/device availability for the Linux account running the game.

The MK2 Session layout uses MIDI channel 1 for LED feedback; velocity 21 selects green and velocity 0 turns the LED off. See the [Novation Launchpad MK2 Programmer's Reference Guide](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20MK2%20Programmers%20Reference%20Manual%20v1.03.pdf#page=8).
