class_name RecipeMenu
extends HubMenu
## Base of a hub menu that sells recipes (RecipeData) for resources.
##
## Scene: a Control with a close button and a VBoxContainer named ItemList
## ("Access as Unique Name"). Optional: a ResourceBar to show the stock.

const ICON_SIZE := Vector2(64, 64)

@onready var item_list: Container = %ItemList


func _ready() -> void:
	super._ready()  # keeps the close button working
	_fill_list()


# --- To override ---

func _get_recipes() -> Array[RecipeData]:
	return []


func _get_buy_text() -> String:
	return "Buy"


## What stands in place of the buy button once the recipe is owned.
func _make_owned_button(_recipe: RecipeData) -> Button:
	var button := Button.new()
	button.text = "Owned"
	button.disabled = true
	return button


# --- List ---

func _fill_list() -> void:
	for child in item_list.get_children():
		item_list.remove_child(child)
		child.queue_free()

	for recipe in _get_recipes():
		item_list.add_child(_make_row(recipe))


func _make_row(recipe: RecipeData) -> Control:
	var owned := recipe.is_owned(GameState.profile)
	var locked := not owned and not recipe.is_unlocked(GameState.profile)
	var row := HBoxContainer.new()

	var icon := TextureRect.new()
	icon.texture = recipe.icon
	icon.custom_minimum_size = ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if locked:
		icon.modulate = Color.BLACK  # silhouette
	row.add_child(icon)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.text = "???" if locked else recipe.display_name
	info.add_child(title)
	var detail := Label.new()
	detail.text = recipe.get_unlock_text(GameState.profile) if locked else recipe.describe_effects()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(detail)
	row.add_child(info)

	if owned:
		row.add_child(_make_owned_button(recipe))
		return row

	if not locked:
		var cost := Label.new()
		cost.text = ResourceBar.describe(recipe.cost) if not recipe.cost.is_empty() else "Free"
		row.add_child(cost)

	var button := Button.new()
	if locked:
		button.text = "Locked"
	elif GameState.get_building_level(recipe.get_building_id()) < recipe.required_level:
		button.text = "Needs level %d" % recipe.required_level
	else:
		button.text = _get_buy_text()
	button.disabled = not GameState.can_buy_recipe(recipe)
	button.pressed.connect(_on_buy_pressed.bind(recipe))
	row.add_child(button)
	return row


func _on_buy_pressed(recipe: RecipeData) -> void:
	if GameState.buy_recipe(recipe):
		_fill_list()
