extends Control

signal beat(beat_index: int)

## Beats per minute. Controls both how fast the bars move, how frequently they spawn, and the metronome sound tempo.
@export_range(1.0, 300.0, 0.5) var bpm: float = 96.0:
	set = set_bpm

## How many beats span the width of the PanelContainer at once.
@export_range(1.0, 32.0, 0.5) var beats_across_panel: float = 4.0:
	set(value):
		beats_across_panel = maxf(value, 0.5)
		if is_node_ready():
			_rebuild_boxes()
			_rebuild_bars()

## Normalized position along the track (0 = right edge, 1 = left edge) considered on-beat.
@export_range(0.0, 1.0, 0.01) var beat_position: float = 0.75:
	set(value):
		beat_position = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_update_bars()

## Width of each standard vertical bar in pixels.
@export_range(1.0, 64.0, 1.0) var bar_width: float = 4.0:
	set(value):
		bar_width = maxf(value, 1.0)
		if is_node_ready():
			_rebuild_bars()

## Pixels added to each bar above and below the PanelContainer height (positive = taller than boxes, negative = shorter).
@export_range(-64.0, 128.0, 1.0) var bar_vertical_extend: float = 0.0:
	set(value):
		bar_vertical_extend = value
		if is_node_ready():
			_update_clip_rect()
			_update_bars()

## Whether the metronome bars and audio are currently active.
@export var playing: bool = true:
	set(value):
		playing = value
		if not playing and is_node_ready():
			_stop_sound_channel_notes(_resolve_midi_player())

## Optional explicit reference to the PanelContainer. Defaults to child $PanelContainer.
@export var panel_container: PanelContainer

@export_group("Metronome Sound")
## Play metronome audio ticks on each beat while this UI is visible.
@export var sound_enabled: bool = true:
	set(value):
		sound_enabled = value
		if not sound_enabled and is_node_ready():
			_stop_sound_channel_notes(_resolve_midi_player())

## Optional explicit MidiPlayer reference. Auto-discovered in the scene tree if unset.
@export var midi_player: MidiPlayer

## MIDI channel on the shared MidiPlayer (0-15; 6 = 7th channel/track).
@export_range(0, 15, 1) var sound_channel: int = 6:
	set(value):
		if is_node_ready():
			_stop_sound_channel_notes(_resolve_midi_player())
		sound_channel = clampi(value, 0, 15)
		if is_node_ready():
			_configure_sound_channel(_resolve_midi_player())

## SoundFont bank selected for the metronome channel.
@export_range(0, 16383, 1) var sound_bank: int = 8:
	set(value):
		sound_bank = maxi(value, 0)
		if is_node_ready():
			_configure_sound_channel(_resolve_midi_player())

## SoundFont preset program selected for the metronome channel (117 = Melodic Tom 2).
@export_range(0, 127, 1) var sound_preset: int = 117:
	set(value):
		sound_preset = clampi(value, 0, 127)
		if is_node_ready():
			_configure_sound_channel(_resolve_midi_player())

## MIDI pitch played on regular beats.
@export_range(0, 127, 1) var sound_pitch: int = 60

## MIDI pitch played on accented (every Nth) beats.
@export_range(0, 127, 1) var sound_accent_pitch: int = 72

## MIDI velocity for regular beats.
@export_range(1, 127, 1) var sound_velocity: int = 90

## MIDI velocity for accented beats.
@export_range(1, 127, 1) var sound_accent_velocity: int = 120

## Note duration in seconds before sending Note Off.
@export_range(0.01, 0.5, 0.01) var sound_note_duration: float = 0.08

## Channel volume attenuation in dB for the metronome channel.
@export_range(-40.0, 0.0, 0.5) var sound_volume_db: float = 0.0:
	set(value):
		sound_volume_db = clampf(value, -40.0, 0.0)
		if is_node_ready():
			_configure_sound_channel(_resolve_midi_player())

@export_group("Measure Box")
## Show a rounded box spanning every N beats so two boxes meet on the downbeat.
@export var box_enabled: bool = true:
	set(value):
		box_enabled = value
		if is_node_ready():
			_rebuild_boxes()

