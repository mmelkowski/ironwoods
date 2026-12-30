@tool
class_name ItemCatalog
extends Resource
## Every item of the game (res://data/item_catalog.tres).

const PATH := "res://data/item_catalog.tres"

@export var items: Array[ItemData] = []


func get_item(id: StringName) -> ItemData:
	for item in items:
		if item != null and item.id == id:
			return item
	return null


func validate() -> void:
	var seen: Array[StringName] = []
	for item in items:
		if item == null:
			push_warning("ItemCatalog: empty entry.")
			continue
		if item.id == &"":
			push_warning("ItemCatalog: an item has no id (%s)." % item.display_name)
		elif seen.has(item.id):
			push_warning("ItemCatalog: duplicated id '%s'." % item.id)
		seen.append(item.id)
		if item.effects.is_empty() or item.effects.has(null):
			push_warning("ItemCatalog: '%s' has no effect or an empty one." % item.id)
