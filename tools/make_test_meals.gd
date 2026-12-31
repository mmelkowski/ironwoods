@tool
extends EditorScript
## One-shot helper that creates the test meals and the meal catalog.
## Open this script in the script editor and use File > Run (Ctrl+Shift+X).
## Running it again overwrites these meals but keeps the assigned icons.

const MEALS_DIR := "res://data/meals"


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(MEALS_DIR)
	var catalog := MealCatalog.new()

	var stew := _meal(&"hearty_stew", "Hearty Stew", {&"wood": 4, &"stone": 2},
			[_max_health(15)])
	stew.unlocked_by_default = true
	catalog.meals.append(_save(stew))

	var feast := _meal(&"dwarven_feast", "Dwarven Feast", {&"wood": 4, &"stone": 6},
			[_armor(15), _max_health(-15)])
	feast.unlocked_by_default = true
	catalog.meals.append(_save(feast))

	var banquet := _meal(&"heros_banquet", "Hero's Banquet", {&"wood": 10, &"stone": 8},
			[_max_health(20), _armor(10)])
	var condition := UnlockCompletedExpedition.new()
	condition.expedition_id = &"first_expedition"
	banquet.unlock_conditions.append(condition)
	catalog.meals.append(_save(banquet))

	if ResourceSaver.save(catalog, MealCatalog.PATH) != OK:
		push_error("make_test_meals: couldn't save %s" % MealCatalog.PATH)
		return
	catalog.validate()
	EditorInterface.get_resource_filesystem().scan()
	print("Meals saved. Catalog: %s" % MealCatalog.PATH)


func _meal(id: StringName, display_name: String, cost: Dictionary, effects: Array) -> MealData:
	var meal := MealData.new()
	meal.id = id
	meal.display_name = display_name
	for resource_id in cost:
		meal.cost[resource_id] = cost[resource_id]
	for effect in effects:
		meal.effects.append(effect)
	return meal


func _max_health(amount: int) -> ItemMaxHealth:
	var effect := ItemMaxHealth.new()
	effect.amount = amount
	return effect


func _armor(amount: int) -> ItemStartingArmor:
	var effect := ItemStartingArmor.new()
	effect.amount = amount
	return effect


## Saves a meal as its own .tres and returns the saved resource (the one the catalog references).
func _save(meal: MealData) -> MealData:
	var path := "%s/%s.tres" % [MEALS_DIR, meal.id]
	if ResourceLoader.exists(path):
		var old := ResourceLoader.load(path) as MealData
		if old != null:
			meal.icon = old.icon
	if ResourceSaver.save(meal, path) != OK:
		push_error("make_test_meals: couldn't save %s" % path)
		return meal
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as MealData
