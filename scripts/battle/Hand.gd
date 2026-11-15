class_name Hand
extends HBoxContainer
## Shows the player's hand as a row of card views.
## Attach to the HBoxContainer that holds the cards. It listens to the Battle,
## so battle.gd needs no UI code.
##
## Each card view scene (card_view_scene) must provide:
##   func setup(card: CardInstance)       - show this card
##   func set_playable(playable: bool)    - grey out / restore
##   func set_selected(selected: bool)    - raise / lower the card
##   signal clicked(card: CardInstance)   - emitted when the player clicks it
## and expose the CardInstance as a `card` variable.
##
## Redraw: holding the `redraw` action (key R, registered here if the project has none) while the
## mouse is over a card fills a ring on it; when it is full, battle.redraw_card() swaps the card.
## Nothing to add to the card views: the ring is a RedrawRing child of the slot.
##
## Every card view sits inside a "slot" (a plain Control). The container only
## lays out the slots, so a card can move freely inside its slot (raised when
## selected, and later hover effects) without the container putting it back.

## Emitted when a card view is clicked. The targeting controller connects here.
## The card may not be playable: check battle.can_play_card() before using it.
signal card_clicked(card: CardInstance)

## The Battle to listen to. If empty, the root of the scene this node was saved in is used.
@export var battle: Battle
@export var card_view_scene: PackedScene = preload("res://scenes/UI/card_view.tscn")
## How long R must be held to redraw a card (seconds).
@export_range(0.5, 10.0, 0.1, "suffix:s") var redraw_hold_time := 3.0
## A redraw cannot start while a card is being aimed. Found automatically in the battle if empty.
@export var targeting: TargetingController

const REDRAW_ACTION := &"redraw"

var _views: Array = []  # the card views, in hand order
var _selected_card: CardInstance
var _redraw_view: Control  # the card view whose redraw is being held, or null
var _redraw_time := 0.0
var _redraw_ring: RedrawRing


func _ready() -> void:
	if battle == null:
		battle = owner as Battle

	_register_redraw_action()
	if targeting == null:
		for node in battle.find_children("*", "", true, false):
			if node is TargetingController:
				targeting = node
				break

	battle.deck.hand_changed.connect(_rebuild)
	# Anything that changes what is playable: unbind(1) drops the signal's argument.
	battle.actions_changed.connect(_refresh_playable.unbind(1))
	battle.mana_changed.connect(_refresh_playable.unbind(1))
	battle.phase_changed.connect(_refresh_playable.unbind(1))

	_rebuild()  # in case the first draw already happened


## Raises the view of this card and lowers all the others. null lowers everything.
func set_selected_card(card: CardInstance) -> void:
	_selected_card = card
	for view in _views:
		view.set_selected(view.card == card)


func _rebuild() -> void:
	_cancel_redraw()  # the views are about to be replaced
	# remove_child first: hand_changed can fire twice in one frame and
	# queue_free alone would leave the old slots in place until the frame ends.
	for slot in get_children():
		remove_child(slot)
		slot.queue_free()
	_views.clear()

	for card in battle.deck.hand:
		var view: Control = card_view_scene.instantiate()
		view.setup(card)
		view.clicked.connect(card_clicked.emit)

		var slot := Control.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks go to the card itself
		slot.add_child(view)
		add_child(slot)

		# The slot reserves the card's space in the row
		var card_size := view.get_combined_minimum_size()
		slot.custom_minimum_size = Vector2(
			maxf(card_size.x, view.size.x), maxf(card_size.y, view.size.y))

		view.set_selected(card == _selected_card)
		_views.append(view)

	_refresh_playable()


func _refresh_playable() -> void:
	for view in _views:
		view.set_playable(battle.can_play_card(view.card))


# ---------------------------------------------------------------------------
# Redraw (hold R over a card)
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _redraw_view == null:
		# A new hold needs a fresh key press: after a swap, the new card under the mouse
		# does not start redrawing by itself while R is still down.
		if Input.is_action_just_pressed(REDRAW_ACTION):
			var view := _view_under_mouse()
			if view != null and _can_redraw(view.card):
				_start_redraw(view)
		return

	if not Input.is_action_pressed(REDRAW_ACTION) or _view_under_mouse() != _redraw_view \
			or not _can_redraw(_redraw_view.card):
		_cancel_redraw()
		return

	_redraw_time += delta
	_redraw_ring.progress = _redraw_time / redraw_hold_time
	_redraw_ring.position = _redraw_view.position  # follows the card when it is raised
	if _redraw_time >= redraw_hold_time:
		var card: CardInstance = _redraw_view.card
		_cancel_redraw()
		battle.redraw_card(card)


func _can_redraw(card: CardInstance) -> bool:
	if targeting != null and targeting.has_selection():
		return false
	return battle.can_redraw_card(card)


## The card view under the mouse, or null.
func _view_under_mouse() -> Control:
	for view: Control in _views:
		if Rect2(Vector2.ZERO, view.size).has_point(view.get_local_mouse_position()):
			return view
	return null


func _start_redraw(view: Control) -> void:
	_redraw_view = view
	_redraw_time = 0.0
	_redraw_ring = RedrawRing.new()
	view.get_parent().add_child(_redraw_ring)  # the slot: the ring is not tinted with the card
	_redraw_ring.size = view.size
	_redraw_ring.position = view.position


func _cancel_redraw() -> void:
	if _redraw_ring != null and is_instance_valid(_redraw_ring):
		_redraw_ring.queue_free()
	_redraw_ring = null
	_redraw_view = null
	_redraw_time = 0.0


## The project may have no `redraw` input action yet: create it with the R key.
## (Rebind it in Project Settings > Input Map: an existing action is left alone.)
func _register_redraw_action() -> void:
	if InputMap.has_action(REDRAW_ACTION):
		return
	InputMap.add_action(REDRAW_ACTION)
	var key := InputEventKey.new()
	key.keycode = KEY_R
	InputMap.action_add_event(REDRAW_ACTION, key)
