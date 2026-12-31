@tool
class_name MealCatalog
extends Resource
## Every meal of the game.

const PATH := "res://data/meal_catalog.tres"

@export var meals: Array[MealData] = []


func get_meal(id: StringName) -> MealData:
	for meal in meals:
		if meal != null and meal.id == id:
			return meal
	return null


## Warnings in Output for empty entries, missing ids and duplicates.
func validate() -> void:
	var seen: Array[StringName] = []
	for meal in meals:
		if meal == null:
			push_warning("MealCatalog: empty entry.")
			continue
		if meal.id == &"":
			push_warning("MealCatalog: a meal has no id.")
		elif seen.has(meal.id):
			push_warning("MealCatalog: duplicated id '%s'." % meal.id)
		seen.append(meal.id)
		if meal.unlock_conditions.has(null):
			push_warning("MealCatalog: '%s' has an empty unlock condition." % meal.id)
