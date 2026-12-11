extends PanelContainer

@export_group("Color")
## Color that the panel changes to when a raw midi event occurs.
@export var interact_color: Color = Color.WHITE

## How long the interact color stays before fading back after note release.
@export_range(0.0, 10.0, 0.01) var color_hold_time: float = 0.0

## How quickly will interact color fade back to base color over time?
@export_range(0.01, 4, 0.01) var fade_time: float = 0.5

@export_group("Slide")
## How many pixels the panel slides upwards when input is read.
@export_range(0.0, 200.0, 1.0) var slide_distance: float = 16.0

## How quickly the panel slides upwards when input is read (0 for instant).
@export_range(0.0, 1.0, 0.01) var slide_up_time: float = 0.08

## How long the panel stays up after note release before sliding back down.
@export_range(0.0, 10.0, 0.01) var slide_hold_time: float = 0.0

## How long it takes for the panel to slide back down to its base position (0 for instant).
@export_range(0.0, 4.0, 0.01) var slide_down_time: float = 0.5

var _panel_style: StyleBoxFlat
var _base_color: Color
var _base_y: float
var _is_pressed: bool = false
var _color_tween: Tween
var _slide_up_tween: Tween
var _slide_down_tween: Tween


func _ready() -> void:
	var existing_style := get_theme_stylebox("panel")
	if existing_style is StyleBoxFlat:
		_panel_style = existing_style.duplicate() as StyleBoxFlat
	else:
		_panel_style = StyleBoxFlat.new()
	add_theme_stylebox_override("panel", _panel_style)
	_base_color = _panel_style.bg_color

	_base_y = position.y
	var parent := get_parent()
	if parent is Container:
		parent.sort_children.connect(_on_parent_sort_children)


func _on_parent_sort_children() -> void:
	_base_y = position.y
	if _is_pressed and (_slide_up_tween == null or not _slide_up_tween.is_running()):
		position.y = _base_y - slide_distance


func _on_raw_midi_event(event: InputEventMIDI) -> void:
	if not is_inside_tree():
		return

	if event.message == MIDI_MESSAGE_NOTE_ON and event.velocity > 0:
		_is_pressed = true

		if _color_tween != null:
			_color_tween.kill()
		_panel_style.bg_color = interact_color

		if _slide_down_tween != null:
			_slide_down_tween.kill()
		if _slide_up_tween != null:
			_slide_up_tween.kill()
		if slide_up_time > 0.0:
			_slide_up_tween = create_tween()
			_slide_up_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_slide_up_tween.tween_property(self, "position:y", _base_y - slide_distance, slide_up_time)
		else:
			position.y = _base_y - slide_distance
	elif event.message == MIDI_MESSAGE_NOTE_OFF or (event.message == MIDI_MESSAGE_NOTE_ON and event.velocity == 0):
		_is_pressed = false

		if _color_tween != null:
			_color_tween.kill()
		_color_tween = create_tween()
		_color_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if color_hold_time > 0.0:
			_color_tween.tween_interval(color_hold_time)
		_color_tween.tween_property(_panel_style, "bg_color", _base_color, maxf(fade_time, 0.01))

		if _slide_down_tween != null:
			_slide_down_tween.kill()
		if _slide_up_tween != null and _slide_up_tween.is_running():
			if not _slide_up_tween.finished.is_connected(_start_slide_down_tween):
				_slide_up_tween.finished.connect(_start_slide_down_tween, CONNECT_ONE_SHOT)
		else:
			_start_slide_down_tween()


func _start_slide_down_tween() -> void:
	if _is_pressed or not is_inside_tree():
		return

	if _slide_down_tween != null:
		_slide_down_tween.kill()

	_slide_down_tween = create_tween()
	_slide_down_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if slide_hold_time > 0.0:
		_slide_down_tween.tween_interval(slide_hold_time)
	if slide_down_time > 0.0:
		_slide_down_tween.tween_property(self, "position:y", _base_y, slide_down_time)
	else:
		_slide_down_tween.tween_callback(func() -> void: position.y = _base_y)
