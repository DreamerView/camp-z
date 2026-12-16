## The parts of the combat HUD that draw themselves: the kill streak and the compass.
const Style = preload("res://scripts/interface_style.gd")

## "Серия ×4" over the time left to continue it.
class Streak extends Control:
	const WIDTH := 150.0
	const HEIGHT := 34.0
	var count := 0
	var ratio := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size = Vector2(WIDTH, HEIGHT)
		hide()

	func show_progress(kills: int, remaining: float) -> void:
		visible = kills >= 2 and remaining > 0.0
		if visible and (kills != count or remaining != ratio):
			count = kills
			ratio = remaining
			queue_redraw()

	func _draw() -> void:
		var font := Style.display(700)
		var line := "Серия ×%d" % count
		draw_string_outline(font, Vector2(0, 22), line, HORIZONTAL_ALIGNMENT_RIGHT, size.x, 20, 6, Color(Style.BG, 0.62))
		draw_string(font, Vector2(0, 22), line, HORIZONTAL_ALIGNMENT_RIGHT, size.x, 20, Style.ORANGE)
		draw_rect(Rect2(size.x - 110, 28, 110, 4), Color(Style.BG, 0.5))
		draw_rect(Rect2(size.x - 110 * ratio, 28, 110 * ratio, 4), Style.ORANGE)

## A strip of the horizon: С В Ю З, ticks between them and the mark of the camp, under a fixed pointer.
class Compass extends Control:
	const SPAN := PI * 0.9           # how much of the horizon fits the strip
	const LETTERS := {0: "С", 2: "В", 4: "Ю", 6: "З"}
	var heading := 0.0               # radians, clockwise from north
	var camp := 0.0                  # the direction of the camp, the same way
	var near := true                 # in the camp: no mark

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func point(to: float, home: float, at_home: bool) -> void:
		if absf(angle_difference(to, heading)) < 0.008 and absf(angle_difference(home, camp)) < 0.02 and near == at_home:
			return
		heading = to
		camp = home
		near = at_home
		queue_redraw()

	func along(angle: float) -> float:
		return size.x * 0.5 + angle_difference(heading, angle) / SPAN * size.x

	func _draw() -> void:
		var font := Style.display(600)
		for index in 24:
			var angle := TAU * index / 24.0
			var x := along(angle)
			if x < 6.0 or x > size.x - 6.0:
				continue
			var fade := 1.0 - pow(absf(x / size.x * 2.0 - 1.0), 3.0)
			if index % 3 == 0 and LETTERS.has(index / 3):
				var letter: String = LETTERS[index / 3]
				draw_string_outline(font, Vector2(x - 12, 18), letter, HORIZONTAL_ALIGNMENT_CENTER, 24, 17, 5, Color(Style.BG, 0.55 * fade))
				draw_string(font, Vector2(x - 12, 18), letter, HORIZONTAL_ALIGNMENT_CENTER, 24, 17, Color(Style.LIGHT, fade))
			else:
				draw_rect(Rect2(x - 2, 6, 4, 11), Color(Style.BG, 0.35 * fade))
				draw_rect(Rect2(x - 1, 7, 2, 9), Color(Style.LIGHT, 0.6 * fade))
		draw_colored_polygon(PackedVector2Array([Vector2(size.x * 0.5 - 5, 0), Vector2(size.x * 0.5 + 5, 0), Vector2(size.x * 0.5, 5)]), Style.ORANGE)
		if not near:
			var at := Vector2(clampf(along(camp), 10.0, size.x - 10.0), 29)
			draw_circle(at, 9, Color(Style.BG, 0.6))
			Style.Icons.draw(self, "camp", at, 6, Style.ORANGE)

## The weapons the hero carries with their keys; the one in hand is amber. One weapon: nothing to choose, no strip.
class Slots extends Control:
	const Rules = preload("res://scripts/rules.gd")
	const STEP := 66.0
	var owned := []
	var current := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size.y = 26

	func show_weapons(carried, held: String) -> void:
		var now := []
		for id in Rules.WEAPONS:
			if carried.has(id):
				now.append(id)
		if now != owned or held != current:
			owned = now
			current = held
			queue_redraw()

	func _draw() -> void:
		if owned.size() < 2:
			return
		var keys := Rules.WEAPONS.keys()
		var x := size.x - STEP * owned.size()
		for id: String in owned:
			var tint := Style.ORANGE if id == current else Color(Style.LIGHT, 0.7)
			draw_string(Style.display(700), Vector2(x + 8, 18), str(keys.find(id) + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tint)
			var art := Style.weapon(id)
			draw_texture_rect(art, Rect2(x + 18, 4, 46, 17), false, tint)
			if id == current:
				draw_rect(Rect2(x + 8, 24, STEP - 10, 2), Style.ORANGE)
			x += STEP
