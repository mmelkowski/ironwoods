class_name Battle
extends Node2D
## Runs one fight: spawning, turn flow, card resolution and win/lose.
##
## Expected scene tree (nodes marked with unique names, "Access as Unique Name"):
##   Battle (Node2D)           <- this script
##   ├── Map (TileMapLayer)    <- decor/layout, not used by the logic yet
##   ├── %Allies (Node2D)      <- ally Characters are added here
##   ├── %Enemies (Node2D)     <- enemy Characters are added here
##   ├── %AllySpawns (Node2D)  <- SpawnZone children (one or more per SpawnPattern)
##   └── %EnemySpawns (Node2D) <- SpawnZone children (old Marker2D children still work as a fallback)
##
## UI talks to this node through signals and these methods:
##   get_valid_targets(), is_valid_selection(), can_play_card(), play_card(), end_player_turn()

enum Phase { SETUP, PLAYER_TURN, RESOLVING, ENEMY_TURN, ENDED }

signal phase_changed(phase: Phase)
signal turn_started(turn: int)
signal actions_changed(actions_left: int)
signal mana_changed(mana: int)
signal moves_changed(moves_left: int)
signal redraws_changed(redraws_left: int)
signal character_clicked(character: Character)  # forwarded from every Character
signal intents_changed  # an enemy picked a new target (redraw the intent arrows)
signal card_played(card: CardInstance)
signal card_redrawn(card: CardInstance)  # the card that was discarded by a redraw
signal objective_updated  # the objective may have changed (refresh the HUD)
signal battle_ended(victory: bool)

const ACTIONS_PER_TURN := 3
const REDRAWS_PER_TURN := 2  # redraws (hold R over a card, see Hand): their own pool, apart from the actions
const MOVES_PER_TURN := 1  # move actions (walk or push) of the whole team, independent from cards
const CRIT_MULTIPLIER := 1.5
const KNOCKBACK_DISTANCE := {
	CardData.Knockback.STANDARD: 48.0,
	CardData.Knockback.FORCEFUL: 96.0,
}
const MOVE_TIME := 0.25
const KNOCKBACK_TIME := 0.15
const ENEMY_ACTION_DELAY := 0.4

# Finding a free spot around a target (see _find_free_position)
const PLACEMENT_ANGLE_STEP := PI / 12.0  # 15 degrees between two tested spots
const PLACEMENT_STEPS := 24              # 24 x 15 degrees = a full turn
const PLACEMENT_RINGS := 4               # how many times the distance grows by one body radius
const PLACEMENT_TOLERANCE := 0.5         # px: bodies that merely touch don't overlap

# Random spawn inside a SpawnZone (see _get_spawn_position)
const SPAWN_TRIES := 24   # random points tested in the zone before falling back to the free-spot search
const SPAWN_GAP := 10.0   # px kept between two bodies at spawn (so nobody starts glued to a neighbour)

# Move action (see plan_walk / plan_push / do_move)
const PUSH_DISTANCE := 48.0              # how far a pushed character slides (a standard knockback)
const PUSH_CONE_HALF_ANGLE := PI / 9.0   # 20 degrees on each side: the cone is 40 degrees wide
const COLLISION_DAMAGE_SAME_TEAM := 10   # pushed into a character of its own team: both take it
const COLLISION_DAMAGE_OPPONENT := 30    # pushed into the other team: only the pushed one takes it
const NO_AIM := Vector2.INF              # "no aim point": a card push goes straight away from the caster

# Walls: tiles whose TileSet custom data `blocked` (bool) is true (see is_walkable)
const WALL_DATA := "blocked"
const WALL_STEP := 8.0          # px between two tests along a move (smaller than any wall is thick)
const WALL_BODY_FACTOR := 0.5   # the body that must stay out of walls = this x the character's shape.radius
const WALL_BODY_SAMPLES := 8    # points tested around the body (plus its centre)

@onready var character_scene: PackedScene = preload("res://scenes/character/character.tscn")
## Everyone to spawn. Each CharacterData's `team` decides which side it joins.
## If filled in, the battle starts automatically (handy for testing).
@export var roster: Array[CharacterData] = [
	   preload("res://data/character/allies/knight.tres"),
	   preload("res://data/character/allies/thief.tres"),
	   preload("res://data/character/allies/wizard.tres"),
	   preload("res://data/character/enemies/goblin.tres"),
	   preload("res://data/character/enemies/goblin.tres"),
	   preload("res://data/character/enemies/goblin.tres"),
	   preload("res://data/character/enemies/goblin.tres"),
]

## What has to be done to win. If empty, a KillAllObjective is created.
## Add an objective node to the scene and assign it here to change the mission goal.
@export var objective: BattleObjective

## The TileMapLayer that holds the walls. Empty = the first TileMapLayer child of this node.
@export var map_layer: TileMapLayer
## An empty cell (nothing painted) is outside the map: nobody can enter it.
@export var empty_cells_are_walls := true
## Paints the wall tiles in red while the game runs, to check what was marked.
@export var show_walls_debug := false

@onready var allies_root: Node2D = %Allies
@onready var enemies_root: Node2D = %Enemies
@onready var ally_spawns: Node2D = %AllySpawns
@onready var enemy_spawns: Node2D = %EnemySpawns

## Living characters only. Dead ones are removed as soon as they die.
var allies: Array[Character] = []
var enemies: Array[Character] = []
var neutrals: Array[Character] = []  # hostages: not targetable, not an enemy, but they block movement
var deck := CardDeck.new()

## Set when the battle comes from an expedition node.
var encounter: EncounterData
## Which SpawnZones are used (see EncounterData.SpawnPattern). Set from the encounter inside an
## expedition; exported so a battle scene tested alone can try AMBUSH / AMBUSHED.
@export var spawn_pattern: EncounterData.SpawnPattern = EncounterData.SpawnPattern.STANDARD

var phase: Phase = Phase.SETUP
var turn := 0
var actions_left := 0
var moves_left := 0  # shared by the whole team, like the actions
var redraws_left := 0  # shared by the whole team, apart from the actions
var mana := 0  # shared by the whole team

var _in_expedition := false  # true when the heroes and enemies come from a run
var _dead: Array[Character] = []  # hidden, freed once the current action ends
var _warned_no_actions := {}  # enemy ids without actions already reported (one warning each)
var _fallback_action: EnemyAction  # basic melee used by enemies that have no action
var _spawn_rng := RandomNumberGenerator.new()  # seeded per node inside a run (same layout after a reload)
var _zone_fill := {}  # SpawnZone -> how many characters were placed in it this battle


func _ready() -> void:
	_setup_walls()
	_create_intent_overlay()
	# Inside an expedition the fight comes from the current node. Otherwise
	# (battle scene tested alone) the `roster` set in the inspector is used.
	if _start_from_run():
		return
	if not roster.is_empty():
		start_battle(roster)


## Draws the AOE circles planned by enemies. Built by code, placed right before %Allies
## so the circles are under the characters.
func _create_intent_overlay() -> void:
	var overlay := IntentOverlay.new()
	overlay.battle = self
	var parent := allies_root.get_parent()
	parent.add_child(overlay)
	parent.move_child(overlay, allies_root.get_index())


