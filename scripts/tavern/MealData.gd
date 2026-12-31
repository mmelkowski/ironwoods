@tool
class_name MealData
extends RecipeData
## A tavern meal. The whole team takes it for one expedition.
## Its effects are the same resources as the item effects; a drawback is a negative one.

@export var effects: Array[ItemEffect] = []


func get_building_id() -> StringName:
	return &"tavern"


func is_owned(profile: PlayerProfile) -> bool:
	return profile.has_meal(id)


func add_to(profile: PlayerProfile) -> void:
	profile.add_meal(id)


func describe_effects() -> String:
	var parts: Array[String] = []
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