## Number of bars/beats spanned by each box.
@export_range(1, 16, 1) var box_beats: int = 4:
	set(value):
		box_beats = maxi(value, 1)
		if is_node_ready():
			_rebuild_boxes()

## Fill color of each measure box.
@export var box_color: Color = Color(0.45, 0.45, 0.45, 0.45):
	set(value):
		box_color = value
		if is_node_ready():
			_update_box_styles()

## Corner radius in pixels for each measure box.
@export_range(0, 128, 1) var box_corner_radius: int = 36:
	set(value):
		box_corner_radius = maxi(value, 0)
		if is_node_ready():
			_update_box_styles()

## Vertical inset from the top and bottom edges of the PanelContainer in pixels.
@export_range(0.0, 64.0, 1.0) var box_vertical_margin: float = 0.0:
	set(value):
		box_vertical_margin = maxf(value, 0.0)
		if is_node_ready():
			_update_bars()

## Horizontal gap in pixels between adjacent boxes (0 = boxes meet flush on the fourth bar).
@export_range(0.0, 64.0, 1.0) var box_gap: float = 0.0:
	set(value):
		box_gap = maxf(value, 0.0)
		if is_node_ready():
			_update_bars()

## Optional border thickness in pixels around each measure box (0 = no border).
@export_range(0, 16, 1) var box_border_width: int = 0:
	set(value):
		box_border_width = maxi(value, 0)
		if is_node_ready():
			_update_box_styles()

## Border color used when box_border_width > 0.
@export var box_border_color: Color = Color(1.0, 1.0, 1.0, 0.25):
	set(value):
		box_border_color = value
		if is_node_ready():
			_update_box_styles()

@export_group("Beat Grow")
## Enable reactive beat pulses when bars reach beat_position.
@export var pulses_enabled: bool = true:
	set(value):
		pulses_enabled = value
		if is_node_ready():
			_update_clip_rect()
			_rebuild_bars()

## How many pixels each bar extends above and below the PanelContainer at peak grow.
@export_range(0.0, 64.0, 1.0) var grow_extend: float = 12.0:
	set(value):
		grow_extend = maxf(value, 0.0)
		if is_node_ready():
			_update_clip_rect()
			_update_bars()

## Extra width in pixels added to each bar at peak grow.
@export_range(0.0, 32.0, 0.5) var grow_extra_width: float = 4.0:
	set(value):
		grow_extra_width = maxf(value, 0.0)
		if is_node_ready():
			_rebuild_bars()

## How swiftly (in seconds) a bar grows to its peak when reaching beat_position (0 for instant).
@export_range(0.0, 0.5, 0.01) var grow_attack_time: float = 0.04:
	set(value):
		grow_attack_time = maxf(value, 0.0)
		if is_node_ready():
			_update_bars()

## How quickly (in seconds) a bar shrinks back to normal height after peaking.
@export_range(0.01, 2.0, 0.01) var grow_decay_time: float = 0.22:
	set(value):
		grow_decay_time = maxf(value, 0.01)
		if is_node_ready():
			_update_bars()

@export_group("Fourth Bar Accent")
## Every Nth bar is accented to mark the measure (0 disables).
@export_range(0, 16, 1) var accent_interval: int = 4:
	set(value):
		accent_interval = maxi(value, 0)
		if is_node_ready():
			_update_clip_rect()
			_rebuild_bars()

## Distinct full color used for every accented bar.
@export var accent_color: Color = Color(1.0, 1.0, 1.0, 0.95):
	set(value):
		accent_color = value
		if is_node_ready():
			_update_bars()

## Base width in pixels of every accented bar.
@export_range(1.0, 64.0, 1.0) var accent_bar_width: float = 7.0:
	set(value):
		accent_bar_width = maxf(value, 1.0)
		if is_node_ready():
			_rebuild_bars()

## Extra pixels added above and below bar_vertical_extend for every accented bar.
@export_range(-64.0, 128.0, 1.0) var accent_vertical_extend: float = 0.0:
	set(value):
		accent_vertical_extend = value
		if is_node_ready():
			_update_clip_rect()
			_update_bars()

## Multiplier applied to grow_extend and grow_extra_width for accented bars.
@export_range(1.0, 4.0, 0.05) var accent_grow_multiplier: float = 1.6:
	set(value):
		accent_grow_multiplier = maxf(value, 1.0)
		if is_node_ready():
			_update_clip_rect()
			_rebuild_bars()