## Starts the battle of the current expedition node: the heroes who can fight
## (with the health they have left) against the enemies of the encounter.
## Returns false when there is no run or the node has no encounter.
func _start_from_run() -> bool:
	if not GameState.has_run():
		return false
	var expedition := GameState.get_run_expedition()
	if expedition == null:
		return false
	var node := expedition.get_node_by_id(GameState.run.current_node_id)
	if node == null or node.encounter == null:
		return false

	_in_expedition = true
	encounter = node.encounter
	spawn_pattern = encounter.spawn_pattern
	if encounter.objective_scene != null:  # otherwise the default: defeat all enemies
		objective = encounter.objective_scene.instantiate() as BattleObjective
		add_child(objective)

	var characters: Array[CharacterData] = []
	characters.append_array(GameState.get_run_fighters())
	# Hand-made enemies and/or enemies generated from the expedition's pool and the node's budget.
	# The battle can place as many enemies as the enemy zones of the pattern hold (see SpawnZone.capacity).
	characters.append_array(EncounterGenerator.build_enemies(
		expedition, node, GameState.run.rng_seed, _enemy_capacity()))
	start_battle(characters)
	return true


## "Continue" after the battle: back to the expedition map, or a restart when the
## battle scene is tested alone.
func leave_battle() -> void:
	if phase != Phase.ENDED:
		return
	if _in_expedition:
		SceneManager.go_to(&"expedition")
	else:
		get_tree().reload_current_scene()


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func start_battle(characters: Array[CharacterData]) -> void:
	_spawn_roster(characters)
	_update_facings()
	deck.build_from(allies)
	for enemy in enemies:
		_plan_intent(enemy)
	mana = 0
	turn = 0
	_start_objective()
	_start_player_turn()


func _start_objective() -> void:
	if objective == null:
		objective = KillAllObjective.new()
		add_child(objective)
	objective.start(self)
	objective_updated.emit()


## Heroes of an expedition start with the health they have left (-1 = full health).
func _starting_health(data: CharacterData) -> int:
	if _in_expedition and data.team == CharacterData.Team.ALLY:
		return GameState.run.get_health(data.id)
	return -1


## The items a hero of the expedition wears (none for enemies or a battle tested alone).
func _worn_items(data: CharacterData) -> Array[StringName]:
	if _in_expedition and data.team == CharacterData.Team.ALLY:
		return GameState.run.get_hero_items(data.id)
	return []


func _spawn_roster(characters: Array[CharacterData]) -> void:
	_seed_spawn_rng()
	_zone_fill.clear()
	for data in characters:
		var is_ally := data.team == CharacterData.Team.ALLY
		var is_neutral := data.team == CharacterData.Team.NEUTRAL
		var team := allies if is_ally else (neutrals if is_neutral else enemies)

		var character: Character = character_scene.instantiate()
		character.setup(data, _starting_health(data), _worn_items(data))
		(allies_root if is_ally else enemies_root).add_child(character)
		character.global_position = _get_spawn_position(character, is_ally, team.size())
		character.died.connect(_on_character_died)
		character.form_changed.connect(_on_form_changed)
		if is_neutral:
			character.click_area.input_pickable = false  # non interactable
		else:
			character.clicked.connect(character_clicked.emit)
		team.append(character)


## Inside a run the layout depends on the run seed and the node, so reloading a save
## gives the same placement (like the generated enemies). A battle tested alone is random.
func _seed_spawn_rng() -> void:
	if _in_expedition:
		_spawn_rng.seed = hash("%d:%s:spawn" % [GameState.run.rng_seed, GameState.run.current_node_id])
	else:
		_spawn_rng.randomize()


## The SpawnZones of a side for the current pattern. A pattern without any zone on that side
## falls back to the STANDARD zones.
func _get_spawn_zones(is_ally: bool, objects_only: bool = false) -> Array[SpawnZone]:
	var root := ally_spawns if is_ally else enemy_spawns
	var matching: Array[SpawnZone] = []
	var standard: Array[SpawnZone] = []
	for child in root.get_children():
		var zone := child as SpawnZone
		if zone == null or zone.objects_only != objects_only:
			continue
		if zone.pattern == spawn_pattern:
			matching.append(zone)
		if zone.pattern == EncounterData.SpawnPattern.STANDARD:
			standard.append(zone)
	return matching if not matching.is_empty() else standard


## How many enemies the enemy zones of the pattern hold (the generator never makes more).
func _enemy_capacity() -> int:
	var zones := _get_spawn_zones(false)
	if zones.is_empty():
		return enemy_spawns.get_child_count()  # old Marker2D layout
	var total := 0
	for zone in zones:
		total += zone.capacity
	return maxi(total, 1)


## Random spot inside a zone of the side, not overlapping anyone already placed.
## The zone is the least filled one (relative to its capacity), so two zones share the group.
## `index` is only used by the old Marker2D layout.
func _get_spawn_position(character: Character, is_ally: bool, index: int) -> Vector2:
	var zones: Array[SpawnZone] = []
	if not is_ally and not character.data.acts:  # a totem: the object-only zones first
		zones = _get_spawn_zones(false, true)
	if zones.is_empty():
		zones = _get_spawn_zones(is_ally)
	if zones.is_empty():
		var points := ally_spawns if is_ally else enemy_spawns
		return points.get_child(index % points.get_child_count()).global_position

	var zone: SpawnZone = null
	var best_ratio := INF
	for candidate in zones:
		var filled: int = _zone_fill.get(candidate, 0)
		var ratio := float(filled) / float(candidate.capacity)
		if ratio < best_ratio:
			best_ratio = ratio
			zone = candidate
	_zone_fill[zone] = int(_zone_fill.get(zone, 0)) + 1

	for i in SPAWN_TRIES:
		var spot := zone.random_point(_spawn_rng)
		if _is_spawn_spot_free(spot, character):
			return spot
	# The zone is too crowded: take a random point and slide to the closest free spot around it.
	return _find_free_position(zone.random_point(_spawn_rng), zone.global_position, character)


func _is_spawn_spot_free(spot: Vector2, mover: Character) -> bool:
	if not is_walkable(spot, mover):
		return false
	for team in [allies, enemies, neutrals]:
		for other in team:
			var min_gap: float = mover.shape.radius + other.shape.radius + SPAWN_GAP
			if spot.distance_to(other.global_position) < min_gap:
				return false
	return true


# ---------------------------------------------------------------------------
# Player turn
# ---------------------------------------------------------------------------

func _start_player_turn() -> void:
	turn += 1
	_start_of_turn_statuses(allies)  # Bleeding may kill a hero
	if _check_battle_end():
		return
	_set_phase(Phase.PLAYER_TURN)
	_set_actions(ACTIONS_PER_TURN)
	_set_moves(MOVES_PER_TURN)
	_set_redraws(REDRAWS_PER_TURN)
	deck.draw_to_full()
	turn_started.emit(turn)


## Call this from the "End turn" button.
func end_player_turn() -> void:
	if phase != Phase.PLAYER_TURN:
		return
	_end_of_turn_statuses(allies)
	await _run_enemy_turn()


func can_play_card(card: CardInstance) -> bool:
	return (
		phase == Phase.PLAYER_TURN
		and actions_left > 0
		and deck.hand.has(card)
		and allies.has(card.caster)
		and not card.caster.is_incapacitated()
		and (card.data.card_type != CardData.Type.MANA or mana >= card.mana_cost)
		and _has_required_charges(card)
	)


