extends Control

# ──────────────────────────────────────────────────────────
# Slot type constants
# ──────────────────────────────────────────────────────────
const ST_FLOW    := 0
const ST_INT     := 1
const ST_FLOAT   := 2
const ST_BOOL    := 3
const ST_STRING  := 4
const ST_VARIANT := 5

const SLOT_COLORS := {
	ST_FLOW:    Color(0.55, 0.55, 0.55),
	ST_INT:     Color(0.0,  0.9,  1.0),
	ST_FLOAT:   Color(0.2,  1.0,  0.2),
	ST_BOOL:    Color(1.0,  0.5,  0.0),
	ST_STRING:  Color(0.8,  0.2,  1.0),
	ST_VARIANT: Color(1.0,  1.0,  1.0),
}

# ──────────────────────────────────────────────────────────
# State
# ──────────────────────────────────────────────────────────
var _current_graph: Dictionary = {}
var _dirty := false
var _is_running := false

# Контекстная сцена — инстанс, на котором будут вызываться методы CallExternal
var _context_root: Node = null
var _context_scene_path: String = ""

# UI nodes (created in _ready)
var _graph_edit: GraphEdit
var _toolbar: HBoxContainer
var _run_btn: Button
var _stop_btn: Button
var _status_label: Label
var _graph_selector: OptionButton
var _new_btn: Button
var _delete_btn: Button
var _duplicate_btn: Button
var _rename_btn: Button
var _save_btn: Button
var _ctx_label: Label      # показывает имя загруженной контекстной сцены
var _ctx_btn: Button       # кнопка выбора контекстной сцены
var _props_container: VBoxContainer
var _props_node_id: String = ""

# Right-click add-node menu
var _add_menu: PopupMenu
var _add_pos: Vector2 = Vector2.ZERO

const NODE_TYPES := ["Start", "Sequence", "Branch", "ForLoop",
	"Const", "VariableGet", "VariableSet",
	"Math", "Compare", "Logic", "CallExternal"]

# ──────────────────────────────────────────────────────────
# Setup
# ──────────────────────────────────────────────────────────
func _ready() -> void:
	_build_ui()
	_connect_runtime_signals()
	_refresh_graph_list()
	if _graph_selector.item_count > 0:
		_load_graph_by_index(0)
	else:
		_new_graph()

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(vbox)

	# ── Toolbar ──
	_toolbar = HBoxContainer.new()
	_toolbar.custom_minimum_size.y = 32
	vbox.add_child(_toolbar)

	_run_btn = _make_btn("Run", _on_run_pressed)
	_stop_btn = _make_btn("Stop", _on_stop_pressed)
	_stop_btn.disabled = true
	_status_label = Label.new()
	_status_label.text = "Ready"
	_status_label.custom_minimum_size.x = 120

	var sep1 := VSeparator.new()
	_graph_selector = OptionButton.new()
	_graph_selector.custom_minimum_size.x = 160
	_graph_selector.item_selected.connect(_on_graph_selected)
	_new_btn       = _make_btn("New",       _on_new_pressed)
	_delete_btn    = _make_btn("Delete",    _on_delete_pressed)
	_duplicate_btn = _make_btn("Duplicate", _on_duplicate_pressed)
	_rename_btn    = _make_btn("Rename",    _on_rename_pressed)
	_save_btn      = _make_btn("Save",      _on_save_pressed)

	var sep2 := VSeparator.new()
	var ctx_lbl_static := Label.new()
	ctx_lbl_static.text = "Context:"
	_ctx_label = Label.new()
	_ctx_label.text = "(none)"
	_ctx_label.custom_minimum_size.x = 120
	_ctx_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_ctx_btn = _make_btn("Load Scene…", _on_load_context_pressed)

	for c in [_run_btn, _stop_btn, _status_label, sep1,
			_graph_selector, _new_btn, _delete_btn, _duplicate_btn, _rename_btn, _save_btn,
			sep2, ctx_lbl_static, _ctx_label, _ctx_btn]:
		_toolbar.add_child(c)

	# ── Main split ──
	var hsplit := HSplitContainer.new()
	hsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(hsplit)

	# Left panel: GraphEdit
	var left_vbox := VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hsplit.add_child(left_vbox)

	_graph_edit = GraphEdit.new()
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_edit.right_disconnects = true
	left_vbox.add_child(_graph_edit)

	# Right panel: Properties
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size.x = 220
	hsplit.add_child(right_panel)
	var right_vbox := VBoxContainer.new()
	right_panel.add_child(right_vbox)
	var props_title := Label.new()
	props_title.text = "Properties"
	right_vbox.add_child(props_title)
	var props_scroll := ScrollContainer.new()
	props_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vbox.add_child(props_scroll)
	_props_container = VBoxContainer.new()
	_props_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	props_scroll.add_child(_props_container)

	# ── Add-node popup ──
	_add_menu = PopupMenu.new()
	add_child(_add_menu)
	for i in NODE_TYPES.size():
		_add_menu.add_item(NODE_TYPES[i], i)
	_add_menu.id_pressed.connect(_on_add_menu_id_pressed)

	# ── GraphEdit signals ──
	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.node_selected.connect(_on_node_selected)
	_graph_edit.node_deselected.connect(_on_node_deselected)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph_edit.gui_input.connect(_on_graph_gui_input)

	# Register valid connection types
	_register_valid_connections()

