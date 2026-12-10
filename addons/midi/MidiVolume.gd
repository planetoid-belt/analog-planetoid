extends Node

@onready var midi_player: MidiPlayer = $MidiPlayer # Update path if MidiPlayer is nested deeper

func _ready() -> void:
	midi_player.play()
	balance_instruments()

func balance_instruments() -> void:
	# Channel indices are 0-based (MIDI Channel 1 = 0, Channel 2 = 1, etc.)
	# Values range from 0.0 (silent) to 1.0 (max volume)
	midi_player.channel_status[0].volume = 1.0   # Quiet instrument
	midi_player.channel_status[1].volume = 0.5   # Loud instrument
	midi_player.channel_status[2].volume = 1.0  # Medium-loud instrument
	midi_player.channel_status[3].volume = 1.0  # Medium-loud instrument
	midi_player.channel_status[4].volume = 1.0  # Medium-loud instrument
