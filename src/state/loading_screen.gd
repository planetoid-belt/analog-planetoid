class_name LoadingScreen
extends Control
## Full-screen startup overlay that hides initial planetoid spawning, map loading, and camera snapping.

signal loading_finished

@export var planetoid_manager: PlanetoidManager
## Minimum time the loading screen stays visible so fast startups don't flash for one frame.
@export_range(0.0, 3.0, 0.05) var min_display_seconds := 0.45
## Fade-out duration once loading completes.
@export_range(0.0, 2.0, 0.05) var fade_out_duration := 0.45
## Extra frames to wait after initial_load_finished so camera snap & GPU uploads settle behind the curtain.
@export_range(0, 10) var settle_frames := 2

@export_group("UI")
@export var status_label: Label
@export var progress_bar: ProgressBar

var _elapsed := 0.0
var _target_progress := 0.0
var _display_progress := 0.0
var _base_status := "Preparing galaxy"
var _load_completed := false
var _settle_frames_remaining := 0
var _fading_out := false


func _ready() -> void:
	visible = true
	modulate.a = 1.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	_settle_frames_remaining = settle_frames

	if status_label == null:
		status_label = get_node_or_null("%StatusLabel") as Label
	if progress_bar == null:
		progress_bar = get_node_or_null("%ProgressBar") as ProgressBar
	if progress_bar != null:
		progress_bar.min_value = 0.0
		progress_bar.max_value = 1.0
		progress_bar.value = 0.0

	if planetoid_manager == null:
		planetoid_manager = _find_planetoid_manager()

	if planetoid_manager != null:
		if not planetoid_manager.initial_load_started.is_connected(_on_initial_load_started):
			planetoid_manager.initial_load_started.connect(_on_initial_load_started)
		if not planetoid_manager.initial_load_progress.is_connected(_on_initial_load_progress):
			planetoid_manager.initial_load_progress.connect(_on_initial_load_progress)
		if not planetoid_manager.initial_load_finished.is_connected(_on_initial_load_finished):
			planetoid_manager.initial_load_finished.connect(_on_initial_load_finished)

		if planetoid_manager.has_finished_initial_load:
			_on_initial_load_finished()
	else:
		_on_initial_load_finished()


func _process(delta: float) -> void:
	if _fading_out:
		return

	_elapsed += delta
	_display_progress = move_toward(_display_progress, _target_progress, maxf(delta * 2.5, absf(_target_progress - _display_progress) * delta * 10.0))
	if progress_bar != null:
		progress_bar.value = _display_progress

	if status_label != null:
		var dot_count := int(floor(_elapsed * 3.0)) % 4
		status_label.text = _base_status + ".".repeat(dot_count)

	if _load_completed and _display_progress >= 0.99 and _elapsed >= min_display_seconds:
		if _settle_frames_remaining > 0:
			_settle_frames_remaining -= 1
			return
		_start_fade_out()


func _on_initial_load_started(total_steps: int) -> void:
	_load_completed = false
	_target_progress = 0.05 if total_steps > 0 else 1.0
	_base_status = "Loading planetoids (0 / %d)" % total_steps if total_steps > 1 else "Preparing galaxy"


func _on_initial_load_progress(completed_steps: int, total_steps: int) -> void:
	if total_steps > 0:
		_target_progress = clampf(float(completed_steps) / float(total_steps), 0.05, 1.0)
	if total_steps > 1:
		_base_status = "Loading planetoids (%d / %d)" % [completed_steps, total_steps]
	else:
		_base_status = "Preparing galaxy"


func _on_initial_load_finished() -> void:
	_load_completed = true
	_target_progress = 1.0
	_base_status = "Entering galaxy"


func _start_fade_out() -> void:
	if _fading_out:
		return
	_fading_out = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if progress_bar != null:
		progress_bar.value = 1.0

	if fade_out_duration <= 0.0:
		_finish_fade_out()
		return

	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, fade_out_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.finished.connect(_finish_fade_out, CONNECT_ONE_SHOT)


func _finish_fade_out() -> void:
	visible = false
	set_process(false)
	loading_finished.emit()


func _find_planetoid_manager() -> PlanetoidManager:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.find_child("PlanetoidManager", true, false) as PlanetoidManager
