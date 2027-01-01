class_name HeroSlot
extends PanelContainer
## One of the team spots: name above, full sprite, stats and item slots below.
##
## Scene (hero_slot.tscn):
##   HeroSlot (PanelContainer, this script)
##   └── VBoxContainer
##       ├── NameLabel   (Label, centered)
##       ├── SpriteRect  (TextureRect: Expand Mode = Ignore Size, Stretch Mode = Keep Aspect
##       │                Centered, Size Flags Vertical = Expand + Fill)
##       ├── StatsLabel  (Label, centered)
##       └── InventorySlotsContainer (HBoxContainer, empty: filled by this script)
## The four named nodes use "Access as Unique Name".

signal clicked(slot: HeroSlot)
signal item_slot_pressed(slot: HeroSlot, index: int)

const EMPTY_TINT := Color(1, 1, 1, 0.35)
const ITEM_SLOT_SIZE := 80
const ITEM_COLUMN_WIDTH := 100
const ITEM_NAME_HEIGHT := 28

@onready var name_label: Label = %NameLabel
@onready var sprite_rect: TextureRect = %SpriteRect
@onready var stats_label: Label = %StatsLabel
@onready var inventory: HBoxContainer = %InventorySlotsContainer


func _ready() -> void:
	# Every spot takes an equal share of the row, empty or not,
	# so nothing moves when a hero is picked or removed.
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_stretch_ratio = 1.0

	# A label's minimum width follows its text. Without this, a long name or
	# stat line would make its column wider than the others.
	for label in [name_label, stats_label]:
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	inventory.alignment = BoxContainer.ALIGNMENT_CENTER
	inventory.mouse_filter = Control.MOUSE_FILTER_STOP  # a missed click must not remove the hero
	# Same height with or without a hero, so the sprites keep the same size
	inventory.custom_minimum_size.y = ITEM_SLOT_SIZE + ITEM_NAME_HEIGHT


## null empties the slot. item_ids has one entry per item slot (&"" = nothing).
func set_hero(hero: CharacterData, item_ids: Array = []) -> void:
	_show_item_slots(item_ids)
	if hero == null:
		name_label.text = "Empty"
		sprite_rect.texture = null
		stats_label.text = ""
		modulate = EMPTY_TINT
		return

	name_label.text = hero.display_name
	sprite_rect.texture = hero.get_sprite_texture()
	stats_label.text = "Health: %d\nArmor: %d\nStatuses: %s\nCards: %d" % [
		HeroStats.get_max_health(hero, item_ids), HeroStats.get_starting_armor(hero, item_ids),
		_format_statuses(hero.starting_statuses), HeroDeck.get_cards(hero).size()]
	modulate = Color.WHITE


func _show_item_slots(item_ids: Array) -> void:
	for child in inventory.get_children():
		inventory.remove_child(child)
		child.queue_free()

	for index in item_ids.size():
		var item := GameState.items.get_item(item_ids[index])

		var column := VBoxContainer.new()
		column.custom_minimum_size.x = ITEM_COLUMN_WIDTH
		column.mouse_filter = Control.MOUSE_FILTER_STOP

		var button := Button.new()
		button.custom_minimum_size = Vector2(ITEM_SLOT_SIZE, ITEM_SLOT_SIZE)
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if item == null:
			button.text = "+"
		elif item.icon == null:
			button.text = "?"
		else:
			button.icon = item.icon
			button.expand_icon = true
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if item != null:
			button.tooltip_text = item.describe_effects()
		button.pressed.connect(func() -> void: item_slot_pressed.emit(self, index))
		column.add_child(button)

		var title := Label.new()
		title.text = item.display_name if item != null else ""
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		column.add_child(title)

		inventory.add_child(column)


## "Evasion 2, Bleeding 1", or "-" when the hero starts without any status.
func _format_statuses(statuses: Dictionary) -> String:
	var parts: Array[String] = []
	for status: StatusData in statuses:
		var title := status.display_name if status.display_name != "" else str(status.id)
		parts.append("%s %d" % [title, statuses[status]])
	return ", ".join(parts) if not parts.is_empty() else "-"


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		clicked.emit(self)
