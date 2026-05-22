## Test 01 — Math + VariableSet + CallExternal
##
## Graph:  Const(5) ─┐
##                   ├─ Math(+) ──► VariableSet("result") ──► CallExternal(".", "show_result")
##         Const(3) ─┘                                         arg0 = VariableGet("result")
## Start ────────────────────────────────────────────────────────────────────────────────────►
extends "res://test/TestBase.gd"

func _ready() -> void:
	GraphRuntime.set_target_scene_root(self)
	GraphRuntime.graph_warning.connect(_on_warning)
	GraphRuntime.graph_error.connect(_on_error)
	GraphRuntime.graph_finished.connect(_on_finished)

	_setup_label()
	_log("=== Test 01: Math + VariableSet + CallExternal ===")

	_save_and_run(_build_graph())

func _build_graph() -> Dictionary:
	var start_id  := GraphLoader.new_node_id()
	var c5_id     := GraphLoader.new_node_id()
	var c3_id     := GraphLoader.new_node_id()
	var math_id   := GraphLoader.new_node_id()
	var vset_id   := GraphLoader.new_node_id()
	var vget_id   := GraphLoader.new_node_id()
	var call_id   := GraphLoader.new_node_id()

	return _make_graph("Test01_Math",
		[
			_node(start_id, "Start",        100, 250, {}),
			_node(c5_id,    "Const",        300,  80, {"type": "int", "value": 5}),
			_node(c3_id,    "Const",        300, 200, {"type": "int", "value": 3}),
			_node(math_id,  "Math",         500, 140, {"operation": "+"}, true),
			_node(vset_id,  "VariableSet",  700, 250, {"var_name": "result"}),
			_node(vget_id,  "VariableGet",  700, 400, {"var_name": "result"}),
			_node(call_id,  "CallExternal", 950, 250,
				{"method": "show_result", "arg_count": 1,
				 "target_path": ".", "iterate_children": false}),
		],
		[
			# flow
			_conn(start_id, 0, vset_id, 0),
			_conn(vset_id,  0, call_id, 0),
			# values: Const → Math
			_conn(c5_id,   0, math_id,  0),   # A
			_conn(c3_id,   0, math_id,  1),   # B
			# Math result → VariableSet.value
			_conn(math_id, 0, vset_id,  1),
			# VariableGet → CallExternal arg0
			_conn(vget_id, 0, call_id,  1),
		]
	)

## Called by the graph via CallExternal.
func show_result(value: Variant) -> void:
	_log("show_result called → value = %s  (expected 8)" % str(value))

func _on_finished(_id: String) -> void:
	_log("--- graph finished ---")
