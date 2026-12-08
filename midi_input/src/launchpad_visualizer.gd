extends Control

@export_node_path("LaunchpadHelper") var helper_path: NodePath = ^"MidiInputHub/LaunchPadMidiController/LaunchpadHelper"

const REGION_COLORS := {
	&"melody": Color(0.12, 0.75, 0.30),
	&"water": Color(0.12, 0.35, 0.90),
	&"humidity": Color(0.68, 0.25, 0.88),
	&"temperature": Color(0.90, 0.20, 0.12),
	&"reserved": Color(0.20, 0.20, 0.22),
}

var _buttons: Dictionary = {}
var _base_colors: Dictionary = {}


func _ready() -> void:
	var helper := get_node_or_null(helper_path) as LaunchpadHelper
	if helper == null:
		push_error("Visualizer needs a LaunchpadHelper.")
		return

	_build_grid(helper)
	helper.pad_event.connect(_on_pad_event)


func _build_grid(helper: LaunchpadHelper) -> void:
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

	var grid := GridContainer.new()
	grid.columns = 8
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	stack.add_child(grid)

	for row in range(7, -1, -1):
		for column in range(8):
			var pitch := (row + 1) * 10 + column + 1
			var region := helper.region_for_cell(Vector2i(column, row))
			var color: Color = REGION_COLORS.get(region, Color.DIM_GRAY)

			var pad := Button.new()
			pad.text = _pad_label(row, column, region)
			pad.custom_minimum_size = Vector2(64, 54)
			pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
			pad.focus_mode = Control.FOCUS_NONE
			pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pad.modulate = color
			grid.add_child(pad)

			_buttons[pitch] = pad
			_base_colors[pitch] = color


func _pad_label(row: int, column: int, region: StringName) -> String:
	if row <= 1:
		return str(column + 1)

	match region:
		&"water":
			return "W"
		&"humidity":
			return "H"
		&"temperature":
			return "T"
		&"reserved":
			return "S"
		_:
			return ""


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

	pad.modulate = Color.WHITE if pressed else _base_colors[pitch]
