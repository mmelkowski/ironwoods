@tool
extends EditorScript
## Run with File > Run. Creates the three items and the item catalog.
## Running it again overwrites them, but keeps the icons already assigned.

const ITEM_DIR := "res://data/items"


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ITEM_DIR)
	var items: Array[ItemData] = []
	items.append(_make_item(&"iron_plate", "Iron Plate", _cost(2, 4), [_armor(10)]))
	items.append(_make_item(&"blood_armor", "Blood Armor", _cost(4, 6), [_armor(20), _health(-25)]))
	items.append(_make_item(&"ox_amulet", "Ox Amulet", _cost(6, 2), [_health(20)]))

	var catalog := ItemCatalog.new()
	catalog.items.assign(items)
	ResourceSaver.save(catalog, ItemCatalog.PATH)
	catalog.validate()
	EditorInterface.get_resource_filesystem().scan()
	print("Items created: %d" % items.size())


func _make_item(id: StringName, title: String, cost: Dictionary[StringName, int], effects: Array) -> ItemData:
	var path := "%s/%s.tres" % [ITEM_DIR, id]
	var item := ItemData.new()
	item.id = id
	item.display_name = title
	item.cost = cost
	item.effects.assign(effects)
	if ResourceLoader.exists(path):
		var old := load(path) as ItemData
		if old != null:
			item.icon = old.icon
	ResourceSaver.save(item, path)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as ItemData


func _cost(wood: int, stone: int) -> Dictionary[StringName, int]:
	var cost: Dictionary[StringName, int] = {}
	cost[&"wood"] = wood
	cost[&"stone"] = stone
	return cost


func _armor(amount: int) -> ItemStartingArmor:
	var effect := ItemStartingArmor.new()
	effect.amount = amount
	return effect


func _health(amount: int) -> ItemMaxHealth:
	var effect := ItemMaxHealth.new()
	effect.amount = amount
	return effect