## A redraw swaps a card of the hand for a new one: it needs the player's turn, a redraw left (its own
## pool, not the actions), a card that allows it (CardData.can_redraw) and something left to draw.
func can_redraw_card(card: CardInstance) -> bool:
	return (
		phase == Phase.PLAYER_TURN
		and redraws_left > 0
		and deck.hand.has(card)
		and card.data.can_redraw
		and deck.can_draw()
	)


## Discards the card and draws another (the old card goes to the discard pile). Costs one redraw, no
## action. The stun of its hero does not matter: a stuck card is exactly what a redraw is for.
func redraw_card(card: CardInstance) -> void:
	if not can_redraw_card(card):
		return
	if not deck.redraw(card):
		return
	_set_redraws(redraws_left - 1)
	card_redrawn.emit(card)


## Stacks of CardData.consume_status this card would spend right now: what the holder has, at most
## `consume_amount` (0 = no limit). The holder is the caster (consume_from CASTER) or the given
## `target` (consume_from TARGET; 0 if no target is given). 0 if the card consumes nothing.
## The UI can use it to preview the bonus.
func get_charges_to_spend(card: CardInstance, target: Character = null) -> int:
	var data := card.data
	if data.consume_status == null:
		return 0
	var holder: Character = card.caster
	if data.consume_from == CardData.ConsumeFrom.TARGET:
		if target == null:
			return 0
		holder = target
	var held := holder.status_component.get_stacks(data.consume_status)
	return held if data.consume_amount <= 0 else mini(held, data.consume_amount)


## Extra damage the card would get from its charges right now (UI preview): on every hit for
## CASTER, on the hit on `target` for TARGET.
func get_charge_bonus_damage(card: CardInstance, target: Character = null) -> int:
	return card.data.bonus_damage_per_stack * get_charges_to_spend(card, target)


## CASTER mode: false when the card needs charges (consume_required) and the caster has too few.
func _has_required_charges(card: CardInstance) -> bool:
	var data := card.data
	if data.consume_status == null or not data.consume_required:
		return true
	if data.consume_from != CardData.ConsumeFrom.CASTER:
		return true
	return get_charges_to_spend(card) >= maxi(data.consume_amount, 1)


## TARGET mode: false when the card needs charges (consume_required) and this target has too few,
## so it cannot be picked.
func _target_has_required_charges(card: CardInstance, target: Character) -> bool:
	var data := card.data
	if data.consume_status == null or not data.consume_required:
		return true
	if data.consume_from != CardData.ConsumeFrom.TARGET:
		return true
	return get_charges_to_spend(card, target) >= maxi(data.consume_amount, 1)


## Everyone the card could be aimed at.
func get_valid_targets(card: CardInstance) -> Array[Character]:
	match card.data.target_team:
		CardData.TargetTeam.ENEMY:
			return enemies.duplicate()
		CardData.TargetTeam.ALLY:
			return allies.duplicate()
	return [card.caster]


## How many targets the player picks for this card (1 for SINGLE and AOE).
func get_max_picks(card: CardInstance) -> int:
	match card.data.target_type:
		CardData.TargetType.MULTIPLE, CardData.TargetType.CHAINED:
			return card.data.max_targets
	return 1


## CHAINED cards can pick the same character several times (the chain bounces).
func allows_repeat_picks(card: CardInstance) -> bool:
	return card.data.target_type == CardData.TargetType.CHAINED


## Who can be added to the picks made so far.
## Already picked characters are excluded, except for CHAINED cards (see allows_repeat_picks).
## MULTIPLE: anyone within select_radius of the caster (0 = no limit).
## CHAINED: the first pick is free, then each pick must be within chain_radius
## of the previous one (the previous target itself counts, distance 0).
func get_pickable_targets(card: CardInstance, selected: Array[Character]) -> Array[Character]:
	var result: Array[Character] = []
	if selected.size() >= get_max_picks(card):
		return result

	var data := card.data
	for candidate in get_valid_targets(card):
		if selected.has(candidate) and not allows_repeat_picks(card):
			continue
		if not _target_has_required_charges(card, candidate):
			continue
		match data.target_type:
			CardData.TargetType.MULTIPLE:
				var reach := candidate.global_position.distance_to(card.caster.global_position)
				if data.select_radius > 0.0 and reach > data.select_radius:
					continue
			CardData.TargetType.CHAINED:
				if not selected.is_empty():
					var jump := candidate.global_position.distance_to(selected.back().global_position)
					if jump > data.chain_radius:
						continue
		result.append(candidate)
	return result


## Checks the player's picks, in order, with the same rules as get_pickable_targets().
## SINGLE / AOE: exactly 1 pick (AOE then hits everything around it).
## MULTIPLE / CHAINED: 1 to max_targets picks.
func is_valid_selection(card: CardInstance, selected: Array[Character]) -> bool:
	if selected.is_empty():
		return false

	var picked: Array[Character] = []
	for target in selected:
		if not get_pickable_targets(card, picked).has(target):
			return false
		picked.append(target)
	return true


## Plays a card. Use `await battle.play_card(card, targets)` so the UI waits
## for the animations. Does nothing if the play is not allowed.
## `aim` is the mouse position that aims the push of a card with has_push_aim() (see plan_card_push);
## NO_AIM pushes straight away from the caster.
func play_card(card: CardInstance, selected: Array[Character], aim: Vector2 = NO_AIM) -> void:
	if not can_play_card(card) or not is_valid_selection(card, selected):
		return

	_set_phase(Phase.RESOLVING)
	var data := card.data
	var caster := card.caster
	var targets := get_affected_targets(card, selected)

	# 1. Pay: one action, plus mana for MANA cards
	_set_actions(actions_left - 1)
	if data.card_type == CardData.Type.MANA:
		_set_mana(mana - card.mana_cost)

	# 1b. CASTER charges (rage): spent once for the whole card, every hit gets the same bonus.
	# Done before the statuses of step 5, so a card can spend charges and give new ones.
	# TARGET charges (arcane charges) are spent hit by hit in _deal_damage.
	var bonus_damage := 0
	if data.consume_status != null and data.consume_from == CardData.ConsumeFrom.CASTER:
		var spent := get_charges_to_spend(card)
		if spent > 0:
			caster.status_component.consume(data.consume_status, spent)
		bonus_damage = data.bonus_damage_per_stack * spent

	# 1c. The forms of the card come first, so the bonuses of the new form already count for this card
	# ("become Wolf and strike" makes the bleeding on that hit).
	_apply_form_effects(card)

	# 2. Move, hit and knock back
	var killed: Array[Character] = []
	var attacks := data.target_team == CardData.TargetTeam.ENEMY
	if data.target_type == CardData.TargetType.CHAINED:
		# The caster follows the chain: walk to each target, hit it, move on
		for target in targets:
			if target.is_dead():
				continue  # killed earlier in this same chain
			if attacks:
				await _approach(card, target)
			var hit: Array[Character] = [target]
			_deal_damage(card, hit, killed, bonus_damage)
			_apply_form_riders(card, hit)
			await _knock_back(card, hit)
	else:
		# Attack cards walk to the first pick, then every target is hit at once
		if attacks:
			await _approach(card, selected[0])
		_deal_damage(card, targets, killed, bonus_damage)
		_apply_form_riders(card, targets)
		await _knock_back(card, targets, aim)

	# 5. Statuses, then mana, Quick refund and cleanup
	_apply_effects(card, targets, killed)
	if data.card_type != CardData.Type.MANA:
		_set_mana(mana + card.mana_generation)
	if data.quick and not killed.is_empty():
		_set_actions(actions_left + 1)

	deck.discard(card)
	card_played.emit(card)
	_free_dead()
	_update_facings()

	if not _check_battle_end():
		_set_phase(Phase.PLAYER_TURN)