func _make_btn(label: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.pressed.connect(callback)
	return b

func _register_valid_connections() -> void:
	_graph_edit.add_valid_connection_type(ST_FLOW, ST_FLOW)
	for from in [ST_INT, ST_FLOAT]:
		for to in [ST_INT, ST_FLOAT, ST_VARIANT]:
			_graph_edit.add_valid_connection_type(from, to)
	_graph_edit.add_valid_connection_type(ST_BOOL, ST_BOOL)
	_graph_edit.add_valid_connection_type(ST_BOOL, ST_VARIANT)
	_graph_edit.add_valid_connection_type(ST_STRING, ST_STRING)
	_graph_edit.add_valid_connection_type(ST_STRING, ST_VARIANT)
	for to in [ST_INT, ST_FLOAT, ST_BOOL, ST_STRING, ST_VARIANT]:
		_graph_edit.add_valid_connection_type(ST_VARIANT, to)

func _connect_runtime_signals() -> void:
	GraphRuntime.graph_started.connect(_on_graph_started)
	GraphRuntime.graph_finished.connect(_on_graph_finished)
	GraphRuntime.graph_cancelled.connect(_on_graph_cancelled)

func _exit_tree() -> void:
	if GraphRuntime.graph_started.is_connected(_on_graph_started):
		GraphRuntime.graph_started.disconnect(_on_graph_started)
	if GraphRuntime.graph_finished.is_connected(_on_graph_finished):
		GraphRuntime.graph_finished.disconnect(_on_graph_finished)
	if GraphRuntime.graph_cancelled.is_connected(_on_graph_cancelled):
		GraphRuntime.graph_cancelled.disconnect(_on_graph_cancelled)
	if is_instance_valid(_context_root):
		_context_root.queue_free()

# ──────────────────────────────────────────────────────────
# Graph management
# ──────────────────────────────────────────────────────────
func _refresh_graph_list() -> void:
	var graphs := GraphLoader.list_graphs()
	_graph_selector.clear()
	for g in graphs:
		var data := GraphLoader.load_graph(g)
		var name: String = data.get("name", g) if not data.is_empty() else g
		_graph_selector.add_item(name)
		_graph_selector.set_item_metadata(_graph_selector.item_count - 1, g)

func _load_graph_by_index(idx: int) -> void:
	if idx < 0 or idx >= _graph_selector.item_count:
		return
	var graph_id: String = _graph_selector.get_item_metadata(idx)
	var data := GraphLoader.load_graph(graph_id)
	if data.is_empty():
		return
	_load_graph(data)

func _load_graph(data: Dictionary) -> void:
	_current_graph = data
	_dirty = false
	_rebuild_graph_edit()
	_clear_props()
	_update_title()

func _new_graph() -> void:
	var data := GraphLoader.new_empty_graph()
	_current_graph = data
	_dirty = true
	_rebuild_graph_edit()
	_clear_props()
	_refresh_graph_list()
	_update_title()

func _rebuild_graph_edit() -> void:
	_graph_edit.clear_connections()
	for child in _graph_edit.get_children():
		if child is GraphNode:
			child.queue_free()
	await get_tree().process_frame

	for node_data in _current_graph.get("nodes", []):
		_add_graph_node(node_data)

	await get_tree().process_frame

	for conn in _current_graph.get("connections", []):
		var from_gn := _find_graph_node(conn["from_node_id"])
		var to_gn   := _find_graph_node(conn["to_node_id"])
		if from_gn and to_gn:
			_graph_edit.connect_node(from_gn.name, conn["from_slot"],
				to_gn.name, conn["to_slot"])

	var vp: Dictionary = _current_graph.get("viewport", {})
	if not vp.is_empty():
		_graph_edit.scroll_offset = Vector2(vp.get("scroll_x", 0.0), vp.get("scroll_y", 0.0))
		_graph_edit.zoom = vp.get("zoom", 1.0)

# ──────────────────────────────────────────────────────────
# GraphNode creation
# ──────────────────────────────────────────────────────────
const NODE_COLORS := {
	"Start":       Color(0.20, 0.72, 0.35),  # зелёный
	"Sequence":    Color(0.22, 0.52, 0.80),  # синий
	"Branch":      Color(0.85, 0.55, 0.10),  # оранжевый
	"ForLoop":     Color(0.10, 0.65, 0.75),  # бирюзовый
	"Const":       Color(0.75, 0.65, 0.10),  # жёлтый
	"VariableGet": Color(0.25, 0.65, 0.40),  # изумрудный
	"VariableSet": Color(0.18, 0.50, 0.30),  # тёмно-зелёный
	"Math":        Color(0.55, 0.25, 0.80),  # фиолетовый
	"Compare":     Color(0.70, 0.20, 0.65),  # пурпурный
	"Logic":       Color(0.40, 0.20, 0.75),  # индиго
	"CallExternal":Color(0.78, 0.20, 0.22),  # красный
}

func _make_titlebar_style(color: Color, selected: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color.darkened(0.15) if selected else color
	s.corner_radius_top_left  = 4
	s.corner_radius_top_right = 4
	return s

func _add_graph_node(node_data: Dictionary) -> GraphNode:
	var gn := GraphNode.new()
	gn.name = node_data.get("id", GraphLoader.new_node_id())
	var pos: Dictionary = node_data.get("position", {})
	gn.position_offset = Vector2(pos.get("x", 0.0), pos.get("y", 0.0))

	var ntype: String = node_data.get("type", "")
	var props: Dictionary = node_data.get("properties", {})

	gn.title = ntype
	_apply_node_color(gn, ntype)
	_setup_node_slots(gn, ntype, props)
	_graph_edit.add_child(gn)
	gn.position_offset_changed.connect(_on_node_moved.bind(gn))
	return gn

func _hide_canvas_descendants(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasItem:
			child.visible = false
		_hide_canvas_descendants(child)

func _apply_node_color(gn: GraphNode, ntype: String) -> void:
	var color: Color = NODE_COLORS.get(ntype, Color(0.30, 0.30, 0.35))
	gn.add_theme_stylebox_override("titlebar",          _make_titlebar_style(color, false))
	gn.add_theme_stylebox_override("titlebar_selected", _make_titlebar_style(color, true))

func _setup_node_slots(gn: GraphNode, ntype: String, props: Dictionary) -> void:
	# free() сразу, а не queue_free() — иначе get_child_count() даёт неверные индексы
	for c in gn.get_children():
		c.free()

	match ntype:
		"Start":
			_add_slot_row(gn, "", false, ST_FLOW, true, ST_FLOW, "▶")
		"Const":
			var t: String = props.get("type", "int")
			var st := _type_name_to_slot(t)
			_add_slot_row(gn, str(props.get("value", 0)), false, ST_FLOW, true, st, "")
		"VariableGet":
			_add_slot_row(gn, props.get("var_name", "?"), false, ST_FLOW, true, ST_VARIANT, "")
		"VariableSet":
			_add_slot_row(gn, "▶ In", true, ST_FLOW, true, ST_FLOW, "▶ Out")
			_add_slot_row(gn, "Value", true, ST_VARIANT, false, ST_FLOW, "")
		"Math":
			var op: String = props.get("operation", "+")
			gn.title = "Math [%s]" % op
			_add_slot_row(gn, "A", true, ST_FLOAT, true, ST_FLOAT, "Result")
			_add_slot_row(gn, "B", true, ST_FLOAT, false, ST_FLOW, "")
		"Compare":
			var op: String = props.get("operator", "==")
			gn.title = "Compare [%s]" % op
			_add_slot_row(gn, "A", true, ST_VARIANT, true, ST_BOOL, "Result")
			_add_slot_row(gn, "B", true, ST_VARIANT, false, ST_FLOW, "")
		"Logic":
			var op: String = props.get("operation", "AND")
			gn.title = "Logic [%s]" % op
			_add_slot_row(gn, "A", true, ST_BOOL, true, ST_BOOL, "Result")
			if op != "NOT":
				_add_slot_row(gn, "B", true, ST_BOOL, false, ST_FLOW, "")
		"Branch":
			_add_slot_row(gn, "▶ In",     true, ST_FLOW, true, ST_FLOW, "▶ True")
			_add_slot_row(gn, "Condition", true, ST_BOOL, true, ST_FLOW, "▶ False")
		"Sequence":
			var count: int = clampi(int(props.get("count", 2)), 2, 8)
			_add_slot_row(gn, "▶ In", true, ST_FLOW, true, ST_FLOW, "▶ 0")
			for i in range(1, count):
				_add_slot_row(gn, "", false, ST_FLOW, true, ST_FLOW, "▶ %d" % i)
		"ForLoop":
			_add_slot_row(gn, "▶ In",  true, ST_FLOW, true, ST_FLOW, "▶ Body")
			_add_slot_row(gn, "Count", true, ST_INT,  true, ST_FLOW, "▶ Done")
			_add_slot_row(gn, "",      false, ST_FLOW, true, ST_INT,  "Index")
		"CallExternal":
			var method: String    = props.get("method", "")
			var target: String    = props.get("target_path", "")
			var arg_count: int    = clampi(int(props.get("arg_count", 0)), 0, 8)
			# Заголовок: target.method() или просто CallExternal
			var sig := "%s.%s()" % [target, method] if (target or method) else "CallExternal"
			gn.title = sig
			_add_slot_row(gn, "▶ In", true, ST_FLOW, true, ST_FLOW, "▶ Out")
			for i in arg_count:
				_add_slot_row(gn, "Arg %d" % i, true, ST_VARIANT, false, ST_FLOW, "")
		_:
			gn.title = "[Unknown] " + ntype
			_add_slot_row(gn, "?", false, ST_FLOW, false, ST_FLOW, "?")

func _add_slot_row(gn: GraphNode, left_label: String, left_en: bool, left_type: int,
		right_en: bool, right_type: int, right_label: String) -> void:
	var row := HBoxContainer.new()

	var ll := Label.new()
	ll.text = left_label
	ll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ll)

	if right_label != "":
		var rl := Label.new()
		rl.text = right_label
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(rl)

	var slot_idx := gn.get_child_count()
	gn.add_child(row)

	var lc: Color = SLOT_COLORS.get(left_type, Color.WHITE)
	var rc: Color = SLOT_COLORS.get(right_type, Color.WHITE)
	gn.set_slot(slot_idx, left_en, left_type, lc, right_en, right_type, rc)

func _type_name_to_slot(t: String) -> int:
	match t:
		"int":    return ST_INT
		"float":  return ST_FLOAT
		"bool":   return ST_BOOL
		"String": return ST_STRING
	return ST_VARIANT

# ──────────────────────────────────────────────────────────
# Properties panel
# ──────────────────────────────────────────────────────────
func _show_props(node_id: String) -> void:
	_props_node_id = node_id
	_clear_props()

	var node_data := _find_node_data(node_id)
	if node_data.is_empty():
		return

	var ntype: String = node_data.get("type", "")
	var props: Dictionary = node_data.get("properties", {})

	var title := Label.new()
	title.text = ntype
	_props_container.add_child(title)

	# Trace toggle (all nodes)
	_add_prop_bool("trace", node_data.get("trace", false), func(v):
		_set_node_trace(node_id, v))

	match ntype:
		"Const":
			_add_prop_enum("type", ["int", "float", "bool", "String"],
				props.get("type", "int"), func(v): _set_prop(node_id, "type", v); _refresh_node_display(node_id))
			_add_prop_string("value", str(props.get("value", 0)), func(v): _set_prop(node_id, "value", _parse_const_value(v, props.get("type", "int"))))

		"VariableGet", "VariableSet":
			_add_prop_string("var_name", props.get("var_name", ""), func(v): _set_prop(node_id, "var_name", v); _refresh_node_display(node_id))

		"Math":
			_add_prop_enum("operation", ["+", "-", "*", "/"],
				props.get("operation", "+"), func(v): _set_prop(node_id, "operation", v); _refresh_node_display(node_id))

		"Compare":
			_add_prop_enum("operator", ["==", "!=", "<", ">", "<=", ">="],
				props.get("operator", "=="), func(v): _set_prop(node_id, "operator", v); _refresh_node_display(node_id))

		"Logic":
			_add_prop_enum("operation", ["AND", "OR", "NOT"],
				props.get("operation", "AND"), func(v): _set_prop(node_id, "operation", v); _refresh_node_display(node_id))

		"Sequence":
			_add_prop_int("count", props.get("count", 2), 2, 8, func(v):
				_set_prop(node_id, "count", v); _refresh_node_display(node_id))

		"CallExternal":
			_add_prop_string("method", props.get("method", ""), func(v):
				_set_prop(node_id, "method", v); _refresh_node_display(node_id))
			_add_prop_int("arg_count", props.get("arg_count", 0), 0, 8, func(v):
				_set_prop(node_id, "arg_count", v); _refresh_node_display(node_id))
			_add_prop_string("target_path", props.get("target_path", ""), func(v):
				_set_prop(node_id, "target_path", v); _refresh_node_display(node_id))
			_add_prop_bool("iterate_children", props.get("iterate_children", false), func(v): _set_prop(node_id, "iterate_children", v))
			var pick_btn := Button.new()
			pick_btn.text = "Pick from scene"
			pick_btn.pressed.connect(_on_pick_from_scene.bind(node_id))
			_props_container.add_child(pick_btn)

func _clear_props() -> void:
	for c in _props_container.get_children():
		c.free()

func _add_prop_string(label: String, value: String, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size.x = 90
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_submitted.connect(func(v): on_change.call(v); _mark_dirty())
	edit.focus_exited.connect(func(): on_change.call(edit.text); _mark_dirty())
	row.add_child(lbl)
	row.add_child(edit)
	_props_container.add_child(row)

func _add_prop_bool(label: String, value: bool, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size.x = 90
	var chk := CheckBox.new()
	chk.button_pressed = value
	chk.toggled.connect(func(v): on_change.call(v); _mark_dirty())
	row.add_child(lbl)
	row.add_child(chk)
	_props_container.add_child(row)

func _add_prop_int(label: String, value: int, min_val: int, max_val: int, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size.x = 90
	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.value = value
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(v): on_change.call(int(v)); _mark_dirty())
	row.add_child(lbl)
	row.add_child(spin)
	_props_container.add_child(row)

func _add_prop_enum(label: String, options: Array, current: String, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size.x = 90
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in options.size():
		opt.add_item(options[i], i)
	var idx := options.find(current)
	if idx >= 0:
		opt.select(idx)
	opt.item_selected.connect(func(i): on_change.call(options[i]); _mark_dirty())
	row.add_child(lbl)
	row.add_child(opt)
	_props_container.add_child(row)

func _parse_const_value(text: String, type_name: String) -> Variant:
	match type_name:
		"int":    return text.to_int()
		"float":  return text.to_float()
		"bool":   return text.to_lower() in ["true", "1", "yes"]
		"String": return text.substr(0, 256)
	return text

# ──────────────────────────────────────────────────────────
# Graph data helpers
# ──────────────────────────────────────────────────────────
func _find_node_data(node_id: String) -> Dictionary:
	for n in _current_graph.get("nodes", []):
		if n["id"] == node_id:
			return n
	return {}

func _find_graph_node(node_id: String) -> GraphNode:
	for child in _graph_edit.get_children():
		if child is GraphNode and child.name == node_id:
			return child
	return null

func _set_prop(node_id: String, key: String, value: Variant) -> void:
	for n in _current_graph.get("nodes", []):
		if n["id"] == node_id:
			if not n.has("properties"):
				n["properties"] = {}
			n["properties"][key] = value
			_mark_dirty()
			return

func _set_node_trace(node_id: String, value: bool) -> void:
	for n in _current_graph.get("nodes", []):
		if n["id"] == node_id:
			n["trace"] = value
			_mark_dirty()
			return

func _refresh_node_display(node_id: String) -> void:
	var gn := _find_graph_node(node_id)
	var nd := _find_node_data(node_id)
	if gn == null or nd.is_empty():
		return
	# Remove connections involving this node before rebuilding slots
	var conns_to_remove: Array = []
	for c in _graph_edit.get_connection_list():
		if c["from_node"] == node_id or c["to_node"] == node_id:
			conns_to_remove.append(c)
	for c in conns_to_remove:
		_graph_edit.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
		_remove_connection_data(c["from_node"], c["from_port"], c["to_node"], c["to_port"])

	_setup_node_slots(gn, nd.get("type", ""), nd.get("properties", {}))

func _sync_graph_data_from_edit() -> void:
	_current_graph["connections"] = []
	for conn in _graph_edit.get_connection_list():
		_current_graph["connections"].append({
			"from_node_id": conn["from_node"],
			"from_slot": conn["from_port"],
			"to_node_id": conn["to_node"],
			"to_slot": conn["to_port"]
		})
	var vp := _graph_edit.scroll_offset
	_current_graph["viewport"] = {
		"scroll_x": vp.x, "scroll_y": vp.y, "zoom": _graph_edit.zoom
	}
	for n in _current_graph.get("nodes", []):
		var gn := _find_graph_node(n["id"])
		if gn:
			n["position"] = {"x": gn.position_offset.x, "y": gn.position_offset.y}

func _remove_connection_data(from_id: String, from_slot: int, to_id: String, to_slot: int) -> void:
	var conns: Array = _current_graph.get("connections", [])
	for i in range(conns.size() - 1, -1, -1):
		var c: Dictionary = conns[i]
		if c["from_node_id"] == from_id and c["from_slot"] == from_slot and \
				c["to_node_id"] == to_id and c["to_slot"] == to_slot:
			conns.remove_at(i)

func _mark_dirty() -> void:
	if not _dirty:
		_dirty = true
		_update_title()

func _update_title() -> void:
	var name: String = _current_graph.get("name", "Untitled")
	_status_label.text = ("[*] " if _dirty else "") + name

# ──────────────────────────────────────────────────────────
# Toolbar actions
# ──────────────────────────────────────────────────────────
func _on_run_pressed() -> void:
	if _is_running:
		return
	if _dirty:
		_save_graph()
	var graph_id: String = _current_graph.get("id", "")
	if graph_id.is_empty():
		return
	_is_running = true
	_run_btn.disabled = true
	_stop_btn.disabled = false
	_status_label.text = "Running…"
	_set_edit_mode(false)
	# Передаём контекстный корень напрямую в run(); если не задан — GraphRuntime
	# использует свой _target_scene_root (установлен Main.gd).
	GraphRuntime.run(graph_id, _context_root)

# ──────────────────────────────────────────────────────────
# Context scene
# ──────────────────────────────────────────────────────────
func _on_load_context_pressed() -> void:
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_RESOURCES
	dlg.filters = PackedStringArray(["*.tscn ; Scene files"])
	dlg.file_selected.connect(_load_context_scene)
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered_ratio(0.6)

func _load_context_scene(path: String) -> void:
	# Выгружаем предыдущий инстанс
	if is_instance_valid(_context_root):
		_context_root.queue_free()
		_context_root = null

	var packed: PackedScene = load(path)
	if packed == null:
		push_error("[Editor] Cannot load context scene: %s" % path)
		return

	_context_root = packed.instantiate()
	# Отключаем _ready() и обработку до добавления в дерево,
	# чтобы тестовые сцены не запускали свои графы автоматически.
	_context_root.set_meta("_editor_context", true)
	add_child(_context_root)
	# Скрываем все CanvasItem-потомки (Label, Sprite2D и т.д.)
	_hide_canvas_descendants(_context_root)
	_context_scene_path = path

	var short_name := path.get_file().get_basename()
	_ctx_label.text = short_name
	_ctx_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
	print("[Editor] Context scene loaded: %s" % path)

func _on_stop_pressed() -> void:
	var graph_id: String = _current_graph.get("id", "")
	if not graph_id.is_empty():
		GraphRuntime.cancel(graph_id)

func _on_new_pressed() -> void:
	if _dirty and not _current_graph.get("nodes", []).is_empty():
		_confirm_save_discard(func(): _new_graph(), func(): _new_graph())
		return
	_new_graph()

func _on_delete_pressed() -> void:
	var graph_id: String = _current_graph.get("id", "")
	if graph_id.is_empty():
		return
	var conf := AcceptDialog.new()
	conf.dialog_text = "Delete graph '%s'?" % _current_graph.get("name", graph_id)
	conf.confirmed.connect(func():
		GraphLoader.delete_graph(graph_id)
		_refresh_graph_list()
		if _graph_selector.item_count > 0:
			_load_graph_by_index(0)
		else:
			_new_graph())
	add_child(conf)
	conf.popup_centered()

func _on_duplicate_pressed() -> void:
	_sync_graph_data_from_edit()
	var copy := GraphLoader.duplicate_graph(_current_graph)
	GraphLoader.save_graph(copy)
	_refresh_graph_list()
	_load_graph(copy)

func _on_rename_pressed() -> void:
	var current_name: String = _current_graph.get("name", "")

	# Диалог с полем ввода
	var dlg := ConfirmationDialog.new()
	dlg.title = "Rename Graph"
	dlg.min_size = Vector2i(320, 0)

	# LineEdit размещаем в MarginContainer — безопасно, без доступа к internals диалога
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	var edit := LineEdit.new()
	edit.text = current_name
	edit.select_all()
	edit.custom_minimum_size.x = 300
	margin.add_child(edit)
	dlg.add_child(margin)

	dlg.get_ok_button().text = "Rename"

	dlg.confirmed.connect(func():
		var new_name := edit.text.strip_edges()
		if new_name.is_empty() or new_name == current_name:
			return
		_current_graph["name"] = new_name
		_save_graph()
		_update_title())

	edit.text_submitted.connect(func(_t): dlg.confirmed.emit(); dlg.hide())

	add_child(dlg)
	dlg.popup_centered()
	edit.grab_focus()

func _on_save_pressed() -> void:
	_save_graph()

func _save_graph() -> void:
	_sync_graph_data_from_edit()
	GraphLoader.save_graph(_current_graph)
	_dirty = false
	_refresh_graph_list()
	_update_title()

func _on_graph_selected(idx: int) -> void:
	if _dirty:
		_confirm_save_discard(
			func(): _save_graph(); _load_graph_by_index(idx),
			func(): _load_graph_by_index(idx))
		return
	_load_graph_by_index(idx)

func _confirm_save_discard(on_save: Callable, on_discard: Callable) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Unsaved Changes"
	dlg.dialog_text = "Save changes to '%s'?" % _current_graph.get("name", "graph")
	dlg.get_ok_button().text = "Save"
	dlg.add_button("Discard", true, "discard")
	dlg.confirmed.connect(func(): on_save.call())
	dlg.custom_action.connect(func(action): if action == "discard": on_discard.call())
	add_child(dlg)
	dlg.popup_centered()

func _set_edit_mode(enabled: bool) -> void:
	_new_btn.disabled = not enabled
	_delete_btn.disabled = not enabled
	_duplicate_btn.disabled = not enabled
	_rename_btn.disabled = not enabled
	_save_btn.disabled = not enabled

# ──────────────────────────────────────────────────────────
# GraphEdit signals
# ──────────────────────────────────────────────────────────
func _on_connection_request(from_node: StringName, from_port: int,
		to_node: StringName, to_port: int) -> void:
	# Enforce single connection per input port
	for c in _graph_edit.get_connection_list():
		if c["to_node"] == to_node and c["to_port"] == to_port:
			_graph_edit.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
			_remove_connection_data(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	_graph_edit.connect_node(from_node, from_port, to_node, to_port)
	_current_graph.get_or_add("connections", []).append({
		"from_node_id": String(from_node),
		"from_slot": from_port,
		"to_node_id": String(to_node),
		"to_slot": to_port
	})
	_mark_dirty()

func _on_disconnection_request(from_node: StringName, from_port: int,
		to_node: StringName, to_port: int) -> void:
	_graph_edit.disconnect_node(from_node, from_port, to_node, to_port)
	_remove_connection_data(String(from_node), from_port, String(to_node), to_port)
	_mark_dirty()

func _on_node_selected(node: Node) -> void:
	if node is GraphNode:
		_show_props(node.name)

func _on_node_deselected(_node: Node) -> void:
	_clear_props()
	_props_node_id = ""

func _on_delete_nodes_request(nodes: Array) -> void:
	for node_name in nodes:
		var gn := _find_graph_node(node_name)
		if gn == null:
			continue
		# Remove all connections
		for c in _graph_edit.get_connection_list():
			if c["from_node"] == node_name or c["to_node"] == node_name:
				_graph_edit.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
		# Remove from data
		var nodes_arr: Array = _current_graph.get("nodes", [])
		for i in range(nodes_arr.size() - 1, -1, -1):
			if nodes_arr[i]["id"] == node_name:
				nodes_arr.remove_at(i)
		var conns_arr: Array = _current_graph.get("connections", [])
		for i in range(conns_arr.size() - 1, -1, -1):
			if conns_arr[i]["from_node_id"] == node_name or conns_arr[i]["to_node_id"] == node_name:
				conns_arr.remove_at(i)
		gn.queue_free()
	_mark_dirty()

func _on_node_moved(gn: GraphNode) -> void:
	for n in _current_graph.get("nodes", []):
		if n["id"] == gn.name:
			n["position"] = {"x": gn.position_offset.x, "y": gn.position_offset.y}
	_mark_dirty()

func _on_graph_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_add_pos = (event.position + _graph_edit.scroll_offset) / _graph_edit.zoom
		_add_menu.popup(Rect2i(Vector2i(event.global_position), Vector2i(180, 0)))

func _on_add_menu_id_pressed(id: int) -> void:
	var ntype: String = NODE_TYPES[id]
	_add_node_at(ntype, _add_pos)

func _add_node_at(ntype: String, position: Vector2) -> void:
	var node_data := {
		"id": GraphLoader.new_node_id(),
		"type": ntype,
		"position": {"x": position.x, "y": position.y},
		"properties": _default_props(ntype),
		"trace": false
	}
	_current_graph.get_or_add("nodes", []).append(node_data)
	_add_graph_node(node_data)
	_mark_dirty()

func _default_props(ntype: String) -> Dictionary:
	match ntype:
		"Const":          return {"type": "int", "value": 0}
		"VariableGet":    return {"var_name": ""}
		"VariableSet":    return {"var_name": ""}
		"Math":           return {"operation": "+"}
		"Compare":        return {"operator": "=="}
		"Logic":          return {"operation": "AND"}
		"Sequence":       return {"count": 2}
		"CallExternal":   return {"method": "", "arg_count": 0, "target_path": "", "iterate_children": false}
	return {}

# ──────────────────────────────────────────────────────────
# Pick from scene
# ──────────────────────────────────────────────────────────
func _on_pick_from_scene(node_id: String) -> void:
	var root: Node = _context_root if is_instance_valid(_context_root) else GraphRuntime._target_scene_root
	if root == null or not is_instance_valid(root):
		_show_tooltip_msg("Load a context scene first")
		return
	var dlg := _build_scene_picker(root, node_id)
	add_child(dlg)
	dlg.popup_centered_ratio(0.4)

func _build_scene_picker(root: Node, node_id: String) -> Window:
	var win := Window.new()
	win.title = "Pick Node"
	win.size = Vector2i(300, 400)
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win.add_child(vbox)
	var tree := Tree.new()
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tree)
	var root_item := tree.create_item()
	_populate_tree(tree, root_item, root, root)
	var ok_btn := Button.new()
	ok_btn.text = "Select"
	vbox.add_child(ok_btn)
	ok_btn.pressed.connect(func():
		var sel := tree.get_selected()
		if sel:
			var path := str(root.get_path_to(sel.get_metadata(0)))
			_set_prop(node_id, "target_path", path)
			_show_props(node_id)
			_mark_dirty()
		win.queue_free())
	win.close_requested.connect(func(): win.queue_free())
	return win

func _populate_tree(tree: Tree, parent_item: TreeItem, node: Node, root: Node) -> void:
	for child in node.get_children():
		var item := tree.create_item(parent_item)
		item.set_text(0, child.name)
		item.set_metadata(0, child)
		_populate_tree(tree, item, child, root)

func _show_tooltip_msg(msg: String) -> void:
	var lbl := Label.new()
	lbl.text = msg
	var popup := PopupPanel.new()
	popup.add_child(lbl)
	add_child(popup)
	popup.popup_centered()
	get_tree().create_timer(2.0).timeout.connect(popup.queue_free)

# ──────────────────────────────────────────────────────────
# Runtime signal handlers
# ──────────────────────────────────────────────────────────
func _on_graph_started(_graph_id: String) -> void:
	pass

func _on_graph_finished(graph_id: String) -> void:
	if graph_id != _current_graph.get("id", ""):
		return
	_is_running = false
	_run_btn.disabled = false
	_stop_btn.disabled = true
	_status_label.text = "Finished"
	_set_edit_mode(true)

func _on_graph_cancelled(graph_id: String) -> void:
	if graph_id != _current_graph.get("id", ""):
		return
	_is_running = false
	_run_btn.disabled = false
	_stop_btn.disabled = true
	_status_label.text = "Cancelled"
	_set_edit_mode(true)
