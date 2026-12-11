extends Node3D

signal transition_started(target_anchor: Node3D)
signal transition_finished(target_anchor: Node3D)

const PLANETOID_SCRIPT := preload("res://src/Planetoids/planetoid.gd")
const TRANSITION_ANIMATION := &"anchor_transition"
const SCREENSHOT_DIRECTORY := "res://recordings"

## Automatically apply the current StateManager state after the scene finishes readying.
@export var sync_state_on_ready: bool = true

@export_group("Rig Nodes")
@export var path: Path3D
@export var animation_player: AnimationPlayer
@export var path_follow: PathFollow3D
@export var camera: Camera3D

@export_group("Screenshot")
@export var screenshot_size := Vector2i(3000, 4500)

var planetoids: Array[Node3D] = []
var anchors: Array[Node3D] = []
var galaxy_anchor: Node3D = null
var active_planetoid_index: int = 0
var current_anchor_index: int = -1
var current_anchor: Node3D = null

var _is_transitioning: bool = false
var _target_anchor: Node3D = null
var _start_rotation: Quaternion = Quaternion.IDENTITY
var _rotation_tween: Tween = null
var _is_capturing_screenshot: bool = false


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey \
			and event.keycode == KEY_F12 \
			and event.pressed \
			and not event.echo:
		take_screenshot()


func take_screenshot() -> void:
	if Engine.is_editor_hint():
		push_warning("Run the scene and press F12 to capture the runtime camera.")
		return
	if camera == null or not is_instance_valid(camera):
		push_error("CameraRig: No camera is assigned.")
		return
	if _is_capturing_screenshot:
		return

	var scene_root := get_tree().current_scene
	if scene_root == null:
		push_error("CameraRig: Cannot capture because there is no current scene.")
		return

	_is_capturing_screenshot = true
	var source_viewport := camera.get_viewport()
	var capture_viewport := SubViewport.new()
	capture_viewport.size = screenshot_size
	capture_viewport.world_3d = source_viewport.world_3d
	capture_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	scene_root.add_child(capture_viewport)

	var capture_camera := camera.duplicate() as Camera3D
	capture_camera.set_script(null)
	capture_viewport.add_child(capture_camera)
	capture_camera.global_transform = camera.global_transform
	capture_camera.keep_aspect = Camera3D.KEEP_WIDTH
	capture_camera.make_current()

	# Reuse the scene's screen effect without copying its UI layer.
	var source_effect := scene_root.find_child("PostProccesingShader", true, false) as ColorRect
	if source_effect != null and source_effect.material != null:
		var effect_layer := CanvasLayer.new()
		capture_viewport.add_child(effect_layer)
		var effect_rect := ColorRect.new()
		effect_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		effect_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		effect_rect.material = source_effect.material.duplicate() as Material
		effect_layer.add_child(effect_rect)

	# Allow the viewport to render the camera and its post-processing overlay.
	await RenderingServer.frame_post_draw
	var image := capture_viewport.get_texture().get_image()
	var screenshot_path := _next_screenshot_path()
	var error := image.save_png(screenshot_path)
	capture_viewport.queue_free()
	_is_capturing_screenshot = false

	if error != OK:
		push_error("Could not save screenshot to %s (error %d)." % [screenshot_path, error])
	else:
		print("Screenshot saved to: ", screenshot_path)


func _next_screenshot_path() -> String:
	var index := 1
	var screenshot_path := "%s/pic%d.png" % [SCREENSHOT_DIRECTORY, index]
	while FileAccess.file_exists(screenshot_path):
		index += 1
		screenshot_path = "%s/pic%d.png" % [SCREENSHOT_DIRECTORY, index]
	return screenshot_path


func _ready() -> void:
	if path == null or path_follow == null or camera == null:
		push_error("CameraRig: Assign path, path_follow, and camera in the inspector.")
		return

	# Keep PathFollow3D from overriding rotation with the curve tangent so we can
	# match the target anchor's viewing angle directly.
	path_follow.rotation_mode = PathFollow3D.ROTATION_NONE
	path_follow.loop = false

	if animation_player != null and not animation_player.animation_finished.is_connected(_on_animation_finished):
		animation_player.animation_finished.connect(_on_animation_finished)

	if not StateManager.change_state.is_connected(_on_state_changed):
		StateManager.change_state.connect(_on_state_changed)

	# Defer so all sibling Planetoids in main_scene.tscn have finished _ready() first.
	_initialize_anchors.call_deferred()


func _initialize_anchors() -> void:
	refresh_planetoids()
	var manager := get_parent().get_node_or_null(^"PlanetoidManager") as PlanetoidManager if get_parent() != null else null
	if manager != null and manager.is_initial_loading:
		if not manager.initial_load_finished.is_connected(_on_planetoid_manager_loaded):
			manager.initial_load_finished.connect(_on_planetoid_manager_loaded)
		if sync_state_on_ready and StateManager.state == StateManager.curr_state.Galaxy and is_instance_valid(galaxy_anchor):
			transition_to_anchor(galaxy_anchor, true)
		return
	if sync_state_on_ready:
		_apply_state(StateManager.state, true)