## Who the card will really hit for these picks. Only AOE differs from the picks:
## it hits everyone of the target's team within aoe_radius of the picked target.
## (The UI uses this to preview the area.)
func get_affected_targets(card: CardInstance, selected: Array[Character]) -> Array[Character]:
	if card.data.target_type != CardData.TargetType.AOE:
		return selected
	var center := selected[0].global_position
	var result: Array[Character] = []
	for candidate in get_valid_targets(card):
		if candidate.global_position.distance_to(center) <= card.data.aoe_radius:
			result.append(candidate)
	return result


## Where the caster really stands to hit `target` when coming from `from`:
## the card's ideal spot (CardData.get_approach_position), moved to the nearest
## free place if another character is in the way. Used by the move and by the preview.
func find_approach_position(card: CardInstance, from: Vector2, target: Character) -> Vector2:
	var ideal := card.data.get_approach_position(from, target.global_position)
	return _free_position(ideal, from, target, card.caster)


## `ideal` is where `mover` would like to stand next to `target`. Returns `from`
## when no move is needed, otherwise the closest free spot to `ideal`.
func _free_position(ideal: Vector2, from: Vector2, target: Character, mover: Character) -> Vector2:
	return _free_position_at(ideal, from, target.global_position, mover)


## Same as _free_position, around a point instead of a character (the spot of an AOE).
func _free_position_at(ideal: Vector2, from: Vector2, center: Vector2, mover: Character) -> Vector2:
	if ideal.is_equal_approx(from):
		return from  # already in range, the mover doesn't walk
	# A wall between `from` and the spot stops the walk early (preview and real move agree).
	return _clamp_move(mover, from, _find_free_position(ideal, center, mover))


## Searches around `center` for a spot where `mover` doesn't overlap anyone:
## 1. try the ideal spot, then turn around the center, alternating sides
##    (+15, -15, +30, -30 degrees...) so the first free spot is the closest to the ideal one;
## 2. if the whole circle is blocked, grow the distance by the mover's radius and turn again.
## Falls back to the ideal spot if nothing is free.
func _find_free_position(ideal: Vector2, center: Vector2, mover: Character) -> Vector2:
	var offset := ideal - center
	var base_radius := offset.length()
	var base_angle := offset.angle()

	for ring in PLACEMENT_RINGS:
		var radius := base_radius + ring * mover.shape.radius
		for step in PLACEMENT_STEPS:
			var turns := ceili(step / 2.0)                    # 0, 1, 1, 2, 2, 3...
			var side := 1.0 if step % 2 == 1 else -1.0        # + first, then -
			var angle := base_angle + side * turns * PLACEMENT_ANGLE_STEP
			var spot := center + Vector2.from_angle(angle) * radius
			if _is_spot_free(spot, mover):
				return spot
	return ideal


## True if a body of the mover's size standing at `spot` overlaps no other character.
func _is_spot_free(spot: Vector2, mover: Character) -> bool:
	if not is_walkable(spot, mover):
		return false
	for team in [allies, enemies, neutrals]:
		for other in team:
			if other == mover:
				continue
			var min_gap: float = mover.shape.radius + other.shape.radius - PLACEMENT_TOLERANCE
			if spot.distance_to(other.global_position) < min_gap:
				return false
	return true


