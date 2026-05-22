## Test 04 — Player (hp=10), граф вызывает apply_damage(3) три раза.
## Ожидается: hp 10 → 7 → 4 → 1
extends "res://test/TestBase.gd"

func _ready() -> void:
	GraphRuntime.set_target_scene_root(self)
	GraphRuntime.graph_finished.connect(_on_finished)

	_setup_label()
	_log("=== Test 04: apply_damage(3) × 3, hp начальный = 10 ===")

	_save_and_run(_build_graph())

func _build_graph() -> Dictionary:
	var start_id  := GraphLoader.new_node_id()
	var c3_count  := GraphLoader.new_node_id()  # Const(3) — количество итераций
	var loop_id   := GraphLoader.new_node_id()  # ForLoop
	var c3_dmg    := GraphLoader.new_node_id()  # Const(3) — урон
	var call_dmg  := GraphLoader.new_node_id()  # CallExternal("Player", "apply_damage")
	var call_done := GraphLoader.new_node_id()  # CallExternal(".", "on_done")

	return _make_graph("Test04_PlayerDamage",
		[
			_node(start_id,  "Start",         100, 200, {}),
			_node(c3_count,  "Const",         300,  80, {"type": "int", "value": 3}),
			_node(loop_id,   "ForLoop",       300, 200, {}),
			_node(c3_dmg,    "Const",         550,  80, {"type": "int", "value": 3}),
			_node(call_dmg,  "CallExternal",  550, 200,
				{"method": "apply_damage", "arg_count": 1,
				 "target_path": "Player", "iterate_children": false}),
			_node(call_done, "CallExternal",  800, 200,
				{"method": "on_done", "arg_count": 0,
				 "target_path": ".", "iterate_children": false}),
		],
		[
			_conn(start_id,  0, loop_id,   0),  # flow: Start → ForLoop
			_conn(loop_id,   0, call_dmg,  0),  # body → apply_damage
			_conn(loop_id,   1, call_done, 0),  # done → on_done
			_conn(c3_count,  0, loop_id,   1),  # count = 3
			_conn(c3_dmg,    0, call_dmg,  1),  # arg0 = 3
		]
	)

func on_done() -> void:
	var player := get_node("Player")
	_log("on_done: hp = %d  (ожидается 1)" % player.hp)

func _on_finished(_id: String) -> void:
	_log("--- граф завершён ---")