@export_group("Color Transition")
## Full color of standard vertical bars once faded in.
@export var bar_color: Color = Color(1.0, 1.0, 1.0, 0.85):
	set(value):
		bar_color = value
		if is_node_ready():
			_update_bars()

## Track progress (0 = right edge, 1 = left edge) where the bar starts fading in from transparent.
@export_range(0.0, 1.0, 0.01) var fade_in_start: float = 0.0:
	set(value):
		fade_in_start = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_update_bars()

## Track progress (0 = right edge, 1 = left edge) where the bar reaches full color.
@export_range(0.0, 1.0, 0.01) var fade_in_end: float = 0.75:
	set(value):
		fade_in_end = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_update_bars()

## Easing curve for transitioning from fully transparent to full color.
@export_exp_easing() var fade_in_ease: float = 1.0:
	set(value):
		fade_in_ease = value
		if is_node_ready():
			_update_bars()

## Track progress where the bar starts fading back to transparent (1.0 = no fade out).
@export_range(0.0, 1.0, 0.01) var fade_out_start: float = 1.0:
	set(value):
		fade_out_start = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_update_bars()

## Track progress where the bar becomes fully transparent again.
@export_range(0.0, 1.0, 0.01) var fade_out_end: float = 1.0:
	set(value):
		fade_out_end = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_update_bars()

## Easing curve for fading back out after fade_out_start.
@export_exp_easing() var fade_out_ease: float = 1.0:
	set(value):
		fade_out_ease = value
		if is_node_ready():
			_update_bars()

var _bars_container: Control
var _box_clip_panel: Control
var _clip_rect: Control
var _boxes: Array[Panel] = []
var _box_style: StyleBoxFlat
var _bars: Array[ColorRect] = []
var _total_beats: float = 0.0
var _beat_index: int = 0
var _active_sound_pitch: int = -1
var _note_off_timer: float = 0.0


func _ready() -> void:
	if panel_container == null:
		panel_container = get_node_or_null("PanelContainer") as PanelContainer
	if panel_container == null:
		push_warning("MetronomeBars requires a PanelContainer.")
		return

	panel_container.clip_contents = false

	_bars_container = panel_container.get_node_or_null("BarsContainer") as Control
	if _bars_container == null:
		_bars_container = Control.new()
		_bars_container.name = "BarsContainer"
		_bars_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel_container.add_child(_bars_container)
	_bars_container.clip_contents = false

	_setup_box_clip_panel()

	_clip_rect = _bars_container.get_node_or_null("ClipRect") as Control
	if _clip_rect == null:
		_clip_rect = Control.new()
		_clip_rect.name = "ClipRect"
		_clip_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bars_container.add_child(_clip_rect)
	_clip_rect.clip_contents = true

	_box_style = StyleBoxFlat.new()
	_update_box_styles()

	_bars_container.resized.connect(_on_container_resized)
	visibility_changed.connect(_on_visibility_changed)
	_update_clip_rect()
	_rebuild_boxes()
	_rebuild_bars()

	if is_visible_in_tree():
		reset()


func _exit_tree() -> void:
	_stop_sound_channel_notes(_resolve_midi_player())


func _setup_box_clip_panel() -> void:
	var existing_style := panel_container.get_theme_stylebox("panel")
	if existing_style is StyleBoxFlat:
		var clip_panel := Panel.new()
		clip_panel.name = "BoxClipPanel"
		clip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_panel.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		var mask_style := existing_style.duplicate() as StyleBoxFlat
		mask_style.bg_color = Color.WHITE
		mask_style.border_width_left = 0
		mask_style.border_width_top = 0
		mask_style.border_width_right = 0
		mask_style.border_width_bottom = 0
		clip_panel.add_theme_stylebox_override("panel", mask_style)
		_box_clip_panel = clip_panel
	else:
		var clip_ctrl := Control.new()
		clip_ctrl.name = "BoxClipPanel"
		clip_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_ctrl.clip_contents = true
		_box_clip_panel = clip_ctrl

	_bars_container.add_child(_box_clip_panel)
	_bars_container.move_child(_box_clip_panel, 0)


