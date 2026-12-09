# Generic slide/fade-in transition for any Control when it becomes visible in the tree.
extends Control

## Optional target Control to animate. Leave empty to animate this node itself.
@export var target: Control

@export_group("Transition")
## Starting offset_transform_position relative to rest when shown.
@export var slide_in_offset: Vector2 = Vector2(0.0, 48.0)

## How long the slide/fade-in transition takes (0 for instant).
@export_range(0.0, 2.0, 0.01) var duration: float = 0.35

## Delay before starting the transition after becoming visible.
@export_range(0.0, 5.0, 0.01) var delay: float = 0.0

## Fade modulate alpha alongside the slide transition.
@export var fade: bool = true

## Tween curve used for the transition.
@export var transition_type: Tween.TransitionType = Tween.TRANS_CUBIC

## Easing used for the transition.
@export var ease_type: Tween.EaseType = Tween.EASE_OUT

## Play the transition on startup if already visible in the tree.
@export var animate_on_ready: bool = false

var _base_offset_position: Vector2
var _base_alpha: float = 1.0
var _was_visible: bool = false
var _tween: Tween


func _ready() -> void:
	var node := _get_target()
	node.offset_transform_enabled = true
	_base_offset_position = node.offset_transform_position
	_base_alpha = node.modulate.a

	node.visibility_changed.connect(_on_target_visibility_changed)
	_was_visible = node.is_visible_in_tree()
	if _was_visible and animate_on_ready:
		play_in()


func _get_target() -> Control:
	return target if target != null else self


func _on_target_visibility_changed() -> void:
	var node := _get_target()
	var now_visible := node.is_visible_in_tree()
	if now_visible == _was_visible:
		return
	_was_visible = now_visible

	if now_visible:
		play_in()
	else:
		reset_to_rest()


func play_in() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null

	var node := _get_target()
	if not node.is_inside_tree():
		return

	if duration <= 0.0 and delay <= 0.0:
		node.offset_transform_position = _base_offset_position
		node.modulate.a = _base_alpha
		return

	node.offset_transform_position = _base_offset_position + slide_in_offset
	if fade:
		node.modulate.a = 0.0
	else:
		node.modulate.a = _base_alpha

	_tween = create_tween()
	if delay > 0.0:
		_tween.tween_interval(delay)

	var anim_duration := maxf(duration, 0.001)
	_tween.tween_property(node, "offset_transform_position", _base_offset_position, anim_duration).set_trans(transition_type).set_ease(ease_type)
	if fade:
		_tween.parallel().tween_property(node, "modulate:a", _base_alpha, anim_duration).set_trans(transition_type).set_ease(ease_type)


func reset_to_rest() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null

	var node := _get_target()
	node.offset_transform_position = _base_offset_position
	node.modulate.a = _base_alpha
