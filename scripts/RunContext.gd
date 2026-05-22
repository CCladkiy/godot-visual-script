class_name RunContext

var graph_id: String = ""
var target_scene_root: Node = null
var variables: Dictionary = {}
var value_cache: Dictionary = {}
var flow_step_counter: int = 0
var cancelled: bool = false
var loop_indices: Dictionary = {}  # node_id -> current int index