func set_bpm(value: float) -> void:
	bpm = maxf(value, 1.0)


func reset() -> void:
	_stop_sound_channel_notes(_resolve_midi_player())
	_total_beats = 0.0
	_beat_index = 0
	_update_bars()
	if is_visible_in_tree() and playing:
		_play_beat_sound(0)


func _process(delta: float) -> void:
	if _active_sound_pitch >= 0:
		_note_off_timer -= delta
		if _note_off_timer <= 0.0:
			_release_active_metronome_note()

	if not playing or not is_visible_in_tree():
		return
	if _bars_container == null or _bars_container.size.x <= 0.0:
		return
	if _bars.is_empty():
		_rebuild_bars()
		if _bars.is_empty():
			return

	var next_total_beats := _total_beats + delta * (bpm / 60.0)
	var crossed := floori(next_total_beats) - floori(_total_beats)
	_total_beats = next_total_beats
	for _k in crossed:
		_beat_index += 1
		beat.emit(_beat_index)
	if crossed > 0:
		_play_beat_sound(_beat_index)

	if _total_beats > 10000.0:
		var wrap_unit := maxi(accent_interval, 1) * maxi(box_beats, 1)
		_total_beats -= float(wrap_unit * 1000)

	_update_bars()


func _on_container_resized() -> void:
	_update_clip_rect()
	_rebuild_boxes()
	_rebuild_bars()


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		reset()
	else:
		_stop_sound_channel_notes(_resolve_midi_player())


func _resolve_midi_player() -> MidiPlayer:
	if midi_player != null and is_instance_valid(midi_player):
		return midi_player
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var found := tree.root.find_children("*", "MidiPlayer", true, false)
	if not found.is_empty():
		midi_player = found[0] as MidiPlayer
	return midi_player


func _configure_sound_channel(player: MidiPlayer) -> void:
	if player == null or not player.is_audio_server_inited:
		return
	if sound_channel < 0 or sound_channel >= player.channel_status.size():
		return
	var channel_status := player.channel_status[sound_channel]
	channel_status.program = sound_preset
	channel_status.bank = sound_bank
	channel_status.volume = clampf(db_to_linear(sound_volume_db), 0.0, 1.0)
	channel_status.expression = 1.0
	channel_status.pitch_bend = 0.0
	channel_status.modulation = 0.0
	channel_status.reverb = 0.0
	channel_status.chorus = 0.0
	channel_status.pan = 0.5
	channel_status.hold = false
	player.update_channel_status(channel_status)


func _stop_sound_channel_notes(player: MidiPlayer) -> void:
	_active_sound_pitch = -1
	_note_off_timer = 0.0
	if player == null or not is_instance_valid(player):
		return
	for asp in player.audio_stream_players:
		if asp.channel_number == sound_channel and asp.playing:
			asp.hold = false
			asp.note_stop()
	if sound_channel >= 0 and sound_channel < player.channel_status.size():
		player.channel_status[sound_channel].note_on.clear()


func _play_beat_sound(beat_n: int) -> void:
	if not sound_enabled or not playing or not is_visible_in_tree():
		return
	var player := _resolve_midi_player()
	if player == null or player.bank == null or not player.is_audio_server_inited:
		return

	_configure_sound_channel(player)
	_stop_sound_channel_notes(player)

	var is_accent := accent_interval > 0 and posmod(beat_n, accent_interval) == 0
	var pitch := sound_accent_pitch if is_accent else sound_pitch
	var velocity := sound_accent_velocity if is_accent else sound_velocity

	var event := InputEventMIDI.new()
	event.channel = sound_channel
	event.message = MIDI_MESSAGE_NOTE_ON
	event.pitch = pitch
	event.velocity = velocity
	player.receive_raw_midi_message(event)

	_active_sound_pitch = pitch
	_note_off_timer = minf(sound_note_duration, (60.0 / maxf(bpm, 1.0)) * 0.5)


