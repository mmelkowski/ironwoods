@tool
class_name ItemData
extends Resource
## An item the forge can craft. Crafted once, then owned for good.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D
## Level the forge needs to craft it.
@export_range(1, 20) var forge_level: int = 1
## Paid from the hub stock: resource id -> amount.
@export var cost: Dictionary[StringName, int] = {}
## Bonuses and drawbacks.
@export var effects: Array[ItemEffect] = []


## Every effect on one line, e.g. "+20 armor each battle, -25 max health".
func describe_effects() -> String:
	var parts: PackedStringArray = []
	for effect in effects:
		if effect != null:
			parts.append(effect.describe())
	return ", ".join(parts)


func get_max_health_bonus() -> int:
	var total := 0
	for effect in effects:
		if effect != null:
			total += effect.get_max_health_bonus()
	return total


func get_armor_bonus() -> int:
	var total := 0
	for effect in effects:
		if effect != null:
			total += effect.get_armor_bonus()
	return total
