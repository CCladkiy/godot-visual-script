extends Node

signal graph_started(graph_id: String)
signal graph_finished(graph_id: String)
signal graph_cancelled(graph_id: String)
signal graph_warning(graph_id: String, message: String)
signal graph_error(graph_id: String, message: String)

var _target_scene_root: Node = null
var _running_contexts: Dictionary = {}  # graph_id -> RunContext

func _ready() -> void:
	get_tree().node_removed.connect(_on_node_removed)
	graph_started.connect(func(id):   print("[Graph] started:   ", id))
	graph_finished.connect(func(id):  print("[Graph] finished:  ", id))
	graph_cancelled.connect(func(id): print("[Graph] cancelled: ", id))
	graph_warning.connect(func(_id, msg): print(msg))
	graph_error.connect(func(_id, msg):   push_error(msg))

func _on_node_removed(node: Node) -> void:
	if node == _target_scene_root:
		_target_scene_root = null
	for graph_id in _running_contexts.keys():
		var ctx: RunContext = _running_contexts[graph_id]
		if ctx.target_scene_root == node:
			cancel(graph_id)

func set_target_scene_root(root: Node) -> void:
	_target_scene_root = root

func run(graph_id: String, context: Node = null) -> void:
	if _running_contexts.has(graph_id):
		graph_warning.emit(graph_id, "[Runtime] Graph already running, ignoring concurrent run.")
		return

	var target_root: Node
	if context != null and is_instance_valid(context):
		target_root = context
	else:
		target_root = _target_scene_root

	if target_root == null or not is_instance_valid(target_root):
		push_warning("[Runtime] No valid target scene root.")
		graph_warning.emit(graph_id, "[Runtime] No valid target scene root.")
		# Continue without target — CallExternal will skip gracefully

	var graph_data := GraphLoader.load_graph(graph_id)
	if graph_data.is_empty():
		graph_error.emit(graph_id, "[Runtime] Failed to load graph '%s'." % graph_id)
		return

	var ctx := RunContext.new()
	ctx.graph_id = graph_id
	ctx.target_scene_root = target_root
	_running_contexts[graph_id] = ctx

	graph_started.emit(graph_id)

	var engine := ExecutionEngine.new()
	engine.run(graph_data, ctx, self)

	_running_contexts.erase(graph_id)

	if ctx.cancelled:
		graph_cancelled.emit(graph_id)
	else:
		graph_finished.emit(graph_id)

func cancel(graph_id: String) -> void:
	if _running_contexts.has(graph_id):
		_running_contexts[graph_id].cancelled = true

func is_running(graph_id: String) -> bool:
	return _running_contexts.has(graph_id)

func list_graphs() -> Array[String]:
	return GraphLoader.list_graphs()