func _on_planetoid_manager_loaded() -> void:
	refresh_planetoids()
	if sync_state_on_ready:
		_apply_state(StateManager.state, true)


func _on_state_changed(new_state: StateManager.curr_state) -> void:
	# deferred: PlanetoidManager picks the active planet on the same signal; let it go first
	_apply_state.call_deferred(new_state, false)


func _apply_state(target_state: StateManager.curr_state, instant: bool) -> void:
	match target_state:
		StateManager.curr_state.Galaxy:
			if not is_instance_valid(galaxy_anchor):
				refresh_planetoids()
			transition_to_anchor(galaxy_anchor, instant)
		StateManager.curr_state.Prepare, StateManager.curr_state.Attract:
			_transition_to_focus(&"IdleAnchor", instant, true)
		StateManager.curr_state.Finished:
			_transition_to_focus(&"IdleAnchor", instant)
		StateManager.curr_state.Terraforming:
			_transition_to_focus(&"PassAnchor", instant)

## Flies to the planet PlanetoidManager wants shown (next planet in Prepare), else the old index.
func _transition_to_focus(anchor_name: StringName, instant: bool, next_player: bool = false) -> void:
	refresh_planetoids() # new planets may have been spawned since the last time
	var manager := get_parent().get_node_or_null(^"PlanetoidManager") as PlanetoidManager
	var target: Node3D = null
	if manager != null:
		target = manager.get_next_planetoid() if next_player else manager.get_focus_planetoid()
	var index := planetoids.find(target)
	transition_to_planetoid(index if index != -1 else active_planetoid_index, anchor_name, instant)

func _process(_delta: float) -> void:
	if not _is_transitioning and is_instance_valid(current_anchor) and path_follow != null and camera != null:
		path_follow.global_position = current_anchor.global_position
		camera.global_basis = Basis(current_anchor.global_basis.get_rotation_quaternion())
		return
	if not _is_transitioning or not is_instance_valid(_target_anchor):
		return
	if path == null or path_follow == null or camera == null:
		return

	# Keep the path destination synced in case the target anchor moves during the transition.
	if path.curve != null and path.curve.point_count >= 2:
		path.curve.set_point_position(1, path.to_local(_target_anchor.global_position))

	var t: float = clampf(path_follow.progress_ratio, 0.0, 1.0)
	var target_rotation := _target_anchor.global_basis.get_rotation_quaternion()
	var blended_rotation := _start_rotation.slerp(target_rotation, t)
	camera.global_basis = Basis(blended_rotation)


## Scans the parent (e.g., Main in main_scene.tscn) for Planetoid nodes, their Anchor Node3Ds, and GalaxyAnchor.
func refresh_planetoids() -> void:
	planetoids.clear()
	anchors.clear()
	galaxy_anchor = null

	var root := get_parent()
	if root == null:
		return

	galaxy_anchor = root.get_node_or_null(^"GalaxyAnchor") as Node3D

	for child in root.get_children():
		if _is_planetoid(child):
			var planetoid := child as Node3D
			planetoids.append(planetoid)
			for anchor in get_anchors_in_planetoid(planetoid):
				anchors.append(anchor)
				
	var manager := root.get_node_or_null(^"PlanetoidManager")
	if manager != null:
		for child in manager.get_children():
			if _is_planetoid(child):
				var planetoid := child as Node3D
				planetoids.append(planetoid)
				for anchor in get_anchors_in_planetoid(planetoid):
					anchors.append(anchor)


## Returns all Anchor Node3Ds inside a planetoid instance.
func get_anchors_in_planetoid(planetoid: Node3D) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if planetoid == null:
		return found

	for child in planetoid.get_children():
		if _is_anchor_node(child, planetoid):
			found.append(child as Node3D)

	return found


