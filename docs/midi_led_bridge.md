# Godot Launchpad MK2 LED Bridge

Godot receives Launchpad MIDI input. `LaunchpadLedBridge` forwards raw pad press and release events to the Python process over TCP. Python sends MIDI messages to the Launchpad’s output port to control its LEDs.

## Prerequisites

Run these commands in PowerShell from the project directory:

```powershell
Set-Location C:\Users\minzh\Dokument\gitrepos\analog-planetoid
py -3.10 -m pip install python-rtmidi
```

To list Windows MIDI output ports:

```powershell
py -3.10 -c "import rtmidi; m=rtmidi.MidiOut(); print(*enumerate(m.get_ports()), sep='\n'); del m"
```

The Launchpad MK2 port name may include a numeric suffix. Use the substring `Launchpad MK2` when selecting it.

## Test MIDI output

The standalone test lights a pad briefly, then turns it off:

```powershell
py -3.10 .\tools\test_launchpad_led.py --port "Launchpad MK2"
```

## Start the Python bridge

Start the server in PowerShell and keep the window open:

```powershell
py -3.10 .\tools\launchpad_led_bridge.py --port "Launchpad MK2" --channel 1 --on-velocity 21
```

The server should report that it is waiting at `127.0.0.1:8765`.

The Launchpad MK2 uses MIDI channel 1 for its Session layout. Velocity 21 selects green; velocity 0 turns the LED off. See the [Novation Launchpad MK2 Programmer’s Reference Guide](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Launchpad%20MK2%20Programmers%20Reference%20Manual%20v1.03.pdf#page=8).

## Connect Godot

In `playScenes/sandbox_midi.tscn`, add `LaunchpadLedBridge` as a child of `MidiInputHub`, alongside `LaunchPadMidiController`. Add the script resource:

```ini
[ext_resource type="Script" path="res://midi_input/src/launchpad_led_bridge.gd" id="launchpad_led_bridge"]
```

Configure the node to listen to that controller:

```ini
[node name="LaunchpadLedBridge" type="Node" parent="MidiInputHub" node_paths=PackedStringArray("midi_controller_path")]
script = ExtResource("launchpad_led_bridge")
midi_controller_path = NodePath("../LaunchPadMidiController")
```

Start the Python server before running the Godot scene. Godot should print that it connected to the Python bridge. Pressing and releasing a Launchpad pad should send one newline-delimited JSON event, for example:

```json
{"pitch": 63, "channel": 0, "pressed": true}
```

The bridge listens to `MidiController.raw_midi_event`, so it forwards the physical pad pitch before the controller’s pitch mapping is applied.

## Troubleshooting

- If Python does not report a connection, check that the server is running and both sides use `127.0.0.1:8765`.
- If Godot connects but no LED changes, check that the Launchpad is in Session layout and that the incoming pitch matches the LED note.
- In `tools/launchpad_led_bridge.py`, use `rtmidi.RtMidiError` in exception handlers; the installed package does not expose `rtmidi.MidiError`.
