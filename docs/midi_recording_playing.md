# MIDI Recording and Playback

The `planet_interacting_scene.tscn` scene records mapped MIDI events from every `MidiController` that is a direct child of its `MidiInputHub`, keeps completed chunks in memory, and can save chunks as standard MIDI files. `MidiFileInput` can replay a saved file through a controller's current mapping, so the planet's MIDI-driven controls receive the replayed events too.

## Timing and chunking

The project uses 4/4 time at 96 BPM. Six bars make one revolution, which lasts 15 seconds. A recording chunk is 60 seconds long, or four revolutions.

Recording begins when you press **N**. Chunks are accumulated in runtime memory and a new chunk starts after each 60-second interval. Press **M** to stop; if the current chunk contains MIDI events, it is finalized even when it is shorter than 60 seconds. Stopping does not save it to disk automatically.

Chunk boundaries are measured from when recording starts. They are fixed 60-second windows and are not synchronized to the planet's current revolution phase.

## Controls

| Key | Action | Result |
| --- | --- | --- |
| **N** | Start recording | Begins collecting mapped events from the hub's direct `MidiController` children. |
| **M** | Stop recording | Finalizes the current nonempty partial chunk and stops capture. |
| **B** | Save latest chunk | Saves the newest completed chunk as a `.mid` file. |

The save key is bound to the `save_recording (debug)` InputMap action in `project.godot`. If there is no completed chunk, saving reports a warning. For a short recording, press **M** before **B** so the partial chunk is finalized first.

## Save location and filenames

The recorder writes to `res://recordings/`, creating the directory if needed. The default names are `chunk_001.mid`, `chunk_002.mid`, and so on. It checks for existing files and selects the first unused number, so normal saves do not overwrite an earlier chunk. When a caller supplies an explicit path, the recorder refuses to overwrite it if that file already exists.

The file is saved in the project folder. This is suitable for development in a writable project checkout; exported builds usually package `res://` as read-only. The recorder also retains completed chunks in its `completed_chunks` array for the lifetime of the scene. Each saved chunk begins with the tempo and bank select and program change events for the controllers' configured output channels. If controllers share an output channel, the recorder warns and writes setup data for only the first one on that channel.

## Playback

`MidiFileInput` in `planet_interacting_scene.tscn` is configured with a MIDI file path. If that path names an existing, readable file, it loads and plays the file once when the scene starts. To select a different file, update `midi_file_path` on the `MidiFileInput` node. Code can also start playback with:

```gdscript
$MidiInputHub/MidiFileInput.play_file("res://recordings/chunk_001.mid")
```

The file must exist before the scene attempts to play it. A missing or unreadable file causes `playback_failed` and a project-level error message; the MIDI plugin source is not modified.

Playback events enter `MidiController.receive_replay_event()`. This bypasses the physical-device filter, applies the controller's current pitch mapping, and emits `mapped_midi_event`. The recorder subscribes to `mapped_midi_event`, so replayed events are recorded if playback runs while recording is active. Planet controls connected to `mapped_midi_event`, such as the `SculptController`, respond to file playback just as they respond to live input.

The current file input converts note-on, note-off, and control-change messages to controller events. Other MIDI event types in a file are ignored by this adapter.

## Signals and methods

| API | Purpose |
| --- | --- |
| `MidiRecorder.start_recording()` | Start capturing mapped events from each direct `MidiController` child of the configured hub. |
| `MidiRecorder.stop_recording()` | Stop capture and finalize a nonempty partial chunk in memory. |
| `MidiRecorder.chunk_completed(index, midi_data)` | Emitted when a 60-second or stopped partial chunk is stored in memory. |
| `MidiRecorder.save_chunk(index, path = "")` | Save a selected completed chunk; an empty path chooses the next available numbered filename. |
| `MidiRecorder.save_latest_chunk()` | Save the most recently completed chunk to the next available numbered filename. |
| `MidiRecorder.chunk_saved(index, path, success)` | Reports the selected path and whether saving succeeded. |
| `MidiFileInput.play_file(path)` | Load and play a MIDI file once. Returns whether playback started. |
| `MidiFileInput.playback_finished` | Emitted when the file finishes. |
| `MidiFileInput.playback_failed(path)` | Emitted when the file cannot be opened or playback cannot start. |

## Scene connections

The recorder's `midi_input_hub_path` points to `MidiInputHub`; it connects to each direct `MidiController` child's `mapped_midi_event` signal. Physical events are therefore recorded after device filtering, pitch mapping, and output channel assignment. The file input sends replayed MIDI events through `LaunchPadMidiController`, whose `mapped_midi_event` signal is also connected to the planet's `SculptController`.

The scene currently uses the shared `MidiPlayer` both as the file playback source and as the controller's SoundFont player. Since file playback itself produces audio and mapped events are also forwarded to that player, replayed notes may sound doubled. If that occurs, disable `play_sound` on the controller during replay or use a separate event-source player with no audible output.
