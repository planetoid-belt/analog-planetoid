

# Planetoid Manager & Planet Input

## TL;DR for MIDI and states
- **All controls go through `PlanetoidManager/PlanetInput`.** Connect an instrument's signal to one of its `*_note` methods. It always edits the **active** planet only.
- **Only one planet is editable at a time:** the active one, during Create (currently the 3 pass states). Outside Create nothing is editable, all input is ignored.
- **Every player gets a fresh planet**, spawned one round ahead so it never pops into the galaxy view.
---

## Flow
| State change | What happens |
|---|---|
| Game start | One planet is spawned and prepared for the first player |
| → Create (any pass) | The prepared planet becomes **active** (editable). A new planet is prepared for the next player |
| Pass → pass (e.g. Terrain → Climate) | Nothing, same planet (We should remove these!!!)|
| Create → Finished / Galaxy | The active planet is **finished**: it stays in the galaxy, nothing is editable |
| Create → Attract (cancel, `host_cancel`) | The active planet is **reset** and reused for the next player (no extra spawn) |

---

## PlanetInput
Child of `PlanetoidManager`. The single entry point for all controls.

### MIDI
All methods take the `normalized_note_event` signature: `(pitch: float 0..1, velocity: int 0..127, note_down: bool, note_id: StringName)`.

| Method | Action |
|---|---|
| `sculpt_note` | Terrain: below 0.5 digs, above raises, further from 0.5 = bigger. Held = keeps growing |
| `water_note` | Held note moves the water level toward its pitch |
| `humidity_note` | Held note moves humidity toward its pitch |
| `temperature_note` | Held note moves temperature toward its pitch |
| `plant_note` | Held note grows a grove of trees; pitch = preferred elevation (low = coast/seabed, high = mountains) |

How to connect (editor): select the MIDI controller (or `LaunchpadHelper`) → Node tab → Signals → double-click the signal → select `PlanetoidManager/PlanetInput` → **untick "Make Function"** → type the method name → Connect.

`Launchpad Helper` export: set it to the `LaunchpadHelper` node. PlanetInput keeps its `climate_controller` pointed at the active planet, so the LEDs show the right water level.

## For the StateManager refactor (one Create state)
- `PlanetoidManager._on_state_changed`: replace
  `var creating := StateManager.is_pass_state(new_state)`
  with
  `var creating := new_state == StateManager.curr_state.Create`
- `CameraRig._apply_state`: merge the 3 pass branches into `StateManager.curr_state.Create`.
- Other `is_pass_state` users (`MidiInputHub`, `MidiRecorder`) need the same change.
- Controllers need no changes.
