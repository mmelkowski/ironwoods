class_name HeroStats
extends RefCounted
## The one place that computes a hero's stats with the items he wears and the meal of the team. Everything that
## needs them asks here instead of reading CharacterData directly.


static func get_max_health(hero: CharacterData, item_ids: Array) -> int:
	var total := hero.max_health
	for id in item_ids:
		var item := GameState.items.get_item(id)
		if item != null:
			total += item.get_max_health_bonus()
	var meal := _get_meal(hero)
	if meal != null:
		total += meal.get_max_health_bonus()
	return maxi(total, 1)  # a drawback never brings a hero to 0


static func get_starting_armor(hero: CharacterData, item_ids: Array) -> int:
	var total := hero.starting_armor
	for id in item_ids:
		var item := GameState.items.get_item(id)
		if item != null:
			total += item.get_armor_bonus()
	var meal := _get_meal(hero)
	if meal != null:
		total += meal.get_armor_bonus()
	return maxi(total, 0)


## Meals are for heroes only: enemies and neutrals never get them.
static func _get_meal(hero: CharacterData) -> MealData:
	if hero.team != CharacterData.Team.ALLY:
		return null
	return GameState.get_active_meal()
