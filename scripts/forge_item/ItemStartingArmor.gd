@tool
class_name ItemStartingArmor
extends ItemEffect
## Armor at the start of each battle.

@export_range(0, 999) var amount: int = 0


func describe() -> String:
	return "+%d armor each battle" % amount


func get_armor_bonus() -> int:
	return amount
