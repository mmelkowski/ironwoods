extends RecipeMenu
## The tavern: learn meals once, then toggle the one of the next expedition.
##
## Scene: see RecipeMenu (same nodes as the forge), plus a Button assigned to `clear_button`.

## Removes the selected meal: the next expedition goes without one.
@export var clear_button: Button


func _ready() -> void:
	super._ready()  # close button and list
	if clear_button != null:
		clear_button.pressed.connect(_on_clear_pressed)


func _fill_list() -> void:
	super._fill_list()
	if clear_button != null:
		clear_button.disabled = GameState.profile.selected_meal == &""


func _get_recipes() -> Array[RecipeData]:
	var result: Array[RecipeData] = []
	for meal in GameState.meals.meals:
		if meal != null:
			result.append(meal)
	return result


func _get_buy_text() -> String:
	return "Learn"


func _make_owned_button(recipe: RecipeData) -> Button:
	var selected := GameState.profile.selected_meal == recipe.id
	var button := Button.new()
	button.toggle_mode = true
	button.button_pressed = selected  # set before connecting
	button.text = "Selected" if selected else "Select"
	button.pressed.connect(_on_meal_toggled.bind(recipe.id))
	return button


## Clicking the selected meal again removes it.
func _on_meal_toggled(meal_id: StringName) -> void:
	var selected := GameState.profile.selected_meal == meal_id
	GameState.select_meal(&"" if selected else meal_id)
	_fill_list()


func _on_clear_pressed() -> void:
	GameState.select_meal(&"")
	_fill_list()
