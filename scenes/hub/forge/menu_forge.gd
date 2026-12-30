extends HubMenu
## The forge: spend resources to craft items.
##
## Scene: a Control (this script) with a close button and a VBoxContainer named
## ItemList ("Access as Unique Name") where the rows are built. Optional: a
## ResourceBar to show the stock while crafting.

const ICON_SIZE := Vector2(64, 64)

@onready var item_list: Container = %ItemList


func _ready() -> void:
	super._ready()  # keeps the close button working
	_fill_list()


## One row per item of the catalog. Items above the forge level stay visible.
func _fill_list() -> void:
	print("menu_forge.gd::_fill_list::IN")
	for child in item_list.get_children():
		item_list.remove_child(child)
		child.queue_free()

	for item in GameState.items.items:
		if item != null:
			item_list.add_child(_make_row(item))


func _make_row(item: ItemData) -> Control:
	print("menu_forge.gd::_make_row::IN")
	print("menu_forge.gd::_make_row::item", item.display_name, item)
	var row := HBoxContainer.new()

	var icon := TextureRect.new()
	icon.texture = item.icon
	icon.custom_minimum_size = ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	row.add_child(icon)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.text = item.display_name
	info.add_child(title)
	var detail := Label.new()
	detail.text = item.describe_effects()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(detail)
	row.add_child(info)
	print("menu_forge.gd::_make_row::IN2")

	var owned := GameState.profile.has_item(item.id)
	if not owned:
		var cost := Label.new()
		cost.text = ResourceBar.describe(item.cost)
		row.add_child(cost)

	var button := Button.new()
	if owned:
		button.text = "Crafted"
	elif GameState.get_building_level(GameState.FORGE_ID) < item.forge_level:
		button.text = "Needs forge level %d" % item.forge_level
	else:
		button.text = "Craft"
	button.disabled = not GameState.can_craft_item(item)
	button.pressed.connect(_on_craft_pressed.bind(item))
	row.add_child(button)
	print("menu_forge.gd::_make_row::OUT")
	return row


func _on_craft_pressed(item: ItemData) -> void:
	if GameState.craft_item(item):
		_fill_list()