func _release_active_metronome_note() -> void:
	if _active_sound_pitch < 0:
		return
	var pitch_to_release := _active_sound_pitch
	_active_sound_pitch = -1
	_note_off_timer = 0.0

	var player := _resolve_midi_player()
	if player == null or not player.is_audio_server_inited:
		return
	if sound_channel < 0 or sound_channel >= player.channel_status.size():
		return

	var event := InputEventMIDI.new()
	event.channel = sound_channel
	event.message = MIDI_MESSAGE_NOTE_OFF
	event.pitch = pitch_to_release
	event.velocity = 0
	player.receive_raw_midi_message(event)


func _get_max_overhang() -> float:
	var pulse_base := maxf(grow_extend, 0.0) if pulses_enabled else 0.0
	var standard_max := maxf(bar_vertical_extend, 0.0) + pulse_base
	if accent_interval <= 0:
		return standard_max
	var max_mult := maxf(1.0, accent_grow_multiplier)
	var accent_max := maxf(bar_vertical_extend + accent_vertical_extend, 0.0) + pulse_base * max_mult
	return maxf(standard_max, accent_max)


func _update_clip_rect() -> void:
	if _bars_container == null:
		return
	if _box_clip_panel != null:
		_box_clip_panel.position = Vector2.ZERO
		_box_clip_panel.size = _bars_container.size
	if _clip_rect != null:
		var overhang := _get_max_overhang()
		_clip_rect.position = Vector2(0.0, -overhang)
		_clip_rect.size = Vector2(_bars_container.size.x, _bars_container.size.y + overhang * 2.0)


func _update_box_styles() -> void:
	if _box_style == null:
		return
	_box_style.bg_color = box_color
	_box_style.corner_radius_top_left = box_corner_radius
	_box_style.corner_radius_top_right = box_corner_radius
	_box_style.corner_radius_bottom_right = box_corner_radius
	_box_style.corner_radius_bottom_left = box_corner_radius
	_box_style.border_width_left = box_border_width
	_box_style.border_width_top = box_border_width
	_box_style.border_width_right = box_border_width
	_box_style.border_width_bottom = box_border_width
	_box_style.border_color = box_border_color


func _rebuild_boxes() -> void:
	if _bars_container == null or _box_clip_panel == null:
		return

	if not box_enabled:
		for box in _boxes:
			box.queue_free()
		_boxes.clear()
		return

	var width := _bars_container.size.x
	if width <= 0.0:
		return

	var beat_step := 1.0 / maxf(beats_across_panel, 0.5)
	var measure_span := float(maxi(box_beats, 1)) * beat_step
	var needed_boxes := maxi(1, ceili(1.0 / measure_span) + 2)

	while _boxes.size() < needed_boxes:
		var box := Panel.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_stylebox_override("panel", _box_style)
		_box_clip_panel.add_child(box)
		_boxes.append(box)

	while _boxes.size() > needed_boxes:
		var extra_box: Panel = _boxes.pop_back()
		extra_box.queue_free()

	_update_boxes()


func _rebuild_bars() -> void:
	if _bars_container == null or _clip_rect == null:
		return

	var width := _bars_container.size.x
	if width <= 0.0:
		return

	var beat_step := 1.0 / maxf(beats_across_panel, 0.5)
	var max_mult := maxf(1.0, accent_grow_multiplier) if accent_interval > 0 else 1.0
	var extra_w := grow_extra_width * max_mult if pulses_enabled else 0.0
	var max_width := maxf(bar_width, accent_bar_width) + extra_w
	var edge_margin := (max_width * 0.5) / width
	var needed_bars := maxi(1, ceili((1.0 + 2.0 * edge_margin) / beat_step) + 1)

	while _bars.size() < needed_bars:
		var bar := ColorRect.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.color = bar_color
		_clip_rect.add_child(bar)
		_bars.append(bar)

	while _bars.size() > needed_bars:
		var extra_bar: ColorRect = _bars.pop_back()
		extra_bar.queue_free()

	_update_bars()


