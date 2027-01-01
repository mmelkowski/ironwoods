class_name PlayerProfile
extends RefCounted
## Everything that persists between expeditions: who is unlocked, what is in the
## stock, what the hub has. Plain data only (ids, numbers, lists), so the save
## system can store it as it is. Heroes and places are referenced by id, never
## by resource.

signal resources_changed
signal locations_changed  # a place was unlocked or a building level changed

var unlocked_heroes: Array[StringName] = []
var resources: Dictionary = {}           # resource id (&"wood") -> amount (int)
var unlocked_locations: Array[StringName] = []  # hub places (&"forge")
var upgrade_levels: Dictionary = {}      # upgrade id -> level (int)
var completed_expeditions: Array[StringName] = []  # expeditions finished at least once (&"first_expedition")
var crafted_items: Array[StringName] = []  # items made at the forge (&"ox_amulet")
var learned_meals: Array[StringName] = []  # meals bought at the tavern (&"hearty_stew")
var selected_meal: StringName = &""        # meal of the next expedition (&"" = none)
var unlocked_recipes: Array[StringName] = []  # recipes given by a quest or a reward
var hero_decks: Dictionary = {}          # hero id -> Array[StringName] of card ids (repeats = copies)


# --- Heroes ---

func unlock_hero(id: StringName) -> void:
	if not unlocked_heroes.has(id):
		unlocked_heroes.append(id)


func is_hero_unlocked(id: StringName) -> bool:
	return unlocked_heroes.has(id)


# --- Resources ---

func get_resource(id: StringName) -> int:
	return resources.get(id, 0)


func add_resource(id: StringName, amount: int) -> void:
	resources[id] = get_resource(id) + amount
	resources_changed.emit()


## cost: { resource id: amount }
func can_afford(cost: Dictionary) -> bool:
	for id in cost:
		if get_resource(id) < cost[id]:
			return false
	return true


## Pays the cost if the stock allows it. Returns false (and takes nothing) otherwise.
func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for id in cost:
		resources[id] = get_resource(id) - cost[id]
	resources_changed.emit()
	return true


# --- Hub ---

func unlock_location(id: StringName) -> void:
	if not unlocked_locations.has(id):
		unlocked_locations.append(id)
		locations_changed.emit()


func is_location_unlocked(id: StringName) -> bool:
	return unlocked_locations.has(id)


func get_upgrade_level(id: StringName) -> int:
	return upgrade_levels.get(id, 0)


func set_upgrade_level(id: StringName, level: int) -> void:
	upgrade_levels[id] = level
	locations_changed.emit()


# --- Expeditions ---

## Remembers that an expedition was completed (it can unlock others, see UnlockCompletedExpedition).
func complete_expedition(id: StringName) -> void:
	if not completed_expeditions.has(id):
		completed_expeditions.append(id)


func is_expedition_completed(id: StringName) -> bool:
	return completed_expeditions.has(id)


# --- Items ---

func add_item(id: StringName) -> void:
	if not crafted_items.has(id):
		crafted_items.append(id)


func has_item(id: StringName) -> bool:
	return crafted_items.has(id)


# --- Meals and recipes ---

func add_meal(id: StringName) -> void:
	if not learned_meals.has(id):
		learned_meals.append(id)


func has_meal(id: StringName) -> bool:
	return learned_meals.has(id)


## Makes a recipe available to buy (for quests and rewards).
func unlock_recipe(id: StringName) -> void:
	if not unlocked_recipes.has(id):
		unlocked_recipes.append(id)


func is_recipe_unlocked(id: StringName) -> bool:
	return unlocked_recipes.has(id)


# --- Decks ---

## The card ids chosen for a hero (empty = never edited). Read it through HeroDeck.
func get_hero_deck(hero_id: StringName) -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(hero_decks.get(hero_id, []))
	return ids


func set_hero_deck(hero_id: StringName, card_ids: Array[StringName]) -> void:
	hero_decks[hero_id] = card_ids.duplicate()


# --- Saving ---

func to_dict() -> Dictionary:
	var decks := {}
	for hero_id: StringName in hero_decks:
		decks[String(hero_id)] = SaveUtils.to_strings(get_hero_deck(hero_id))
	return {
		"hero_decks": decks,
		"unlocked_heroes": SaveUtils.to_strings(unlocked_heroes),
		"resources": SaveUtils.dict_to_json(resources),
		"unlocked_locations": SaveUtils.to_strings(unlocked_locations),
		"upgrade_levels": SaveUtils.dict_to_json(upgrade_levels),
		"completed_expeditions": SaveUtils.to_strings(completed_expeditions),
		"crafted_items": SaveUtils.to_strings(crafted_items),
		"learned_meals": SaveUtils.to_strings(learned_meals),
		"selected_meal": String(selected_meal),
		"unlocked_recipes": SaveUtils.to_strings(unlocked_recipes),
	}


## Missing entries (a save from an older version) simply stay empty.
static func from_dict(data: Dictionary) -> PlayerProfile:
	var profile := PlayerProfile.new()
	profile.unlocked_heroes = SaveUtils.to_names(data.get("unlocked_heroes"))
	profile.resources = SaveUtils.int_dict_from_json(data.get("resources"))
	profile.unlocked_locations = SaveUtils.to_names(data.get("unlocked_locations"))
	profile.upgrade_levels = SaveUtils.int_dict_from_json(data.get("upgrade_levels"))
	profile.completed_expeditions = SaveUtils.to_names(data.get("completed_expeditions"))
	profile.crafted_items = SaveUtils.to_names(data.get("crafted_items"))
	profile.learned_meals = SaveUtils.to_names(data.get("learned_meals"))
	profile.selected_meal = StringName(str(data.get("selected_meal", "")))
	profile.unlocked_recipes = SaveUtils.to_names(data.get("unlocked_recipes"))
	var decks: Dictionary = data.get("hero_decks", {})
	for hero_id: String in decks:
		profile.set_hero_deck(StringName(hero_id), SaveUtils.to_names(decks[hero_id]))
	return profile