## Transitions the camera to a specific Anchor Node3D (matching both position and rotation).
func transition_to_anchor(target_anchor: Node3D, instant: bool = false) -> void:
	if path == null or path_follow == null or camera == null:
		push_error("CameraRig: Cannot transition because path, path_follow, or camera is not assigned.")
		return
	if target_anchor == null or not is_instance_valid(target_anchor):
		push_warning("CameraRig: Cannot transition to an invalid anchor.")
		return

	var anchor_idx := anchors.find(target_anchor)
	if anchor_idx != -1:
		current_anchor_index = anchor_idx

	_target_anchor = target_anchor
	var target_rotation := target_anchor.global_basis.get_rotation_quaternion()

	if _rotation_tween != null:
		_rotation_tween.kill()
		_rotation_tween = null

	var has_anim := animation_player != null and animation_player.has_animation(TRANSITION_ANIMATION)
	if instant or not has_anim:
		if animation_player != null:
			animation_player.stop()
		_is_transitioning = false
		path_follow.global_position = target_anchor.global_position
		camera.position = Vector3.ZERO
		camera.global_basis = Basis(target_rotation)
		current_anchor = target_anchor
		transition_finished.emit(target_anchor)
		return

	var start_position := camera.global_position
	_start_rotation = camera.global_basis.get_rotation_quaternion()

	animation_player.stop()

	# Avoid setting progress_ratio on a zero-length curve when already at the target position.
	if start_position.is_equal_approx(target_anchor.global_position):
		_is_transitioning = false
		path_follow.global_position = target_anchor.global_position
		camera.position = Vector3.ZERO
		if _start_rotation.is_equal_approx(target_rotation):
			camera.global_basis = Basis(target_rotation)
			current_anchor = target_anchor
			transition_finished.emit(target_anchor)
			return

		transition_started.emit(target_anchor)
		var duration := animation_player.get_animation(TRANSITION_ANIMATION).length
		_rotation_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_rotation_tween.tween_method(_apply_slerped_rotation, 0.0, 1.0, duration)
		_rotation_tween.finished.connect(_finish_anchor_snap)
		return

	_set_path_points(start_position, target_anchor.global_position)
	path_follow.progress_ratio = 0.0
	camera.position = Vector3.ZERO
	camera.global_basis = Basis(_start_rotation)

	_is_transitioning = true
	transition_started.emit(target_anchor)
	animation_player.play(TRANSITION_ANIMATION)


## Transitions to an anchor by its index in the collected anchors array.
func transition_to_index(index: int, instant: bool = false) -> void:
	if anchors.is_empty():
		push_warning("CameraRig: No planetoid anchors found.")
		return

	var wrapped_index := posmod(index, anchors.size())
	current_anchor_index = wrapped_index
	transition_to_anchor(anchors[wrapped_index], instant)


## Transitions to the next collected anchor point.
func next_anchor(instant: bool = false) -> void:
	if anchors.is_empty():
		return
	transition_to_index(current_anchor_index + 1, instant)


## Transitions to the previous collected anchor point.
func previous_anchor(instant: bool = false) -> void:
	if anchors.is_empty():
		return
	transition_to_index(current_anchor_index - 1, instant)


## Transitions to a named anchor (e.g. "PassAnchor" or "IdleAnchor") on a specific planetoid index.
func transition_to_planetoid(planetoid_index: int, anchor_name: StringName = &"PassAnchor", instant: bool = false) -> void:
	if planetoid_index < 0 or planetoid_index >= planetoids.size():
		push_warning("CameraRig: Planetoid index %d out of range." % planetoid_index)
		return

	active_planetoid_index = planetoid_index
	var planetoid := planetoids[planetoid_index]
	for anchor in get_anchors_in_planetoid(planetoid):
		if anchor.name == anchor_name:
			transition_to_anchor(anchor, instant)
			return

	push_warning("CameraRig: Anchor '%s' not found in planetoid '%s'." % [anchor_name, planetoid.name])


func _apply_slerped_rotation(t: float) -> void:
	if not is_instance_valid(_target_anchor) or camera == null:
		return
	var target_rotation := _target_anchor.global_basis.get_rotation_quaternion()
	camera.global_basis = Basis(_start_rotation.slerp(target_rotation, t))


func _finish_anchor_snap() -> void:
	if is_instance_valid(_target_anchor) and path_follow != null and camera != null:
		if path != null and path.curve != null and path.curve.get_baked_length() > 0.0:
			path_follow.progress_ratio = 1.0
		path_follow.global_position = _target_anchor.global_position
		camera.position = Vector3.ZERO
		camera.global_basis = Basis(_target_anchor.global_basis.get_rotation_quaternion())
		current_anchor = _target_anchor
		transition_finished.emit(_target_anchor)


func _set_path_points(start_global: Vector3, end_global: Vector3) -> void:
	var curve := Curve3D.new()
	curve.add_point(path.to_local(start_global))
	curve.add_point(path.to_local(end_global))
	path.curve = curve


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name != TRANSITION_ANIMATION:
		return

	_is_transitioning = false
	_finish_anchor_snap()


func _is_planetoid(node: Node) -> bool:
	if not (node is Node3D):
		return false
	if is_instance_of(node, PLANETOID_SCRIPT):
		return true
	return node.scene_file_path.ends_with("planetoid.tscn")


func _is_anchor_node(node: Node, planetoid: Node3D) -> bool:
	if not (node is Node3D):
		return false
	if node == planetoid.get("anchor_node"):
		return true
	return node.get_class() == "Node3D" and node.name.ends_with("Anchor")
