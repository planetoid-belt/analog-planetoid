extends Control

@export_node_path("LaunchpadHelper") var helper_path: NodePath = ^"MidiInputHub/MidiController/LaunchpadHelper"

const PRESSED_WHITE_VELOCITY := 3
const PREVIEW_CHANGE_SPEED := 0.4
const MIN_VELOCITY_SCALE := 0.25

const LAUNCHPAD_PALETTE := {
	0: Color("#000000"),
	3: Color("#FFFFFF"),
	8: Color("#FFC266"),
	9: Color("#FF9900"),
	13: Color("#FFFF00"),
	40: Color("#4186FF"),
	41: Color("#0050FF"),
	45: Color("#0000FF"),
	48: Color("#8347FF"),
	49: Color("#5000FF"),
	60: Color("#FF1900"),
	67: Color("#0000FF"),
	69: Color("#1B00D2"),
	72: Color("#FF0A00"),
	73: Color("#BAFD00"),
	79: Color("#001BFE"),
	86: Color("#65FD00"),
	87: Color("#00FD00"),
	88: Color("#00FD00"),
	90: Color("#00FCCA"),
	106: Color("#AC0400"),
	109: Color("#FFE100"),
	126: Color("#FFAD33"),
}

var _helper: LaunchpadHelper
var _buttons: Dictionary = {}
var _base_colors: Dictionary = {}
var _pressed_pitches: Dictionary = {}
var _water_notes: Dictionary = {}
var _water_slider: HSlider
var _water_label: Label
var _water_level := 0.5
var _updating_slider := false


func _ready() -> void:
	_helper = get_node_or_null(helper_path) as LaunchpadHelper
	if _helper == null:
		push_error("Visualizer needs a LaunchpadHelper.")
		return

	_build_grid()
	_helper.pad_event.connect(_on_pad_event)
	_helper.water_level_pad_event.connect(_on_water_level_pad_event)
	_refresh_grid()


func _process(delta: float) -> void:
	if _water_notes.is_empty():
		return

	var note_id: StringName = _water_notes.keys()[-1]
	var note: Dictionary = _water_notes[note_id]
	var next_level := move_toward(
		_water_level,
		float(note["target"]),
		PREVIEW_CHANGE_SPEED * float(note["strength"]) * delta
	)

	if not is_equal_approx(next_level, _water_level):
		_set_water_level(next_level)


func _build_grid() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var stack := VBoxContainer.new()
	margin.add_child(stack)

	var title := Label.new()
	title.text = "Launchpad input monitor"
	stack.add_child(title)

	_water_label = Label.new()
	stack.add_child(_water_label)

	_water_slider = HSlider.new()
	_water_slider.min_value = 0.0
	_water_slider.max_value = 1.0
	_water_slider.step = 0.01
	_water_slider.value = _water_level
	_water_slider.value_changed.connect(_on_water_slider_changed)
	stack.add_child(_water_slider)

	var grid := GridContainer.new()
	grid.columns = 8
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	stack.add_child(grid)

	for row in range(7, -1, -1):
		for column in range(8):
			var pitch := (row + 1) * 10 + column + 1
			var cell := Vector2i(column, row)
			var region := _helper.region_for_cell(cell)

			var pad := Button.new()
			pad.text = _pad_label(row, column, region)
			pad.custom_minimum_size = Vector2(64, 54)
			pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
			pad.focus_mode = Control.FOCUS_NONE
			pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
			grid.add_child(pad)

			_buttons[pitch] = pad

	_set_water_level(_water_level)


func _pad_label(row: int, column: int, region: StringName) -> String:
	if column <= 1 or column >= 6:
		return str(row + 1)

	match region:
		&"water":
			return "W"
		&"humidity":
			return "H"
		&"temperature":
			return "T"
		_:
			return ""


func _refresh_grid() -> void:
	for pitch in _buttons:
		var row: int = floori(float(pitch) / 10.0) - 1
		var column: int = int(pitch) % 10 - 1
		var cell := Vector2i(column, row)
		var velocity := _helper.velocity_for_cell(cell, _water_level)
		var color: Color = LAUNCHPAD_PALETTE.get(velocity, Color.MAGENTA)

		_base_colors[pitch] = color
		if not _pressed_pitches.has(pitch):
			(_buttons[pitch] as Button).modulate = color


func _on_pad_event(
	region: StringName,
	pitch: int,
	column: int,
	pressed: bool,
	velocity: int,
	note_id: StringName
) -> void:
	var pad := _buttons.get(pitch) as Button
	if pad == null:
		return

	if pressed:
		_pressed_pitches[pitch] = true
		pad.modulate = LAUNCHPAD_PALETTE[PRESSED_WHITE_VELOCITY]
	else:
		_pressed_pitches.erase(pitch)
		pad.modulate = _base_colors.get(pitch, Color.BLACK)


func _on_water_level_pad_event(
	target: float,
	velocity: int,
	note_down: bool,
	note_id: StringName
) -> void:
	if note_down:
		_water_notes.erase(note_id)
		_water_notes[note_id] = {
			"target": target,
			"strength": maxf(float(velocity) / 127.0, MIN_VELOCITY_SCALE),
		}
	else:
		_water_notes.erase(note_id)


func _on_water_slider_changed(value: float) -> void:
	if _updating_slider:
		return

	_water_notes.clear()
	_set_water_level(value)


func _set_water_level(value: float) -> void:
	_water_level = clampf(value, 0.0, 1.0)

	_updating_slider = true
	if _water_slider != null:
		_water_slider.value = _water_level
	_updating_slider = false

	if _water_label != null:
		_water_label.text = "Water level preview: %.2f" % _water_level

	_refresh_grid()
