class_name ExecutionEngine

const MAX_FLOW_STEPS := 100000
const MAX_FOR_COUNT := 100000

var _runtime: Node
var _graph_id: String
var _nodes: Dictionary = {}
# (from_node_id:from_slot) -> {to_node_id, to_slot}  — flow connections
var _output_flow: Dictionary = {}
# (to_node_id:to_slot) -> {from_node_id, from_slot}  — value connections
var _input_value: Dictionary = {}
# rate-limit: "module|message|node_id" -> count
var _log_counts: Dictionary = {}

func run(graph_data: Dictionary, ctx: RunContext, runtime: Node) -> void:
	_runtime = runtime
	_graph_id = ctx.graph_id
	_log_counts.clear()

	_nodes.clear()
	for node in graph_data.get("nodes", []):
		_nodes[node["id"]] = node

	_output_flow.clear()
	_input_value.clear()
	for conn in graph_data.get("connections", []):
		var from_id: String = conn["from_node_id"]
		var from_slot: int = conn["from_slot"]
		var to_id: String = conn["to_node_id"]
		var to_slot: int = conn["to_slot"]

		var from_node: Dictionary = _nodes.get(from_id, {})
		if _is_flow_output(from_node, from_slot):
			_output_flow[str(from_id) + ":" + str(from_slot)] = {"to_node_id": to_id, "to_slot": to_slot}
		else:
			_input_value[str(to_id) + ":" + str(to_slot)] = {"from_node_id": from_id, "from_slot": from_slot}

	# Locate Start node
	var start_id := ""
	var start_count := 0
	for nid in _nodes:
		if _nodes[nid].get("type", "") == "Start":
			start_count += 1
			start_id = nid

	if start_count == 0:
		_emit_error("No Start node found.")
		return
	if start_count > 1:
		_emit_error("Only one Start node allowed.")
		return

	_run_flow(ctx, start_id)

	if not ctx.cancelled:
		_log("Executor", "Graph finished.", "")

# ──────────────────────────────────────────────────────────
# Flow execution
# ──────────────────────────────────────────────────────────

func _run_flow(ctx: RunContext, node_id: String) -> void:
	if ctx.cancelled:
		return
	if ctx.flow_step_counter >= MAX_FLOW_STEPS:
		_emit_error("[Executor] Execution budget exceeded.")
		ctx.cancelled = true
		return
	ctx.flow_step_counter += 1

	var node: Dictionary = _nodes.get(node_id, {})
	if node.is_empty():
		return

	var ntype: String = node.get("type", "")
	var props: Dictionary = node.get("properties", {})
	var trace: bool = node.get("trace", false)

	if trace:
		_log("Trace", "%s %s" % [ntype, node_id], node_id)

	match ntype:
		"Start":
			_push_flow(ctx, node_id, 0)

		"Sequence":
			var count: int = clampi(int(props.get("count", 2)), 2, 8)
			for i in count:
				if ctx.cancelled:
					return
				ctx.value_cache.clear()
				_push_flow(ctx, node_id, i)

		"Branch":
			ctx.value_cache.clear()
			var raw = _pull_value(ctx, node_id, 1)
			var cond: bool
			if raw is bool:
				cond = raw
			else:
				_log_warn("Branch", "Non-bool condition coerced.", node_id)
				cond = bool(raw)
			ctx.value_cache.clear()
			if cond:
				_push_flow(ctx, node_id, 0)
			else:
				_push_flow(ctx, node_id, 1)

		"ForLoop":
			ctx.value_cache.clear()
			var count_val = _pull_value(ctx, node_id, 1)
			var count: int
			if count_val == null:
				count = 0
			elif count_val is int:
				count = count_val
			elif count_val is float:
				count = int(count_val)
			else:
				count = 0
			if count > MAX_FOR_COUNT:
				_log_warn("Executor", "ForLoop count capped to %d." % MAX_FOR_COUNT, node_id)
				count = MAX_FOR_COUNT
			ctx.value_cache.clear()
			if count <= 0:
				_push_flow(ctx, node_id, 1)  # done
				return
			for i in count:
				if ctx.cancelled:
					return
				ctx.loop_indices[node_id] = i
				ctx.value_cache.clear()
				_push_flow(ctx, node_id, 0)  # body
				if ctx.flow_step_counter >= MAX_FLOW_STEPS:
					_emit_error("[Executor] Execution budget exceeded.")
					ctx.cancelled = true
					return
			ctx.loop_indices.erase(node_id)
			ctx.value_cache.clear()
			_push_flow(ctx, node_id, 1)  # done

		"VariableSet":
			var var_name: String = props.get("var_name", "")
			if var_name.is_empty():
				_log_warn("VariableSet", "Empty var_name, skipping set.", node_id)
			else:
				ctx.value_cache.clear()
				var val = _pull_value(ctx, node_id, 1)
				ctx.variables[var_name] = val
			ctx.value_cache.clear()
			_push_flow(ctx, node_id, 0)

		"CallExternal":
			_exec_call_external(ctx, node, node_id, props)
			ctx.value_cache.clear()
			_push_flow(ctx, node_id, 0)

		_:
			_log_warn("Executor", "Unknown/placeholder node type '%s', skipping." % ntype, node_id)

