extends Node


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if "visible" in self:
		set("visible", false)
