extends Node

func _ready() -> void:
	var editor_scene := load("res://scenes/editor/GraphEditor.tscn")
	var editor: Node = editor_scene.instantiate()
	add_child(editor)
	GraphRuntime.set_target_scene_root(self)