func _push_flow(ctx: RunContext, from_id: String, from_slot: int) -> void:
	var conn: Dictionary = _output_flow.get(str(from_id) + ":" + str(from_slot), {})
	if conn.is_empty():
		return
	_run_flow(ctx, conn["to_node_id"])

# ──────────────────────────────────────────────────────────
# Value pulling
# ──────────────────────────────────────────────────────────

func _pull_value(ctx: RunContext, to_node_id: String, to_slot: int) -> Variant:
	var conn: Dictionary = _input_value.get(str(to_node_id) + ":" + str(to_slot), {})
	if conn.is_empty():
		return _default_input(to_node_id, to_slot)

	var from_id: String = conn["from_node_id"]
	var from_slot: int = conn["from_slot"]
	var cache_key := str(from_id) + ":" + str(from_slot)

	if ctx.value_cache.has(cache_key):
		return ctx.value_cache[cache_key]

	var pull_guard := "_pull:" + cache_key
	if ctx.value_cache.has(pull_guard):
		_log_warn("Executor", "Value cycle at node %s." % from_id, from_id)
		return null
	ctx.value_cache[pull_guard] = true

	var result = _compute_value(ctx, from_id, from_slot)

	ctx.value_cache.erase(pull_guard)
	ctx.value_cache[cache_key] = result
	return result

func _compute_value(ctx: RunContext, node_id: String, output_slot: int) -> Variant:
	var node: Dictionary = _nodes.get(node_id, {})
	if node.is_empty():
		return null

	var ntype: String = node.get("type", "")
	var props: Dictionary = node.get("properties", {})
	var trace: bool = node.get("trace", false)

	match ntype:
		"Const":
			var result = _coerce_const(props.get("value", 0), props.get("type", "int"))
			if trace:
				_log("Trace", "Const %s → %s" % [node_id, str(result)], node_id)
			return result

		"VariableGet":
			var var_name: String = props.get("var_name", "")
			if var_name.is_empty():
				_log_warn("VariableGet", "Empty var_name.", node_id)
				return null
			if not ctx.variables.has(var_name):
				_log_warn("VariableGet", "Undefined variable '%s'." % var_name, node_id)
				return null
			var result = ctx.variables[var_name]
			if trace:
				_log("Trace", "VariableGet '%s' = %s" % [var_name, str(result)], node_id)
			return result

		"Math":
			var a = _pull_value(ctx, node_id, 0)
			var b = _pull_value(ctx, node_id, 1)
			var result = _compute_math(a, b, props.get("operation", "+"), node_id)
			if trace:
				_log("Trace", "Math %s %s %s = %s" % [str(a), props.get("operation", "+"), str(b), str(result)], node_id)
			return result

		"Compare":
			var a = _pull_value(ctx, node_id, 0)
			var b = _pull_value(ctx, node_id, 1)
			var result := _compute_compare(a, b, props.get("operator", "=="), node_id)
			if trace:
				_log("Trace", "Compare %s %s %s = %s" % [str(a), props.get("operator", "=="), str(b), str(result)], node_id)
			return result

		"Logic":
			var op: String = props.get("operation", "AND")
			var a = _pull_value(ctx, node_id, 0)
			var result: bool
			if op == "NOT":
				result = not bool(a)
			else:
				var b = _pull_value(ctx, node_id, 1)
				result = (bool(a) and bool(b)) if op == "AND" else (bool(a) or bool(b))
			if trace:
				_log("Trace", "Logic %s = %s" % [op, str(result)], node_id)
			return result

		"ForLoop":
			# index output is slot 2
			if output_slot == 2:
				return ctx.loop_indices.get(node_id, 0)
			return null

		_:
			_log_warn("Executor", "Node '%s' is not a value node." % ntype, node_id)
			return null

func _compute_math(a: Variant, b: Variant, op: String, node_id: String) -> Variant:
	var is_int := (a is int) and (b is int)

	var fa := _to_float_math(a, "A", node_id)
	var fb := _to_float_math(b, "B", node_id)

	var result: float
	match op:
		"+": result = fa + fb
		"-": result = fa - fb
		"*": result = fa * fb
		"/":
			if fb == 0.0:
				_log_warn("Math", "Division by zero.", node_id)
				return 0 if is_int else 0.0
			result = fa / fb
		_: result = 0.0

	return int(result) if is_int else result

