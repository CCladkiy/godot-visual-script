extends Node

## Minimal stub attached at runtime to enemy nodes in TestScene03.
## Delegates take_hit() back to the owner scene.

func take_hit() -> void:
	var owner_ref: Node = get_meta("owner_ref")
	var idx: int = get_meta("enemy_idx")
	if is_instance_valid(owner_ref) and owner_ref.has_method("_on_enemy_hit"):
		owner_ref._on_enemy_hit(idx)
