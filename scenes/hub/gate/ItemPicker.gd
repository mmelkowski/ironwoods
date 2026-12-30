class_name ItemPicker
extends PopupPanel
## The list of crafted items shown when an inventory slot is clicked. Built in code.
## Clicking outside closes it without changing anything.

## &"" means "remove the item of this slot".
signal item_chosen(item_id: StringName)

const SIZE := Vector2i(520, 440)
const ICON_WIDTH := 48


func _init() -> void:
	popup_hide.connect(queue_free)


## current: item in the clicked slot (&"" if empty). wearers: item id -> name of the hero.
## Call after adding the picker to the scene.
func open(current: StringName, wearers: Dictionary) -> void:
	var content := VBoxContainer.new()
	add_child(content)

	var item_title := Label.new()
	item_title.text = "Choose an item"
	item_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(item_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var count := 0
	for item in GameState.items.items:
		if item == null or not GameState.profile.has_item(item.id):
			continue
		list.add_child(_make_button(item, current, wearers))
		count += 1
	if count == 0:
		var empty := Label.new()
		empty.text = "No item yet. Craft some at the forge."
		list.add_child(empty)

	if current != &"":
		var remove := Button.new()
		remove.text = "Remove"
		remove.pressed.connect(_choose.bind(&""))
		content.add_child(remove)

	popup_centered(SIZE)


func _make_button(item: ItemData, current: StringName, wearers: Dictionary) -> Button:
	var button := Button.new()
	button.text = "%s\n%s" % [item.display_name, item.describe_effects()]
	if item.id == current:
		button.text += "\n(in this slot)"
		button.disabled = true
	elif wearers.has(item.id):
		button.text += "\n(worn by %s, will be moved)" % wearers[item.id]
	button.icon = item.icon
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	button.add_theme_constant_override("icon_max_width", ICON_WIDTH)
	button.pressed.connect(_choose.bind(item.id))
	return button


func _choose(item_id: StringName) -> void:
	item_chosen.emit(item_id)
	hide()  # popup_hide frees the picker
