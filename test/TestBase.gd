## Shared helpers for test scenes.
extends Node

var _label: Label

func _setup_label() -> void:
	if _is_editor_context():
		return
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	add_child(_label)
	_label.text = ""

func _log(msg: String) -> void:
	print(msg)
	if _label:
		_label.text += msg + "\n"

## GraphRuntime уже печатает warning/error через print() — эти методы не нужны,
## оставлены для совместимости с тестами, которые их подключают.
func _on_warning(_graph_id: String, _msg: String) -> void:
	pass

func _on_error(_graph_id: String, _msg: String) -> void:
	pass

# ── Graph building helpers ────────────────────────────────

func _node(id: String, type: String, x: float, y: float, props: Dictionary, trace := false) -> Dictionary:
	return {
		"id": id, "type": type,
		"position": {"x": x, "y": y},
		"properties": props,
		"trace": trace
	}

func _conn(from_id: String, from_slot: int, to_id: String, to_slot: int) -> Dictionary:
	return {"from_node_id": from_id, "from_slot": from_slot,
			"to_node_id": to_id, "to_slot": to_slot}

func _make_graph(name: String, nodes: Array, connections: Array) -> Dictionary:
	return {
		"schema_version": 1,
		"id": GraphLoader.new_graph_id(),
		"name": name,
		"nodes": nodes,
		"connections": connections,
		"viewport": {"scroll_x": 0.0, "scroll_y": 0.0, "zoom": 1.0}
	}

func _is_editor_context() -> bool:
	return has_meta("_editor_context")

func _save_and_run(graph: Dictionary) -> void:
	GraphLoader.save_graph(graph)
	if not _is_editor_context():
		GraphRuntime.run(graph["id"])
