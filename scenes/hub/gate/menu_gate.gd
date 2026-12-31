extends HubMenu
## Team selection of an expedition: pick the heroes that go.
## Left third: the heroes you own. Right two thirds: the team as it is built.
## The WorldMap opens this menu and sets `expedition_id` before adding it to the scene.

const TEAM_SIZE := 3
## Used only when the menu is opened without a destination (testing it alone).
const DEFAULT_EXPEDITION_ID := &"first_expedition"

## The expedition that starts when the team is launched (set by the WorldMap).
var expedition_id: StringName = DEFAULT_EXPEDITION_ID
## Optional: a Label that shows the name of the chosen expedition.
@export var title_label: Label
## Optional: a Label that shows the meal chosen at the tavern.
@export var meal_label: Label
## Optional: a Button that removes the meal without going back to the tavern.
@export var clear_meal_button: Button

@export var hero_portrait_scene: PackedScene   # hero_portrait.tscn
@export var hero_slot_scene: PackedScene       # hero_slot.tscn
## The GridContainer of the left side (columns = 3). Filled by this script.
@export var hero_grid: GridContainer
## The container of the right side that holds the team spots. Filled by this script.
@export var team_slots: Container
@export var launch_button: Button
## Height of a hero portrait relative to its width (1.0 = square). The portraits are
## sized so that the grid columns exactly fill the width of the left panel.
@export var portrait_aspect := 1.0

## The chosen heroes, in the order they were picked.
var selected_team: Array[CharacterData] = []

## Items of the picked heroes: hero id -> Array[StringName], one entry per item slot.
## Forgotten when the menu closes or the hero is removed from the team.
var _equipment: Dictionary = {}

var _portraits: Array[HeroPortrait] = []
var _slots: Array[HeroSlot] = []


func _ready() -> void:
	super._ready()  # keeps the close button working

	_build_grid()
	_setup_grid_fit()
	_build_slots()
	launch_button.pressed.connect(launch)
	_refresh_team()

	if title_label != null:
		var expedition := GameState.expeditions.get_expedition(expedition_id)
		title_label.text = expedition.display_name if expedition != null else ""

	if clear_meal_button != null:
		clear_meal_button.pressed.connect(_on_clear_meal_pressed)
	_refresh_meal()


func _refresh_meal() -> void:
	var meal := GameState.get_active_meal()
	if meal_label != null:
		meal_label.text = "Meal: none" if meal == null \
				else "Meal: %s (%s)" % [meal.display_name, meal.describe_effects()]
	if clear_meal_button != null:
		clear_meal_button.disabled = meal == null


func _on_clear_meal_pressed() -> void:
	GameState.select_meal(&"")
	_refresh_meal()
	_refresh_team()  # health and armor shown without the meal


func launch() -> void:
	if selected_team.size() < TEAM_SIZE:
		return
	if GameState.expeditions.get_expedition(expedition_id) == null:
		push_error("menu_gate: the expedition '%s' doesn't exist." % expedition_id)
		return
	GameState.start_run(expedition_id, selected_team)
	for hero in selected_team:
		var worn: Array[StringName] = []
		for item_id in _get_item_slots(hero):
			if item_id != &"":
				worn.append(item_id)
		GameState.run.equip(hero, worn)
	SceneManager.go_to(&"expedition")


## Heroes the player owns. Locked heroes are never listed, so the grid doesn't
## reveal how many are left to unlock.
func _get_available_heroes() -> Array[CharacterData]:
	return GameState.get_unlocked_heroes()


func _build_grid() -> void:
	for hero in _get_available_heroes():
		var portrait: HeroPortrait = hero_portrait_scene.instantiate()
		portrait.setup(hero)
		portrait.pressed.connect(_on_portrait_pressed.bind(portrait))
		hero_grid.add_child(portrait)
		_portraits.append(portrait)


## The portraits are resized to fill the width of the left panel (no horizontal scrolling,
## the list scrolls vertically if there are many heroes). Re-done whenever the panel is resized.
func _setup_grid_fit() -> void:
	var scroll := hero_grid.get_parent() as ScrollContainer
	if scroll == null:
		return
	hero_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.resized.connect(_fit_grid)
	_fit_grid.call_deferred()  # the layout is not computed yet during _ready


func _fit_grid() -> void:
	var scroll := hero_grid.get_parent() as ScrollContainer
	if scroll == null or hero_grid.columns <= 0:
		return
	var gap := hero_grid.get_theme_constant("h_separation")
	# Keeps room for the vertical scrollbar so it never forces a horizontal one.
	var available := scroll.size.x - scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var cell := floorf((available - gap * (hero_grid.columns - 1)) / hero_grid.columns)
	if cell <= 0.0:
		return
	for portrait in _portraits:
		portrait.custom_minimum_size = Vector2(cell, cell * portrait_aspect)


func _build_slots() -> void:
	for i in TEAM_SIZE:
		var slot: HeroSlot = hero_slot_scene.instantiate()
		slot.clicked.connect(_on_slot_clicked)
		slot.item_slot_pressed.connect(_on_item_slot_pressed)
		team_slots.add_child(slot)
		_slots.append(slot)


## Click a hero to add him, click him again to remove him.
func _on_portrait_pressed(portrait: HeroPortrait) -> void:
	var hero := portrait.hero
	if selected_team.has(hero):
		selected_team.erase(hero)
		_equipment.erase(hero.id)
	elif selected_team.size() < TEAM_SIZE:
		selected_team.append(hero)
	_refresh_team()  # also puts back the button state if the team was full


## Click a filled spot to remove its hero (the others move up).
func _on_slot_clicked(slot: HeroSlot) -> void:
	var index := _slots.find(slot)
	if index < selected_team.size():
		_equipment.erase(selected_team[index].id)
		selected_team.remove_at(index)
		_refresh_team()


func _get_item_slots(hero: CharacterData) -> Array[StringName]:
	if not _equipment.has(hero.id):
		var empty: Array[StringName] = []
		empty.resize(hero.item_slots)
		_equipment[hero.id] = empty
	return _equipment[hero.id]


func _on_item_slot_pressed(slot: HeroSlot, index: int) -> void:
	var hero := selected_team[_slots.find(slot)]
	var wearers := {}
	for other in selected_team:
		for item_id in _get_item_slots(other):
			if item_id != &"":
				wearers[item_id] = other.display_name

	var picker := ItemPicker.new()
	picker.item_chosen.connect(_equip.bind(hero, index))
	add_child(picker)
	picker.open(_get_item_slots(hero)[index], wearers)


## There is one copy of each item: it leaves the slot it was in.
func _equip(item_id: StringName, hero: CharacterData, index: int) -> void:
	if item_id != &"":
		for other in selected_team:
			var slots := _get_item_slots(other)
			var used := slots.find(item_id)
			if used != -1:
				slots[used] = &""
	_get_item_slots(hero)[index] = item_id
	_refresh_team()


func _refresh_team() -> void:
	for i in TEAM_SIZE:
		if i < selected_team.size():
			_slots[i].set_hero(selected_team[i], _get_item_slots(selected_team[i]))
		else:
			_slots[i].set_hero(null)
	for portrait in _portraits:
		portrait.set_pick_number(selected_team.find(portrait.hero) + 1)  # 0 = not picked
	launch_button.disabled = selected_team.size() < TEAM_SIZE
