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
	const ATTACK_LIFE_MS := 2400
	const GUARD_HELP_LIFE_MS := 3800
	const GUARD_HELP_COLOR := Color(1.0, 0.81, 0.24)
	const ATTACK_RELAY_MS := 900
	const MAX_ATTACKS := 5
	const GROUP_RADIUS_SQ := 6.25
	var heading := 0.0               # radians, clockwise from north
	var camp := 0.0                  # the direction of the camp, the same way
	var near := true                 # in the camp: no mark
	var attacks: Array[Vector2] = []
	var guard_help: Dictionary = {}
	var expires := PackedInt64Array()
	var relayed_at := PackedInt64Array()
	var own_attack := Vector2.INF
	var own_expires := 0
	var observer := Vector2.ZERO
	var supply := Vector2.INF
	var survivor_sos := Vector2.INF
	var marker_time := 0
	var pulse_tick := -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func point(to: float, home: float, at_home: bool) -> void:
		if absf(angle_difference(to, heading)) < 0.008 and absf(angle_difference(home, camp)) < 0.02 and near == at_home:
			return
		heading = to
		camp = home
		near = at_home
		queue_redraw()

	func clear_markers() -> void:
		attacks.clear()
		guard_help.clear()
		expires.clear()
		relayed_at.clear()
		own_attack = Vector2.INF
		own_expires = 0
		supply = Vector2.INF
		survivor_sos = Vector2.INF
		queue_redraw()

	func mark_attack(at: Vector2, local_hero: bool) -> bool:
		var now := Time.get_ticks_msec()
		if local_hero:
			own_attack = at
			own_expires = now + ATTACK_LIFE_MS
			queue_redraw()
			return false
		var first := 0
		for i in attacks.size():
			if expires[i] < expires[first]:
				first = i
			if attacks[i].distance_squared_to(at) <= GROUP_RADIUS_SQ:
				var alert := now - relayed_at[i] >= ATTACK_RELAY_MS
				attacks[i] = at
				expires[i] = now + ATTACK_LIFE_MS
				if alert:
					relayed_at[i] = now
				queue_redraw()
				return alert
		if attacks.size() < MAX_ATTACKS:
			attacks.append(at)
			expires.append(now + ATTACK_LIFE_MS)
			relayed_at.append(now)
		else:
			attacks[first] = at
			expires[first] = now + ATTACK_LIFE_MS
			# Replacing a live group still refreshes local HUD; don't emit a packet on every blow.
			var alert := now - relayed_at[first] >= ATTACK_RELAY_MS
			if alert:
				relayed_at[first] = now
			queue_redraw()
			return alert
		queue_redraw()
		return true

	func mark_guard_help(side: int, at: Vector2) -> void:
		guard_help[side] = {"at": at, "until": Time.get_ticks_msec() + GUARD_HELP_LIFE_MS}
		queue_redraw()

	func update_markers(at: Vector2, landed: Vector2, sos := Vector2.INF) -> void:
		var redraw := supply != landed or survivor_sos != sos or (sos.is_finite() and observer != at)
		observer = at
		supply = landed
		survivor_sos = sos
		if attacks.is_empty() and guard_help.is_empty() and own_expires == 0 and not supply.is_finite() and not survivor_sos.is_finite():
			if redraw:
				queue_redraw()
			return
		marker_time = Time.get_ticks_msec()
		for i in range(attacks.size() - 1, -1, -1):
			if marker_time >= expires[i]:
				attacks.remove_at(i)
				expires.remove_at(i)
				relayed_at.remove_at(i)
				redraw = true
		if own_expires > 0 and marker_time >= own_expires:
			own_expires = 0
			own_attack = Vector2.INF
			redraw = true
		for side in guard_help.keys():
			if marker_time >= int(guard_help[side].until):
				guard_help.erase(side)
				redraw = true
		var tick := floori(float(marker_time) * 0.01)
		if tick != pulse_tick:
			pulse_tick = tick
			redraw = true
		if redraw:
			queue_redraw()

	func marker_x(at: Vector2) -> float:
		var offset := at - observer
		return clampf(along(heading if offset.length_squared() < 0.01 else atan2(offset.x, -offset.y)), 8.0, size.x - 8.0)

	func pulse_dot(x: float, y: float, tint: Color, strength: float, outline := false) -> void:
		var center := Vector2(x, y)
		draw_circle(center, 6.0, Color(Style.BG, 0.8), true, -1, true)
		var radius := 3.6 + strength
		var color := Color(tint, 0.52 + 0.48 * strength)
		if outline:
			draw_circle(center, radius, color, false, 1.8, true)
		else:
			draw_circle(center, radius, color, true, -1, true)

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
		if not attacks.is_empty() or not guard_help.is_empty() or own_attack.is_finite() or supply.is_finite() or survivor_sos.is_finite():
			var strength := 0.5 + sin(float(marker_time % 1000) * TAU / 1000.0) * 0.5
			for at in attacks:
				var replaced := false
				for warning: Dictionary in guard_help.values():
					replaced = replaced or at.distance_squared_to(warning.at) <= GROUP_RADIUS_SQ
				if not replaced:
					pulse_dot(marker_x(at), 29.0, Style.SALMON, strength)
			if own_attack.is_finite():
				pulse_dot(marker_x(own_attack), 29.0, Style.SALMON, strength)
			for warning: Dictionary in guard_help.values():
				pulse_dot(marker_x(warning.at), 29.0, GUARD_HELP_COLOR, strength)
			if supply.is_finite():
				var x := marker_x(supply)
				# Keep the different meanings legible even when both bearings are the same.
				var shared := own_attack.is_finite() and absf(x - marker_x(own_attack)) < 12.0
				for at in attacks:
					shared = shared or absf(x - marker_x(at)) < 12.0
				for warning: Dictionary in guard_help.values():
					shared = shared or absf(x - marker_x(warning.at)) < 12.0
				pulse_dot(x, 37.0 if shared else 29.0, Color.WHITE, 1.0 - strength, true)
			if survivor_sos.is_finite():
				var x := marker_x(survivor_sos)
				var shared := (supply.is_finite() and absf(x - marker_x(supply)) < 12.0) \
					or (own_attack.is_finite() and absf(x - marker_x(own_attack)) < 12.0)
				for warning: Dictionary in guard_help.values():
					shared = shared or absf(x - marker_x(warning.at)) < 12.0
				for at in attacks:
					shared = shared or absf(x - marker_x(at)) < 12.0
				var center := Vector2(x, 10.0 if shared else 29.0)
				draw_circle(center, 7.0, Color(Style.BG, 0.9), true, -1, true)
				draw_circle(center, 4.2 + strength, Color(0.31, 0.98, 0.54, 0.62 + strength * 0.38), true, -1, true)
				draw_line(center - Vector2(2.1, 0), center + Vector2(2.1, 0), Style.BG, 1.1, true)
				draw_line(center - Vector2(0, 2.1), center + Vector2(0, 2.1), Style.BG, 1.1, true)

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
