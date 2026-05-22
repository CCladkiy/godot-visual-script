class_name GraphLoader

const GRAPHS_DIR := "user://visual_graphs/"
const SCHEMA_VERSION := 1

static func _ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(GRAPHS_DIR)

static func load_graph(graph_id: String) -> Dictionary:
	var path := GRAPHS_DIR + graph_id + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var data = JSON.parse_string(text)
	if data == null:
		push_error("[Loader] Invalid JSON in '%s'." % path)
		return {}
	return validate_and_fix(data)

static func save_graph(graph_data: Dictionary) -> bool:
	_ensure_dir()
	var graph_id: String = graph_data.get("id", "")
	if graph_id.is_empty():
		return false
	var path := GRAPHS_DIR + graph_id + ".json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(graph_data, "\t"))
	file.close()
	return true

static func delete_graph(graph_id: String) -> bool:
	var path := GRAPHS_DIR + graph_id + ".json"
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false

static func list_graphs() -> Array[String]:
	_ensure_dir()
	var result: Array[String] = []
	var dir := DirAccess.open(GRAPHS_DIR)
	if dir == null:
		return result
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.ends_with(".json") and not dir.current_is_dir():
			result.append(fname.get_basename())
		fname = dir.get_next()
	dir.list_dir_end()
	return result

static func new_graph_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func new_node_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func new_empty_graph(name: String = "New Graph") -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"id": new_graph_id(),
		"name": name,
		"nodes": [],
		"connections": [],
		"viewport": {"scroll_x": 0.0, "scroll_y": 0.0, "zoom": 1.0}
	}

static func duplicate_graph(source: Dictionary, new_name: String = "") -> Dictionary:
	var copy: Dictionary = source.duplicate(true)
	copy["id"] = new_graph_id()
	copy["name"] = new_name if not new_name.is_empty() else (source.get("name", "") + " Copy")
	# Re-ID all nodes
	var id_map: Dictionary = {}
	var new_nodes: Array = []
	for node in copy.get("nodes", []):
		var n: Dictionary = node.duplicate(true)
		var old_id: String = n["id"]
		var new_id := new_node_id()
		id_map[old_id] = new_id
		n["id"] = new_id
		new_nodes.append(n)
	copy["nodes"] = new_nodes
	var new_conns: Array = []
	for conn in copy.get("connections", []):
		var c: Dictionary = conn.duplicate(true)
		c["from_node_id"] = id_map.get(c["from_node_id"], c["from_node_id"])
		c["to_node_id"] = id_map.get(c["to_node_id"], c["to_node_id"])
		new_conns.append(c)
	copy["connections"] = new_conns
	return copy

static func validate_and_fix(data: Dictionary) -> Dictionary:
	var schema_version: int = data.get("schema_version", 0)
	if schema_version != 0 and schema_version != SCHEMA_VERSION:
		push_warning("[Loader] Schema version mismatch: file is v%d, expected v%d." % [schema_version, SCHEMA_VERSION])

	var nodes_out: Array = []
	var node_ids: Dictionary = {}
	for node in data.get("nodes", []):
		var fixed := _fix_node(node)
		nodes_out.append(fixed)
		node_ids[fixed.get("id", "")] = true

	var connections_out: Array = []
	for conn in data.get("connections", []):
		var from_id: String = conn.get("from_node_id", "")
		var to_id: String = conn.get("to_node_id", "")
		if not node_ids.has(from_id) or not node_ids.has(to_id):
			push_warning("[Loader] Dangling connection dropped.")
			continue
		connections_out.append(conn)

	data["nodes"] = nodes_out
	data["connections"] = connections_out
	if not data.has("schema_version"):
		data["schema_version"] = SCHEMA_VERSION
	return data

static func _fix_node(node: Dictionary) -> Dictionary:
	for field in ["id", "type", "position", "properties"]:
		if not node.has(field):
			push_warning("[Loader] Node %s missing field '%s'." % [node.get("id", "?"), field])
	if not node.has("trace"):
		node["trace"] = false
	if not node.has("position"):
		node["position"] = {"x": 0.0, "y": 0.0}
	if not node.has("properties"):
		node["properties"] = {}

	# Truncate Const strings
	if node.get("type", "") == "Const":
		var props: Dictionary = node.get("properties", {})
		if props.get("type", "") == "String":
			var val = props.get("value", "")
			if val is String and val.length() > 256:
				props["value"] = val.substr(0, 256)
				push_warning("[Loader] Const string truncated to 256 chars.")
				node["properties"] = props
	return node
