@tool
class_name ItemEffect
extends Resource
## Base of what a forged item does to the hero who wears it. A new kind of effect
## is a new script extending this one: override describe() and the matching getter.


## Short text for the player, e.g. "+20 max health".
func describe() -> String:
	return ""


## Added to the max health of the wearer (negative for a drawback).
func get_max_health_bonus() -> int:
	return 0


## Armor the wearer gets at the start of each battle.
func get_armor_bonus() -> int:
	return 0
