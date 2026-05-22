## Test 02 — VariableSet + Compare + Branch + Logic
##
## Graph:
##   Start ──► VariableSet("hp") ──► Branch ──true──► CallExternal(".", "on_low_hp")
##              value=Const(7)      │                   (hp < 10)
##                                  └─false─► CallExternal(".", "on_ok")
##
##   condition: Logic(AND,
##                Compare(VariableGet("hp"), <, Const(10)),
##                Compare(VariableGet("hp"), >, Const(0))
##              )
extends "res://test/TestBase.gd"

func _ready() -> void:
	GraphRuntime.set_target_scene_root(self)
	GraphRuntime.graph_warning.connect(_on_warning)
	GraphRuntime.graph_error.connect(_on_error)
	GraphRuntime.graph_finished.connect(_on_finished)

	_setup_label()
	_log("=== Test 02: Compare + Branch + Logic ===")

	_save_and_run(_build_graph())

func _build_graph() -> Dictionary:
	var start_id   := GraphLoader.new_node_id()
	var chp_id     := GraphLoader.new_node_id()  # Const(7) — hp value
	var vset_id    := GraphLoader.new_node_id()  # VariableSet("hp")
	var vget1_id   := GraphLoader.new_node_id()  # VariableGet("hp") for < 10
	var vget2_id   := GraphLoader.new_node_id()  # VariableGet("hp") for > 0
	var c10_id     := GraphLoader.new_node_id()  # Const(10)
	var c0_id      := GraphLoader.new_node_id()  # Const(0)
	var cmp_lt_id  := GraphLoader.new_node_id()  # Compare(<)
	var cmp_gt_id  := GraphLoader.new_node_id()  # Compare(>)
	var logic_id   := GraphLoader.new_node_id()  # Logic(AND)
	var branch_id  := GraphLoader.new_node_id()
	var call_lo_id := GraphLoader.new_node_id()  # true branch
	var call_ok_id := GraphLoader.new_node_id()  # false branch

	return _make_graph("Test02_Branch",
		[
			_node(start_id,   "Start",        100, 300, {}),
			_node(chp_id,     "Const",        300, 100, {"type": "int", "value": 7}),
			_node(vset_id,    "VariableSet",  500, 300, {"var_name": "hp"}),
			_node(vget1_id,   "VariableGet",  700, 100, {"var_name": "hp"}),
			_node(vget2_id,   "VariableGet",  700, 250, {"var_name": "hp"}),
			_node(c10_id,     "Const",        700, 170, {"type": "int", "value": 10}),
			_node(c0_id,      "Const",        700, 320, {"type": "int", "value": 0}),
			_node(cmp_lt_id,  "Compare",      900, 130, {"operator": "<"}, true),
			_node(cmp_gt_id,  "Compare",      900, 280, {"operator": ">"}),
			_node(logic_id,   "Logic",       1100, 200, {"operation": "AND"}, true),
			_node(branch_id,  "Branch",      1300, 300, {}),
			_node(call_lo_id, "CallExternal",1550, 200,
				{"method": "on_low_hp", "arg_count": 0,
				 "target_path": ".", "iterate_children": false}),
			_node(call_ok_id, "CallExternal",1550, 400,
				{"method": "on_ok", "arg_count": 0,
				 "target_path": ".", "iterate_children": false}),
		],
		[
			# flow
			_conn(start_id,  0, vset_id,   0),
			_conn(vset_id,   0, branch_id, 0),
			_conn(branch_id, 0, call_lo_id,0),   # true
			_conn(branch_id, 1, call_ok_id,0),   # false
			# VariableSet value
			_conn(chp_id,    0, vset_id,   1),
			# Compare hp < 10
			_conn(vget1_id,  0, cmp_lt_id, 0),   # A
			_conn(c10_id,    0, cmp_lt_id, 1),   # B
			# Compare hp > 0
			_conn(vget2_id,  0, cmp_gt_id, 0),   # A
			_conn(c0_id,     0, cmp_gt_id, 1),   # B
			# Logic AND
			_conn(cmp_lt_id, 0, logic_id,  0),   # A
			_conn(cmp_gt_id, 0, logic_id,  1),   # B
			# Branch condition
			_conn(logic_id,  0, branch_id, 1),
		]
	)

func on_low_hp() -> void:
	_log("on_low_hp called  → hp=7, condition (0 < hp < 10) = TRUE  ✓")

func on_ok() -> void:
	_log("on_ok called      → hp NOT in danger zone")

func _on_finished(_id: String) -> void:
	_log("--- graph finished ---")
