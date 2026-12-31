@tool
class_name RecipeData
extends Resource
## Base of everything bought once at a hub building and kept for good.
## A subclass says which building sells it and where the profile stores it.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D

@export_group("Purchase")
## Level the building needs to sell it.
@export_range(1, 20) var required_level: int = 1
## Paid once: { resource id: amount }. Empty = free.
@export var cost: Dictionary[StringName, int] = {}

@export_group("Unlock")
## Can be bought from the start.
@export var unlocked_by_default: bool = false
## Otherwise unlocked when all of these are met (e.g. a completed expedition).
## Empty = only a quest or reward can unlock it (PlayerProfile.unlock_recipe).
@export var unlock_conditions: Array[UnlockCondition] = []
## What to tell the player while it is locked. Empty = built from the conditions.
@export var unlock_hint: String = ""


func is_unlocked(profile: PlayerProfile) -> bool:
	if unlocked_by_default or profile.is_recipe_unlocked(id):
		return true
	if unlock_conditions.is_empty():
		return false
	for condition in unlock_conditions:
		if condition != null and not condition.is_met(profile):
			return false
	return true


func get_unlock_text(profile: PlayerProfile) -> String:
	if unlock_hint != "":
		return unlock_hint
	var lines: Array[String] = []
	for condition in unlock_conditions:
		if condition != null and not condition.is_met(profile):
			lines.append(condition.describe())
	return "\n".join(lines) if not lines.is_empty() else "Not discovered yet"


# --- To override ---

## Id of the building that sells it.
func get_building_id() -> StringName:
	return &""


func is_owned(_profile: PlayerProfile) -> bool:
	return false


func add_to(_profile: PlayerProfile) -> void:
	pass


## Short text for the player.
func describe_effects() -> String:
	return ""
