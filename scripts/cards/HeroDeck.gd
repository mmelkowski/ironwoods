class_name HeroDeck
extends RefCounted
## The one place that answers "which cards does this hero play?".
## A collection is every copy the hero owns; a deck is the DECK_SIZE copies chosen from it.

const DECK_SIZE := 8


## Every copy the hero owns, one entry per copy. Cards gained later (crafting, rewards) are added here.
static func get_collection(hero: CharacterData) -> Array[CardData]:
	var cards: Array[CardData] = []
	for list: Array in [hero.deck, hero.card_pool]:
		for card: CardData in list:
			if card != null:
				cards.append(card)
	return cards


## How many cards the deck must hold: less than DECK_SIZE only if the hero owns fewer.
static func get_deck_size(hero: CharacterData) -> int:
	return mini(DECK_SIZE, get_collection(hero).size())


## What is saved for a card: its id, or its file path while it has no id.
static func get_card_key(card: CardData) -> StringName:
	return card.id if card.id != &"" else StringName(card.resource_path)


## The deck the hero plays. Always full: a hero never edited, or a saved card that no longer
## exists, is completed with the unused copies, in the order of `deck` then `card_pool`.
static func get_cards(hero: CharacterData) -> Array[CardData]:
	var unused := get_collection(hero)
	_check_keys(hero, unused)
	var count := mini(DECK_SIZE, unused.size())
	var cards: Array[CardData] = []
	for key: StringName in GameState.profile.get_hero_deck(hero.id):
		if cards.size() == count:
			break
		for i in unused.size():
			if get_card_key(unused[i]) == key:
				cards.append(unused.pop_at(i))
				break
	while cards.size() < count:
		cards.append(unused.pop_front())
	return cards


## Stores a deck in the profile (not on disk: call GameState.save_game() after).
## Refused, returning false, if the deck does not have the required size.
static func set_cards(hero: CharacterData, cards: Array[CardData]) -> bool:
	if cards.size() != get_deck_size(hero):
		return false
	var keys: Array[StringName] = []
	for card in cards:
		keys.append(get_card_key(card))
	GameState.profile.set_hero_deck(hero.id, keys)
	return true


## Two different cards with the same id would be mixed up (easy to do by duplicating a .tres).
static func _check_keys(hero: CharacterData, cards: Array[CardData]) -> void:
	var seen := {}
	for card in cards:
		var key := get_card_key(card)
		if seen.get(key, card) != card:
			push_warning("HeroDeck: two different cards of '%s' share the id '%s'." % [hero.id, key])
		seen[key] = card
