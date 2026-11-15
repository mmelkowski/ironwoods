class_name RedrawRing
extends Control
## Circular progress ring drawn over a card while the player holds the redraw key.
## Created by code by Hand (no scene needed). Set `progress` from 0.0 to 1.0.

const RING_WIDTH := 38.0
const TRACK_COLOR := Color(1, 1, 1, 0.25)
const FILL_COLOR := Color(1.0, 0.85, 0.3, 1.0)
const BACKDROP_COLOR := Color(0, 0, 0, 0.55)
const MAX_POINTS := 64

var progress := 0.0:
	set(value):
		progress = clampf(value, 0.0, 1.0)
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # never steals the clicks of the card


func _draw() -> void:
	var center := size / 2.0
	var radius := minf(size.x, size.y) / 8.0
	draw_circle(center, radius + RING_WIDTH - 14, BACKDROP_COLOR)
	draw_arc(center, radius, 0.0, TAU, MAX_POINTS, TRACK_COLOR, RING_WIDTH, true)
	if progress > 0.0:
		# Starts at the top and goes clockwise
		var points := maxi(2, ceili(MAX_POINTS * progress))
		draw_arc(center, radius, -PI / 2.0, -PI / 2.0 + TAU * progress, points, FILL_COLOR, RING_WIDTH, true)