func _to_float_math(v: Variant, label: String, node_id: String) -> float:
	if v == null:
		return 0.0
	if v is int or v is float:
		return float(v)
	if v is bool:
		_log_warn("Math", "Non-numeric input %s (bool), coercing." % label, node_id)
		return 1.0 if v else 0.0
	if v is String:
		_log_warn("Math", "Non-numeric input %s (String), coercing." % label, node_id)
		return v.to_float() if v.is_valid_float() else 0.0
	_log_warn("Math", "Non-numeric input %s, coercing to 0." % label, node_id)
	return 0.0

func _compute_compare(a: Variant, b: Variant, op: String, node_id: String) -> bool:
	match op:
		"==": return a == b
		"!=": return a != b
		"<", ">", "<=", ">=":
			if (a is int or a is float) and (b is int or b is float):
				var fa := float(a)
				var fb := float(b)
				match op:
					"<":  return fa < fb
					">":  return fa > fb
					"<=": return fa <= fb
					">=": return fa >= fb
			_log_warn("Compare", "Non-numeric for ordered compare, returning false.", node_id)
			return false
	return false

func _coerce_const(value: Variant, type_name: String) -> Variant:
	match type_name:
		"int":
			if value is int:   return value
			if value is float: return int(value)
			if value is bool:  return int(value)
			if value is String: return value.to_int()
			return 0
		"float":
			if value is float: return value
			if value is int:   return float(value)
			if value is bool:  return float(bool(value))
			if value is String: return value.to_float()
			return 0.0
		"bool":
			return bool(value)
		"String":
			if value is String: return value
			if value == null:   return ""
			return str(value)
	return value

# ──────────────────────────────────────────────────────────
# Call External
# ──────────────────────────────────────────────────────────

func _exec_call_external(ctx: RunContext, _node: Dictionary, node_id: String, props: Dictionary) -> void:
	var target_path: String = props.get("target_path", "")
	var method: String     = props.get("method", "")
	var arg_count: int     = props.get("arg_count", 0)
	var iter_children: bool = props.get("iterate_children", false)

	if target_path.is_empty():
		_log_warn("CallExternal", "Empty target_path, skipping.", node_id)
		return

	if target_path.begins_with("/root/"):
		_log_warn("CallExternal", "Absolute paths forbidden, skipping.", node_id)
		return

	var base: Node = ctx.target_scene_root
	if base == null or not is_instance_valid(base):
		_log_warn("CallExternal", "No valid target scene root.", node_id)
		return

	var target_node: Node = base.get_node_or_null(target_path)
	if target_node == null:
		_log_warn("CallExternal", "Path '%s' not found, skipping." % target_path, node_id)
		return
	if target_node != base and not base.is_ancestor_of(target_node):
		_log_warn("CallExternal", "Path '%s' escapes context root, skipping." % target_path, node_id)
		return

	ctx.value_cache.clear()
	var args: Array = []
	for i in arg_count:
		args.append(_pull_value(ctx, node_id, i + 1))

	if iter_children:
		for child in target_node.get_children():
			if is_instance_valid(child) and not child.is_queued_for_deletion():
				_invoke(child, method, args, node_id)
	else:
		if not is_instance_valid(target_node) or target_node.is_queued_for_deletion():
			_log_warn("CallExternal", "Target invalid, skipping.", node_id)
			return
		_invoke(target_node, method, args, node_id)

func _invoke(target: Node, method: String, args: Array, node_id: String) -> void:
	if not target.has_method(method):
		_log_warn("CallExternal", "Method '%s' not found on '%s'." % [method, target.name], node_id)
		return
	target.callv(method, args)

# ──────────────────────────────────────────────────────────
# Helpers
# ──────────────────────────────────────────────────────────

func _is_flow_output(node: Dictionary, slot: int) -> bool:
	match node.get("type", ""):
		"Start":       return true
		"Sequence":    return true
		"Branch":      return true
		"ForLoop":     return slot != 2
		"VariableSet": return true
		"CallExternal":return true
	return false

func _default_input(node_id: String, slot: int) -> Variant:
	var node: Dictionary = _nodes.get(node_id, {})
	match node.get("type", ""):
		"Branch":    return false if slot == 1 else null
		"Math":      return 0
		"Compare":   return null
		"Logic":     return false
		"ForLoop":   return 0 if slot == 1 else null
	return null

func _log_warn(module: String, message: String, node_id: String) -> void:
	var key := module + "|" + message + "|" + node_id
	var count: int = _log_counts.get(key, 0) + 1
	_log_counts[key] = count
	if count <= 10:
		_runtime.graph_warning.emit(_graph_id, "[%s] %s" % [module, message])
	elif count == 11:
		_runtime.graph_warning.emit(_graph_id, "[%s] '%s' suppressed, occurred N more times" % [module, message])

func _emit_error(message: String) -> void:
	_runtime.graph_error.emit(_graph_id, message)

func _log(module: String, message: String, node_id: String) -> void:
	_log_warn(module, message, node_id)
