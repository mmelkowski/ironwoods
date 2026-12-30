class_name HeroStats
extends RefCounted
## The one place that computes a hero's stats with the items he wears. Everything that
## needs them asks here instead of reading CharacterData directly.


static func get_max_health(hero: CharacterData, item_ids: Array) -> int:
	var total := hero.max_health
	for id in item_ids:
		var item := GameState.items.get_item(id)
		if item != null:
			total += item.get_max_health_bonus()
	return maxi(total, 1)  # a drawback never brings a hero to 0


static func get_starting_armor(hero: CharacterData, item_ids: Array) -> int:
	var total := hero.starting_armor
	for id in item_ids:
		var item := GameState.items.get_item(id)
		if item != null:
			total += item.get_armor_bonus()
	return maxi(total, 0)