func _update_boxes() -> void:
	if _bars_container == null or not box_enabled or _boxes.is_empty():
		return

	var width := _bars_container.size.x
	var height := _bars_container.size.y
	if width <= 0.0 or height <= 0.0:
		return

	var beat_step := 1.0 / maxf(beats_across_panel, 0.5)
	var beats_per_box := maxi(box_beats, 1)
	var newest_measure := floori((_total_beats + beat_position / beat_step) / float(beats_per_box))
	var box_y := minf(box_vertical_margin, height * 0.5)
	var box_h := maxf(height - box_y * 2.0, 0.0)
	var half_gap := box_gap * 0.5

	for i in _boxes.size():
		var box := _boxes[i]
		var m := newest_measure - i
		var left_beat := m * beats_per_box
		var right_beat := (m + 1) * beats_per_box

		var left_progress := beat_position + (_total_beats - float(left_beat)) * beat_step
		var right_progress := beat_position + (_total_beats - float(right_beat)) * beat_step

		var left_x := width * (1.0 - left_progress) + half_gap
		var right_x := width * (1.0 - right_progress) - half_gap
		box.position = Vector2(left_x, box_y)
		box.size = Vector2(maxf(right_x - left_x, 0.0), box_h)


func _update_bars() -> void:
	_update_boxes()

	if _bars_container == null or _clip_rect == null or _bars.is_empty():
		return

	var width := _bars_container.size.x
	var height := _bars_container.size.y
	if width <= 0.0:
		return

	var beat_step := 1.0 / maxf(beats_across_panel, 0.5)
	var beats_per_sec := bpm / 60.0
	var max_mult := maxf(1.0, accent_grow_multiplier) if accent_interval > 0 else 1.0
	var max_overhang := _get_max_overhang()
	var extra_w := grow_extra_width * max_mult if pulses_enabled else 0.0
	var max_width := maxf(bar_width, accent_bar_width) + extra_w
	var edge_margin := (max_width * 0.5) / width
	var min_progress := -edge_margin
	var newest_beat := floori(_total_beats + (beat_position - min_progress) / beat_step)

	for i in _bars.size():
		var bar := _bars[i]
		var beat_n := newest_beat - i
		var progress := beat_position + (_total_beats - float(beat_n)) * beat_step
		var center_x := width * (1.0 - progress)

		var grow_t := 0.0
		if pulses_enabled:
			var seconds_past := (progress - beat_position) / (beat_step * beats_per_sec)
			grow_t = _compute_grow_amount(seconds_past)

		var is_accent := accent_interval > 0 and posmod(beat_n, accent_interval) == 0
		var base_w := accent_bar_width if is_accent else bar_width
		var base_extend := bar_vertical_extend + (accent_vertical_extend if is_accent else 0.0)
		var mult := accent_grow_multiplier if is_accent else 1.0
		var pulse_extend := grow_extend * mult * grow_t if pulses_enabled else 0.0
		var total_extend := base_extend + pulse_extend
		var w := base_w + (grow_extra_width * mult * grow_t if pulses_enabled else 0.0)
		var h := maxf(height + total_extend * 2.0, 0.0)
		var y := max_overhang + (height - h) * 0.5

		bar.position = Vector2(center_x - w * 0.5, y)
		bar.size = Vector2(w, h)

		var c := accent_color if is_accent else bar_color
		c.a *= _compute_bar_alpha(progress)
		bar.color = c


func _compute_grow_amount(seconds_past: float) -> float:
	if seconds_past < 0.0:
		return 0.0
	if grow_attack_time > 0.0 and seconds_past < grow_attack_time:
		var t := seconds_past / grow_attack_time
		return 1.0 - pow(1.0 - t, 3.0)
	var after_attack := seconds_past - grow_attack_time
	if grow_decay_time > 0.0 and after_attack < grow_decay_time:
		var t := after_attack / grow_decay_time
		return pow(1.0 - t, 2.0)
	return 0.0


func _compute_bar_alpha(progress: float) -> float:
	var alpha := 1.0
	if fade_in_end > fade_in_start:
		var in_t := clampf((progress - fade_in_start) / (fade_in_end - fade_in_start), 0.0, 1.0)
		alpha *= ease(in_t, fade_in_ease)
	elif progress < fade_in_start:
		alpha = 0.0

	if fade_out_end > fade_out_start:
		var out_t := clampf((progress - fade_out_start) / (fade_out_end - fade_out_start), 0.0, 1.0)
		alpha *= 1.0 - ease(out_t, fade_out_ease)
	elif fade_out_start < 1.0 and progress >= fade_out_end:
		alpha = 0.0

	return alpha
