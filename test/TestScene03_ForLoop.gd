## Test 03 — ForLoop + iterate_children + index value output + Player.apply_damage
##
## Graph A: накапливает сумму индексов (0+1+2+3+4 = 10), затем вызывает
##   on_done(x)  и  Player.apply_damage(x)
##
## Graph B: ForLoop(1) + iterate_children вызывает take_hit() на 3 врагах.
extends "res://test/TestBase.gd"

var _hit_count := 0

func _ready() -> void:
	GraphRuntime.set_target_scene_root(self)
	GraphRuntime.graph_warning.connect(_on_warning)
	GraphRuntime.graph_error.connect(_on_error)
	GraphRuntime.graph_finished.connect(_on_finished)

	_setup_label()
	_log("=== Test 03: ForLoop + iterate_children + Player ===")

	# Создаём Player
	var player := Node.new()
	player.name = "Player"
	player.set_script(load("res://test/Player.gd"))
	add_child(player)

	# Создаём Enemies с тремя детьми
	var enemies := Node.new()
	enemies.name = "Enemies"
	add_child(enemies)
	for i in 3:
		enemies.add_child(_make_enemy(i))

	_save_and_run(_build_graph())

func _make_enemy(idx: int) -> Node:
	var e := Node.new()
	e.name = "Enemy%d" % idx
	e.set_script(load("res://test/EnemyStub.gd"))
	e.set_meta("owner_ref", self)
	e.set_meta("enemy_idx", idx)
	return e

func _on_enemy_hit(idx: int) -> void:
	_hit_count += 1
	_log("  Enemy%d.take_hit()  [hits so far: %d]" % [idx, _hit_count])

func _build_graph() -> Dictionary:
	# ── Part A: накопление индексов ──────────────────────────
	var start_id    := GraphLoader.new_node_id()
	var c0_id       := GraphLoader.new_node_id()  # Const(0) — начальный x
	var vset0_id    := GraphLoader.new_node_id()  # VariableSet("x", 0)
	var c5_id       := GraphLoader.new_node_id()  # Const(5) — count
	var loop_id     := GraphLoader.new_node_id()  # ForLoop(5)
	var vgetx_id    := GraphLoader.new_node_id()  # VariableGet("x") для тела
	var math_id     := GraphLoader.new_node_id()  # Math(x + index)
	var vsetx_id    := GraphLoader.new_node_id()  # VariableSet("x", x+index)
	var vget_done   := GraphLoader.new_node_id()  # VariableGet("x") для done
	var call_done   := GraphLoader.new_node_id()  # CallExternal(".", "on_done")
	var vget_dmg    := GraphLoader.new_node_id()  # VariableGet("x") для урона
	var call_damage := GraphLoader.new_node_id()  # CallExternal("Player", "apply_damage")

	# ── Part B: iterate_children ─────────────────────────────
	var c1_id     := GraphLoader.new_node_id()  # Const(1)
	var loop2_id  := GraphLoader.new_node_id()  # ForLoop(1)
	var call_hit  := GraphLoader.new_node_id()  # CallExternal("Enemies", "take_hit", iter=true)
	var call_end  := GraphLoader.new_node_id()  # CallExternal(".", "on_all_hits_done")

	return _make_graph("Test03_ForLoop",
		[
			_node(start_id,    "Start",         100,  300, {}),
			# init x = 0
			_node(c0_id,       "Const",         280,  130, {"type": "int", "value": 0}),
			_node(vset0_id,    "VariableSet",   460,  300, {"var_name": "x"}),
			# loop A
			_node(c5_id,       "Const",         660,  130, {"type": "int", "value": 5}),
			_node(loop_id,     "ForLoop",       660,  300, {}, true),
			_node(vgetx_id,    "VariableGet",   880,  130, {"var_name": "x"}),
			_node(math_id,     "Math",          880,  300, {"operation": "+"}),
			_node(vsetx_id,    "VariableSet",  1080,  300, {"var_name": "x"}),
			# done: on_done → apply_damage
			_node(vget_done,   "VariableGet",  1300,  130, {"var_name": "x"}),
			_node(call_done,   "CallExternal", 1300,  300,
				{"method": "on_done", "arg_count": 1,
				 "target_path": ".", "iterate_children": false}),
			_node(vget_dmg,    "VariableGet",  1550,  130, {"var_name": "x"}),
			_node(call_damage, "CallExternal", 1550,  300,
				{"method": "apply_damage", "arg_count": 1,
				 "target_path": "Player", "iterate_children": false}),
			# loop B
			_node(c1_id,       "Const",        1800,  130, {"type": "int", "value": 1}),
			_node(loop2_id,    "ForLoop",      1800,  300, {}),
			_node(call_hit,    "CallExternal", 2050,  300,
				{"method": "take_hit", "arg_count": 0,
				 "target_path": "Enemies", "iterate_children": true}),
			_node(call_end,    "CallExternal", 2300,  300,
				{"method": "on_all_hits_done", "arg_count": 0,
				 "target_path": ".", "iterate_children": false}),
		],
		[
			# ── flow A ──
			_conn(start_id,    0, vset0_id,   0),
			_conn(vset0_id,    0, loop_id,    0),
			_conn(loop_id,     0, vsetx_id,   0),  # body
			_conn(loop_id,     1, call_done,  0),  # done → on_done
			_conn(call_done,   0, call_damage,0),  # on_done → apply_damage
			_conn(call_damage, 0, loop2_id,   0),  # apply_damage → loop B
			# ── values A ──
			_conn(c0_id,       0, vset0_id,   1),  # Const(0) → x начальное
			_conn(c5_id,       0, loop_id,    1),  # Const(5) → count
			_conn(vgetx_id,    0, math_id,    0),  # x → Math.A
			_conn(loop_id,     2, math_id,    1),  # index → Math.B
			_conn(math_id,     0, vsetx_id,   1),  # результат → x
			_conn(vget_done,   0, call_done,  1),  # x → on_done.arg0
			_conn(vget_dmg,    0, call_damage,1),  # x → apply_damage.arg0
			# ── flow B ──
			_conn(c1_id,       0, loop2_id,   1),  # count=1
			_conn(loop2_id,    0, call_hit,   0),  # body
			_conn(loop2_id,    1, call_end,   0),  # done
		]
	)

func on_done(x: Variant) -> void:
	_log("on_done: x = %s  (ожидается 10 = 0+1+2+3+4)" % str(x))

func on_all_hits_done() -> void:
	_log("on_all_hits_done: всего ударов = %d  (ожидается 3)" % _hit_count)

func _on_finished(_id: String) -> void:
	_log("--- граф завершён ---")
