extends Node

@export var hp: int = 100

func apply_damage(amount: Variant) -> void:
	var dmg := int(amount)
	hp -= dmg
	print("[Player] apply_damage(%d) → hp = %d" % [dmg, hp])