## Where the caster will stand after each step of its move, for the UI preview.
## Empty for cards that make no one walk (support cards) or when nothing is picked yet.
func get_approach_positions(card: CardInstance, selected: Array[Character]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if card.data.target_team != CardData.TargetTeam.ENEMY or selected.is_empty():
		return result

	# A chain walks to every pick, other cards only to the first one
	var walk_to: Array[Character] = [selected[0]]
	if card.data.target_type == CardData.TargetType.CHAINED:
		walk_to = selected

	var stand_at := card.caster.global_position
	for target in walk_to:
		stand_at = find_approach_position(card, stand_at, target)
		if result.is_empty() or not result.back().is_equal_approx(stand_at):
			result.append(stand_at)
	return result


## The caster walks to the position this card needs around the target, looking at it.
func _approach(card: CardInstance, target: Character) -> void:
	var caster := card.caster
	var destination := find_approach_position(card, caster.global_position, target)
	caster.face_towards(target.global_position)  # look at the target while walking
	await _move_characters({caster: destination}, MOVE_TIME)
	caster.face_towards(target.global_position)  # a backstab ends up on the other side


## One hit on each target (dodged by Evasion in the StatusComponent, then armor and health).
## Characters that die are added to `killed`. `bonus` is the extra damage from the caster's spent
## charges (CASTER mode); in TARGET mode each target spends its own charges here, then takes the hit.
func _deal_damage(card: CardInstance, targets: Array[Character], killed: Array[Character], bonus: int = 0) -> void:
	var data := card.data
	for target in targets:
		var target_bonus := 0
		if data.consume_status != null and data.consume_from == CardData.ConsumeFrom.TARGET:
			var spent := get_charges_to_spend(card, target)
			if spent > 0:
				target.status_component.consume(data.consume_status, spent)
			target_bonus = data.bonus_damage_per_stack * spent
		var amount := roundi((card.damage + bonus + target_bonus) * (CRIT_MULTIPLIER if card.critical else 1.0))
		if amount <= 0:
			continue
		var was_alive := not target.is_dead()
		target.take_hit(amount)
		if was_alive and target.is_dead():
			killed.append(target)


## Pushes survivors away from the caster, all at the same time.
## A card with has_push_aim() (one target) pushes inside the aimed cone and a collision deals damage
## (see plan_card_push); the other cards (AOE, several targets, chains) push straight away, no collision.
func _knock_back(card: CardInstance, targets: Array[Character], aim: Vector2 = NO_AIM) -> void:
	var knockback := get_card_knockback(card)
	if knockback == CardData.Knockback.NONE:
		return
	if has_push_aim(card):
		for target in targets:
			if not target.is_dead():
				# The caster has already walked: the cone starts from where it stands now
				var plan := plan_card_push(card, target, aim, card.caster.global_position)
				await _move_characters({target: plan.push_end}, KNOCKBACK_TIME)
				_apply_collision(plan)
		return
	var pushes := {}
	for target in targets:
		if not target.is_dead():
			var direction := card.caster.global_position.direction_to(target.global_position)
			pushes[target] = target.global_position + direction * KNOCKBACK_DISTANCE[knockback]
	await _move_characters(pushes, KNOCKBACK_TIME)


func _apply_effects(card: CardInstance, targets: Array[Character], killed: Array[Character]) -> void:
	for effect in card.get_effects(StatusApplication.Trigger.ON_PLAY):
		if _is_form_effect(effect):
			continue  # already applied before the hit, see _apply_form_effects
		if effect.recipient == StatusApplication.Recipient.SELF:
			if effect.status != null and effect.status.is_provoke():
				continue  # provoking yourself means nothing
			card.caster.apply_status(effect.status, effect.stacks)  # once per card
		else:
			for target in targets:
				if target.is_dead():
					continue
				if effect.status != null and effect.status.is_provoke():
					_provoke(target, card.caster)
				else:
					target.apply_status(effect.status, effect.stacks)

	# ON_KILL: once per kill. Only SELF makes sense (the target is already dead).
	for effect in card.get_effects(StatusApplication.Trigger.ON_KILL):
		if effect.recipient == StatusApplication.Recipient.SELF:
			for _kill in killed:
				card.caster.apply_status(effect.status, effect.stacks)


## Provocation (StatusData effect PROVOKE): the planned action of `enemy` is re-aimed at `caster`.
## Same action, same wind-up (a HEAVY keeps charging, now at the provoker). An AOE intent has its
## spot moved onto the caster's current position (the caster can still walk out of it). Nothing
## happens to enemies without an intent (they do not act), nor to BUFF intents (they aim at their own side).
func _provoke(enemy: Character, caster: Character) -> void:
	if not is_instance_valid(enemy) or not is_instance_valid(caster) or caster.is_dead():
		return
	if not enemies.has(enemy) or not allies.has(caster):
		return
	var intent := enemy.intent
	if intent == null or intent.action.targets_own_side():
		return
	if intent.action.kind == EnemyAction.Kind.AOE:
		intent.spot = caster.global_position
	else:
		intent.target = caster
	enemy.refresh_intent()
	_face_intent(enemy)
	intents_changed.emit()


## Animal forms (StatusData effect FORM): a card puts its caster in a form with an ON_PLAY SELF
## StatusApplication (stacks = turns). Applied before the hit so the new form counts for the card.
func _apply_form_effects(card: CardInstance) -> void:
	for effect in card.get_effects(StatusApplication.Trigger.ON_PLAY):
		if _is_form_effect(effect):
			card.caster.apply_status(effect.status, effect.stacks)


func _is_form_effect(effect: StatusApplication) -> bool:
	return effect.recipient == StatusApplication.Recipient.SELF \
		and effect.status != null and effect.status.is_form()


## While the owner is in a form with attack_statuses (Snake: Poison, Wolf: Bleeding), every attack card
## puts them on each enemy it hit that is still alive (a dodged hit counts, like the card's own statuses).
func _apply_form_riders(card: CardInstance, targets: Array[Character]) -> void:
	if not is_attack_card(card) or card.caster.status_component == null:
		return
	var form := card.caster.status_component.get_form()
	if form == null or form.attack_statuses.is_empty():
		return
	for target in targets:
		if target.is_dead():
			continue
		for status: StatusData in form.attack_statuses:
			target.apply_status(status, form.attack_statuses[status])


## A form started or ended: the enemies' intent icons show a cut of their target's head, which
## changes with the sprite.
func _on_form_changed(_form: StatusData) -> void:
	for enemy in enemies:
		enemy.refresh_intent()


# ---------------------------------------------------------------------------
# Enemy turn
# ---------------------------------------------------------------------------

func _run_enemy_turn() -> void:
	_set_phase(Phase.ENEMY_TURN)
	_start_of_turn_statuses(enemies)  # Bleeding may kill enemies
	if _check_battle_end():
		return
	for enemy in enemies.duplicate():
		if not enemies.has(enemy) or not enemy.data.acts:
			continue  # dead, or an object: no turn and no delay
		await _enemy_act(enemy)
		if _check_battle_end():
			return
		await get_tree().create_timer(ENEMY_ACTION_DELAY, false).timeout  # false: frozen by the pause menu
	_end_of_turn_statuses(enemies)
	_start_player_turn()


## One enemy's turn: skip if stunned, charge if the action has a windup, otherwise carry out
## the planned action, then plan the next one (shown to the player during their turn).
func _enemy_act(enemy: Character) -> void:
	if not enemy.data.acts:
		return
	if enemy.is_incapacitated():  # stunned or asleep
		return  # turn skipped (a windup does not progress either), the stun loses a stack at the end of the enemy phase
	if not _intent_is_valid(enemy):
		_plan_intent(enemy)
	var intent := enemy.intent
	if intent == null:
		return

	if intent.windup_left > 0:  # charging: no action this turn
		intent.windup_left -= 1
		enemy.refresh_intent()
		return

	await _execute_intent(enemy, intent)
	if enemies.has(enemy):
		_plan_intent(enemy)  # telegraph the next action


## Walks to the target (or to the AOE spot), hits, then applies the effects.
## Every kind of EnemyAction uses this: only the targets and the numbers change.
func _execute_intent(enemy: Character, intent: EnemyIntent) -> void:
	var action := intent.action
	var is_area := action.kind == EnemyAction.Kind.AOE
	var focus := intent.spot if is_area else intent.target.global_position

	var ideal := CardData.closest_in_range(enemy.global_position, focus, action.approach_distance)
	var destination := _free_position_at(ideal, enemy.global_position, focus, enemy)
	enemy.face_towards(focus)
	await _move_characters({enemy: destination}, MOVE_TIME)
	enemy.face_towards(focus)

	var targets := _intent_targets(intent)  # a copy: deaths below change `allies`
	var damage := action.get_damage()
	if damage > 0:
		for target in targets:
			target.take_hit(damage)
	_apply_action_effects(enemy, action, targets)
	_free_dead()
	_update_facings()


## Who the intent hits: everyone of the heroes inside the circle for an AOE
## (checked now, so a hero who walked away is spared), otherwise the single target.
func _intent_targets(intent: EnemyIntent) -> Array[Character]:
	var result: Array[Character] = []
	if intent.action.kind == EnemyAction.Kind.AOE:
		for ally in allies:
			if ally.global_position.distance_to(intent.spot) <= intent.action.aoe_radius:
				result.append(ally)
	elif intent.target != null and not intent.target.is_dead():
		result.append(intent.target)
	return result


## Statuses of an enemy action. TARGET = the ones hit (or the buffed enemy), SELF = the caster.
## The trigger is ignored: everything happens when the action resolves (ON_KILL is skipped).
func _apply_action_effects(enemy: Character, action: EnemyAction, targets: Array[Character]) -> void:
	for effect in action.effects:
		if effect.trigger != StatusApplication.Trigger.ON_PLAY:
			continue
		if effect.recipient == StatusApplication.Recipient.SELF:
			enemy.apply_status(effect.status, effect.stacks)
		else:
			for target in targets:
				if not target.is_dead():
					target.apply_status(effect.status, effect.stacks)


# ---------------------------------------------------------------------------
# Enemy intents (what each enemy plans to do next turn)
# ---------------------------------------------------------------------------

## Chooses the next action of an enemy and who/where it aims at. The player sees it
## (head of the target, action name, AOE circle) and can react during their turn.
func _plan_intent(enemy: Character) -> void:
	if not is_instance_valid(enemy) or not enemy.data.acts:  # an object never plans anything
		return
	var action := _pick_action(enemy)
	if action == null:  # nothing possible (for example no hero left)
		enemy.intent = null
		intents_changed.emit()
		return

	var intent := EnemyIntent.new(action)
	if action.kind == EnemyAction.Kind.AOE:
		intent.spot = allies.pick_random().global_position  # fixed now: heroes can leave the circle
	else:
		intent.target = _candidates_for(action, enemy).pick_random()
	enemy.intent = intent
	_face_intent(enemy)
	intents_changed.emit()


## Weighted random choice among the actions that have at least one possible target.
func _pick_action(enemy: Character) -> EnemyAction:
	var actions := _get_actions(enemy)
	var options: Array[EnemyAction] = []
	var total := 0
	for action: EnemyAction in actions:
		if action == null or _candidates_for(action, enemy).is_empty():
			continue
		options.append(action)
		var weight: int = actions[action]
		total += maxi(weight, 0)
	if options.is_empty():
		return null
	if total <= 0:
		return options.pick_random()  # every weight is 0: all equally likely

	var roll := randi_range(1, total)
	for action in options:
		var weight: int = actions[action]
		roll -= maxi(weight, 0)
		if roll <= 0:
			return action
	return options.back()


## The actions of an enemy, or a basic melee attack (with a warning) when none is set.
func _get_actions(enemy: Character) -> Dictionary:
	if not enemy.data.actions.is_empty():
		return enemy.data.actions
	if not _warned_no_actions.has(enemy.data.id):
		_warned_no_actions[enemy.data.id] = true
		push_warning("%s has no EnemyAction in CharacterData.actions: using a basic melee attack." % enemy.data.id)
	if _fallback_action == null:
		_fallback_action = EnemyAction.new()
		_fallback_action.display_name = "Attack"
	return {_fallback_action: 1}


## Everyone this action can be aimed at: the heroes, or for a BUFF the other enemies.
func _candidates_for(action: EnemyAction, enemy: Character) -> Array[Character]:
	var pool: Array[Character] = []
	if action.targets_own_side():
		for other in enemies:
			if other != enemy or action.can_target_self:
				pool.append(other)
	else:
		pool.append_array(allies)
	return pool


## False when the planned target is gone (or nothing is planned).
func _intent_is_valid(enemy: Character) -> bool:
	var intent := enemy.intent
	if intent == null:
		return false
	if intent.action.kind == EnemyAction.Kind.AOE:
		return true
	var target := enemy.intent_target
	return target != null and (allies.has(target) or enemies.has(target))


## The target of an intent died: keep the same action (and its windup) on a new target,
## or plan something else if the action has no possible target anymore.
func _retarget_intent(enemy: Character) -> void:
	var intent := enemy.intent
	var pool := _candidates_for(intent.action, enemy)
	if pool.is_empty():
		_plan_intent(enemy)
		return
	intent.target = pool.pick_random()
	enemy.refresh_intent()
	_face_intent(enemy)


## The enemy looks at what it plans to hit (or at the AOE spot).
func _face_intent(enemy: Character) -> void:
	var intent := enemy.intent
	if intent == null:
		return
	if intent.action.kind == EnemyAction.Kind.AOE:
		enemy.face_towards(intent.spot)
	elif enemy.intent_target != null:
		enemy.face_towards(enemy.intent_target.global_position)


# ---------------------------------------------------------------------------
# Statuses (Bleeding, Stun...)
# ---------------------------------------------------------------------------

## Start of a side's turn: damage over time. Deaths are handled as usual.
func _start_of_turn_statuses(team: Array[Character]) -> void:
	for character in team.duplicate():
		character.status_component.start_of_turn()
	_free_dead()
	_update_facings()


## End of a side's turn: TURNS statuses lose their stacks.
func _end_of_turn_statuses(team: Array[Character]) -> void:
	for character in team:
		character.status_component.end_of_turn()


# ---------------------------------------------------------------------------
# Deaths and end of battle
# ---------------------------------------------------------------------------

func _on_character_died(character: Character) -> void:
	allies.erase(character)
	enemies.erase(character)
	neutrals.erase(character)
	character.hide()
	_dead.append(character)  # freed later, awaiting code may still hold a reference

	if character.is_ally():
		if _in_expedition:
			GameState.run.set_health(character.data.id, 0)  # down until a camp heals him
		deck.remove_cards_of(character)

	# Enemies that planned to act on the fallen character (hero hit, or enemy to buff) choose again
	for enemy in enemies:
		if enemy.intent != null and enemy.intent.target == character:
			_retarget_intent(enemy)
	intents_changed.emit()  # also hides the AOE circle of a dead enemy

	if objective != null and objective.is_started():
		objective.on_character_died(character)


func _free_dead() -> void:
	for character in _dead:
		if is_instance_valid(character):
			character.queue_free()
	_dead.clear()


## Called after every action. Returns true when the battle just ended.
## Victory comes from the objective; defeat is "all allies dead" or the objective failing.
func _check_battle_end() -> bool:
	objective_updated.emit()
	if objective.is_complete():
		_end_battle(true)
	elif allies.is_empty() or objective.is_failed():
		_end_battle(false)
	else:
		return false
	return true


func _end_battle(victory: bool) -> void:
	_set_phase(Phase.ENDED)
	_record_result(victory)
	battle_ended.emit(victory)


## Hands the outcome to the run: the heroes keep the health they have left, and the
## result is stored so the expedition screen can continue from it. Written right
## away (not on "Continue") so it survives closing the game on the victory screen.
func _record_result(victory: bool) -> void:
	if not _in_expedition:
		return
	var run := GameState.run
	for ally in allies:
		run.set_health(ally.data.id, ally.health.current_health)
	run.battle_result = RunState.BattleResult.VICTORY if victory else RunState.BattleResult.DEFEAT


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _set_phase(new_phase: Phase) -> void:
	phase = new_phase
	phase_changed.emit(phase)


func _set_actions(value: int) -> void:
	actions_left = value
	actions_changed.emit(actions_left)


func _set_mana(value: int) -> void:
	mana = maxi(value, 0)
	mana_changed.emit(mana)


# ---------------------------------------------------------------------------
# Move action: click a hero, then an empty spot (walk) or a character (push)
# ---------------------------------------------------------------------------
# Independent from cards: it costs one move of the hero, not an action. The MoveController
# handles the clicks and the preview; the rules are here.

func _set_redraws(value: int) -> void:
	redraws_left = maxi(value, 0)
	redraws_changed.emit(redraws_left)


func _set_moves(value: int) -> void:
	moves_left = maxi(value, 0)
	moves_changed.emit(moves_left)


## Can this hero start a move right now? (The team needs a move left, and the hero must be able to act.)
func can_move(character: Character) -> bool:
	return (
		phase == Phase.PLAYER_TURN
		and is_instance_valid(character)
		and character.is_ally()
		and not character.is_dead()
		and not character.is_incapacitated()
		and moves_left > 0)


## The character whose circle (the clickable area) contains this world point, or null.
func get_character_at(point: Vector2) -> Character:
	var best: Character = null
	var best_distance := INF
	for team in [allies, enemies]:
		for character in team:
			var distance := point.distance_to(character.global_position)
			if distance <= character.shape.radius and distance < best_distance:
				best = character
				best_distance = distance
	return best


## A walk of `mover` to `spot`: valid if the spot is free (no overlap, no wall) and no wall is on the way.
func plan_walk(mover: Character, spot: Vector2) -> MovePlan:
	var plan := MovePlan.new()
	plan.kind = MovePlan.Kind.WALK
	plan.mover = mover
	plan.destination = spot
	plan.valid = (
		can_move(mover)
		and spot.distance_to(mover.global_position) >= 1.0
		and _is_spot_free(spot, mover)
		and _clamp_move(mover, mover.global_position, spot).is_equal_approx(spot))
	return plan


## `mover` hits `victim` like a billiard ball. `aim` is the mouse position: the push goes from the victim
## toward it, kept inside a cone centered on the line mover -> victim (the way the mover walks).
## The mover stops in contact with the victim, which slides PUSH_DISTANCE (less if a wall or a
## character is in the way). Hitting a character deals damage, see COLLISION_DAMAGE_*.
func plan_push(mover: Character, victim: Character, aim: Vector2) -> MovePlan:
	var plan := MovePlan.new()
	plan.kind = MovePlan.Kind.PUSH
	plan.mover = mover
	plan.victim = victim
	var from := mover.global_position
	var start := victim.global_position

	_aim_push(plan, from, aim)

	# The mover ends touching the victim, on the side opposite to the push
	plan.destination = start - plan.direction * (mover.shape.radius + victim.shape.radius)

	var slide := _slide_victim(plan, get_move_push_distance(mover))

	plan.valid = (
		can_move(mover)
		and victim != mover
		and not victim.is_dead()
		and victim.data.can_be_moved
		and _is_spot_free(plan.destination, mover)
		and _clamp_move(mover, from, plan.destination).is_equal_approx(plan.destination)
		and (slide >= 1.0 or plan.collided != null))  # a push that goes nowhere is refused
	return plan


## Sets plan.axis (the line from `from`, where the pusher stands, to the victim: the center of the cone)
## and plan.direction (from the victim toward `aim`, kept inside the cone; the axis itself for NO_AIM).
func _aim_push(plan: MovePlan, from: Vector2, aim: Vector2) -> void:
	var start := plan.victim.global_position
	plan.axis = from.direction_to(start)
	if plan.axis == Vector2.ZERO:
		plan.axis = Vector2.RIGHT
	plan.direction = plan.axis
	if aim != NO_AIM:
		var swing := clampf(plan.axis.angle_to(start.direction_to(aim)), -PUSH_CONE_HALF_ANGLE, PUSH_CONE_HALF_ANGLE)
		plan.direction = plan.axis.rotated(swing)


## The victim slides up to `distance` px along plan.direction until a wall or a character stops it.
## Fills plan.push_end, plan.collided and the collision damage. Returns how far it slides.
func _slide_victim(plan: MovePlan, distance: float) -> float:
	var start := plan.victim.global_position
	if not plan.victim.data.can_be_moved:  # an object doesn't slide, so it can't collide either
		plan.push_end = start
		return 0.0
	var wall_end := _clamp_move(plan.victim, start, start + plan.direction * distance)
	var slide := start.distance_to(wall_end)
	var hit := _find_push_collision(plan, start, slide)
	if not hit.is_empty():
		plan.collided = hit["who"]
		slide = hit["at"]
		if plan.collided.data.team == CharacterData.Team.NEUTRAL:
			plan.damage_to_victim = COLLISION_DAMAGE_OPPONENT  # a hostage is never hurt
		elif plan.collided.is_ally() == plan.victim.is_ally():
			plan.damage_to_victim = COLLISION_DAMAGE_SAME_TEAM
			plan.damage_to_other = COLLISION_DAMAGE_SAME_TEAM
		else:
			plan.damage_to_victim = COLLISION_DAMAGE_OPPONENT
	plan.push_end = plan.victim.global_position + plan.direction * slide
	return slide


## True if the player aims the push of this card with the cone: a one-target card with a knockback.
## (AOE, several targets and chains keep the automatic push straight away from the caster.)
func has_push_aim(card: CardInstance) -> bool:
	match card.data.target_type:
		CardData.TargetType.AOE, CardData.TargetType.MULTIPLE, CardData.TargetType.CHAINED:
			return false
	return get_card_knockback(card) != CardData.Knockback.NONE


## How far the card pushes its target: 48 px (standard) or 96 px (forceful), see KNOCKBACK_DISTANCE.
func get_card_push_distance(card: CardInstance) -> float:
	return KNOCKBACK_DISTANCE.get(get_card_knockback(card), 0.0)


## The knockback the card really has: its own, raised to the one of the caster's form for attack
## cards (Ibex: every attack pushes, forcefully; the aimed cone and the preview follow from it).
func get_card_knockback(card: CardInstance) -> CardData.Knockback:
	var own := card.data.knockback
	if not is_attack_card(card) or card.caster.status_component == null:
		return own
	var from_form := _form_knockback(card.caster.status_component.get_form())
	return from_form if _knockback_rank(from_form) > _knockback_rank(own) else own


## An attack card: it targets enemies and deals damage. Form riders and form knockback apply to these.
func is_attack_card(card: CardInstance) -> bool:
	return card.data.target_team == CardData.TargetTeam.ENEMY and card.damage > 0


## StatusData.attack_knockback (0 none, 1 standard, 2 forceful) as a CardData.Knockback.
func _form_knockback(form: StatusData) -> CardData.Knockback:
	if form == null:
		return CardData.Knockback.NONE
	match form.attack_knockback:
		1:
			return CardData.Knockback.STANDARD
		2:
			return CardData.Knockback.FORCEFUL
	return CardData.Knockback.NONE


func _knockback_rank(knockback: CardData.Knockback) -> int:
	match knockback:
		CardData.Knockback.STANDARD:
			return 1
		CardData.Knockback.FORCEFUL:
			return 2
	return 0


## How far the move action pushes: PUSH_DISTANCE, or more if the mover's form gives a stronger
## knockback (Ibex: 96 px).
func get_move_push_distance(mover: Character) -> float:
	if mover.status_component == null:
		return PUSH_DISTANCE
	var from_form := _form_knockback(mover.status_component.get_form())
	return maxf(PUSH_DISTANCE, KNOCKBACK_DISTANCE.get(from_form, 0.0))


## The push of a card (has_push_aim) on `target`, for the preview and for the real push.
## The cone is centered on the line from where the caster stands to the target (`from`; by default
## where it will stand after its approach) and is 40 degrees wide; `aim` (the mouse) picks the direction
## inside it. The target slides get_card_push_distance(), stopped by a wall or the first character it hits
## (same collision damage as the move action). Always valid: a push that goes nowhere never blocks the card.
func plan_card_push(card: CardInstance, target: Character, aim: Vector2, from: Vector2 = NO_AIM) -> MovePlan:
	var plan := MovePlan.new()
	plan.kind = MovePlan.Kind.PUSH
	plan.mover = card.caster
	plan.victim = target
	if from == NO_AIM:
		from = card.caster.global_position
		if card.data.target_team == CardData.TargetTeam.ENEMY:
			from = find_approach_position(card, from, target)  # the caster walks first
	plan.destination = from
	_aim_push(plan, from, aim)
	_slide_victim(plan, get_card_push_distance(card))
	plan.valid = not target.is_dead()
	return plan


## The first character (not the mover, not the victim) that the victim runs into while sliding
## `reach` px from `start` along plan.direction. {"who": Character, "at": distance} or {}.
func _find_push_collision(plan: MovePlan, start: Vector2, reach: float) -> Dictionary:
	var best := {}
	var best_distance := INF
	for team in [allies, enemies, neutrals]:
		for other in team:
			if other == plan.mover or other == plan.victim:
				continue
			# Circle against circle: |offset + direction * t| = contact
			var contact: float = plan.victim.shape.radius + other.shape.radius
			var offset: Vector2 = start - other.global_position
			var b := offset.dot(plan.direction)
			var c := offset.length_squared() - contact * contact
			var discriminant := b * b - c
			if discriminant < 0.0:
				continue
			var t := -b - sqrt(discriminant)
			if t < 0.0:
				if c <= 0.0 and b < 0.0:
					t = 0.0  # already touching and moving into it
				else:
					continue  # behind the victim
			if t <= reach and t < best_distance:
				best_distance = t
				best = {"who": other, "at": t}
	return best


## Runs a plan from plan_walk() / plan_push(). Use `await battle.do_move(plan)`.
## Does nothing if the plan is no longer valid.
func do_move(plan: MovePlan) -> void:
	if plan == null or not plan.valid or not can_move(plan.mover):
		return
	if plan.kind == MovePlan.Kind.PUSH and (not is_instance_valid(plan.victim) or plan.victim.is_dead()):
		return

	_set_phase(Phase.RESOLVING)
	_set_moves(moves_left - 1)

	if plan.kind == MovePlan.Kind.WALK:
		await _move_characters({plan.mover: plan.destination}, MOVE_TIME)
	else:
		plan.mover.face_towards(plan.victim.global_position)
		await _move_characters({plan.mover: plan.destination}, MOVE_TIME)
		await _move_characters({plan.victim: plan.push_end}, KNOCKBACK_TIME)
		_apply_collision(plan)

	_free_dead()
	_update_facings()
	if not _check_battle_end():
		_set_phase(Phase.PLAYER_TURN)


## The pushed character hit someone: damage through take_hit (armor absorbs, Evasion can dodge).
func _apply_collision(plan: MovePlan) -> void:
	var other := plan.collided
	if other == null or not is_instance_valid(other):
		return
	if plan.damage_to_victim > 0 and not plan.victim.is_dead():
		plan.victim.take_hit(plan.damage_to_victim)
	if plan.damage_to_other > 0 and not other.is_dead():
		other.take_hit(plan.damage_to_other)


# ---------------------------------------------------------------------------
# Walls (TileMapLayer)
# ---------------------------------------------------------------------------

var _wall_layer := -1  # index of the `blocked` custom data layer in the TileSet (-1 = none)


func _setup_walls() -> void:
	if map_layer == null:
		for child in get_children():
			if child is TileMapLayer:
				map_layer = child
				break
	if map_layer == null or map_layer.tile_set == null:
		return  # no map: nothing blocks anyone
	_wall_layer = map_layer.tile_set.get_custom_data_layer_by_name(WALL_DATA)
	if _wall_layer < 0:
		push_warning("Battle: the TileSet has no custom data layer '%s' (bool): no wall tiles." % WALL_DATA)
	if show_walls_debug:
		var overlay := Node2D.new()
		overlay.z_index = 100
		add_child(overlay)
		overlay.draw.connect(_draw_walls_debug.bind(overlay))
		overlay.queue_redraw()


func _draw_walls_debug(overlay: Node2D) -> void:
	var half := Vector2(map_layer.tile_set.tile_size) * 0.5
	for cell in map_layer.get_used_cells():
		if not _is_wall_cell(cell):
			continue
		var center := map_layer.map_to_local(cell)
		var corners := PackedVector2Array()
		for sign_vector in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			corners.append(overlay.to_local(map_layer.to_global(center + sign_vector * half)))
		overlay.draw_colored_polygon(corners, Color(1.0, 0.0, 0.0, 0.35))


## True if this cell holds a tile marked `blocked`.
func _is_wall_cell(cell: Vector2i) -> bool:
	var data := map_layer.get_cell_tile_data(cell)
	if data == null or _wall_layer < 0:
		return false
	var blocked: bool = data.get_custom_data(WALL_DATA)
	return blocked


## True if a point of the world is on ground (not a wall tile, not outside the painted map).
func _point_is_walkable(point: Vector2) -> bool:
	var cell := map_layer.local_to_map(map_layer.to_local(point))
	if map_layer.get_cell_tile_data(cell) == null:
		return not empty_cells_are_walls
	return not _is_wall_cell(cell)


## True if a character standing at `at` touches no wall. The body is its centre plus a ring
## of points (shape.radius x WALL_BODY_FACTOR), so it can't stand half inside a wall.
## Without a mover only the point itself is tested. Public: the UI can use it for previews.
func is_walkable(at: Vector2, mover: Character = null) -> bool:
	if map_layer == null:
		return true
	if not _point_is_walkable(at):
		return false
	if mover == null:
		return true
	var radius: float = mover.shape.radius * WALL_BODY_FACTOR
	for i in WALL_BODY_SAMPLES:
		var point := at + Vector2.from_angle(TAU * i / WALL_BODY_SAMPLES) * radius
		if not _point_is_walkable(point):
			return false
	return true


## Walks the straight line from `from` to `to` and stops at the last spot before a wall
## (or the map edge). Returns `to` when the way is clear.
func _clamp_move(mover: Character, from: Vector2, to: Vector2) -> Vector2:
	if map_layer == null:
		return to
	var distance := from.distance_to(to)
	if distance < 0.01:
		return to
	var steps := ceili(distance / WALL_STEP)
	var last := from
	for i in range(1, steps + 1):
		var spot := from.lerp(to, float(i) / steps)
		if not is_walkable(spot, mover):
			return last
		last = spot
	return to


## Moves several characters at once and waits until they arrive.
## moves: { Character: Vector2 destination }
## Walls stop every move at the last free spot (this is what keeps knockback inside the map).
func _move_characters(moves: Dictionary, duration: float) -> void:
	var tween: Tween = null
	for character in moves:
		if not character.data.can_be_moved:
			continue
		var destination := _clamp_move(character, character.global_position, moves[character])
		if character.global_position.is_equal_approx(destination):
			continue
		if tween == null:
			tween = create_tween().set_parallel(true)
		tween.tween_property(character, "global_position", destination, duration)
	if tween != null:
		await tween.finished


## Allies look at their closest enemy; enemies look at what they plan to do (their target
## or the AOE spot), or at the closest ally if they have no valid plan.
## Called after anything that moves or removes characters (spawn, card, enemy action).
## Attackers face their actual target while they strike.
func _update_facings() -> void:
	_face_closest(allies, enemies)
	for enemy in enemies:
		if not enemy.data.acts:
			continue  # an object never turns
		if _intent_is_valid(enemy):
			_face_intent(enemy)
		else:
			var closest := _closest_to(enemy, allies)
			if closest != null:
				enemy.face_towards(closest.global_position)


func _face_closest(team: Array[Character], opponents: Array[Character]) -> void:
	for character in team:
		var closest := _closest_to(character, opponents)
		if closest != null:
			character.face_towards(closest.global_position)


func _closest_to(character: Character, candidates: Array[Character]) -> Character:
	var best: Character = null
	var best_distance := INF
	for candidate in candidates:
		var distance := character.global_position.distance_squared_to(candidate.global_position)
		if distance < best_distance:
			best = candidate
			best_distance = distance
	return best
