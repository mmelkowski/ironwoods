class_name CardDeck
extends RefCounted
## The team's shared deck: draw pile, hand and discard pile.
## Knows nothing about the battle rules, it only moves cards between piles.

signal hand_changed

const MAX_HAND_SIZE := 6

var draw_pile: Array[CardInstance] = []
var hand: Array[CardInstance] = []
var discard_pile: Array[CardInstance] = []


## Builds the draw pile from the deck of every given hero, then shuffles it.
func build_from(heroes: Array[Character]) -> void:
	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	for hero in heroes:
		for card_data in HeroDeck.get_cards(hero.data):
			draw_pile.append(CardInstance.new(card_data, hero))
	draw_pile.shuffle()
	hand_changed.emit()


## Draws until the hand is full. Does nothing if the hand is already full.
func draw_to_full() -> void:
	while hand.size() < MAX_HAND_SIZE:
		if not _draw_one():
			break
	hand_changed.emit()


## Puts a card straight into the hand, even if the hand is full (a card given by an objective).
## It stays there until played: draw_to_full() never discards the hand.
func add_to_hand(card: CardInstance) -> void:
	hand.append(card)
	hand_changed.emit()


func discard(card: CardInstance) -> void:
	hand.erase(card)
	discard_pile.append(card)
	hand_changed.emit()


## Swaps a card of the hand for a new one from the draw pile (the new card takes its place in the
## hand) and sends the old card to the discard pile. The new card is drawn first, so a reshuffle
## of the discard pile can never bring back the card being replaced.
## Returns false, and changes nothing, if the card is not in the hand or there is nothing to draw.
func redraw(card: CardInstance) -> bool:
	var index := hand.find(card)
	if index == -1 or not _refill_draw_pile():
		return false
	hand[index] = draw_pile.pop_back()
	discard_pile.append(card)
	hand_changed.emit()
	return true


## True if something can be drawn (the draw pile, or the discard pile it would be refilled from).
func can_draw() -> bool:
	return not draw_pile.is_empty() or not discard_pile.is_empty()


## Removes every card of a hero (used when a hero dies).
func remove_cards_of(hero: Character) -> void:
	for pile in [draw_pile, hand, discard_pile]:
		for i in range(pile.size() - 1, -1, -1):
			if pile[i].caster == hero:
				pile.remove_at(i)
	hand_changed.emit()


func _draw_one() -> bool:
	if not _refill_draw_pile():
		return false
	hand.append(draw_pile.pop_back())
	return true


## Makes sure the draw pile has a card: an empty one is refilled with the shuffled discard pile.
## False if both piles are empty.
func _refill_draw_pile() -> bool:
	if draw_pile.is_empty():
		if discard_pile.is_empty():
			return false
		draw_pile.append_array(discard_pile)
		discard_pile.clear()
		draw_pile.shuffle()
	return true
