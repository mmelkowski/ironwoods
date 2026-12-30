@tool
class_name ItemMaxHealth
extends ItemEffect
## Raises or lowers the max health of the wearer.

@export var amount: int = 0


func describe() -> String:
	return "%+d max health" % amount


func get_max_health_bonus() -> int:
	return amount
