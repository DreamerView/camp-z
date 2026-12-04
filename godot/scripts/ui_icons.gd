## Simple line icons drawn with primitives, so the web build needs no icon font or textures.
static func draw(item: CanvasItem, kind: String, c: Vector2, s: float, color: Color) -> void:
	var w := maxf(2.0, s * 0.16)
	match kind:
		"fire":
			item.draw_arc(c, s * 0.62, 0, TAU, 32, color, w, true)
			for axis in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				item.draw_line(c + axis * s * 0.38, c + axis * s * 1.0, color, w, true)
			item.draw_circle(c, w * 0.75, color)
		"jump":
			for k in 2:
				var y := c.y + s * (0.05 + 0.45 * k) - s * 0.25
				item.draw_polyline(PackedVector2Array([Vector2(c.x - s * 0.62, y + s * 0.32), Vector2(c.x, y - s * 0.3), Vector2(c.x + s * 0.62, y + s * 0.32)]), color, w * 1.2, true)
		"reload":
			item.draw_arc(c, s * 0.62, -PI * 0.35, PI * 1.35, 28, color, w, true)
			var tip := c + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * s * 0.62
			item.draw_colored_polygon(PackedVector2Array([tip + Vector2(-s * 0.36, -s * 0.12), tip + Vector2(s * 0.12, s * 0.36), tip + Vector2(s * 0.2, -s * 0.3)]), color)
		"aim":
			item.draw_arc(c, s * 0.5, 0, TAU, 28, color, w, true)
			item.draw_line(c + Vector2(-s, 0), c + Vector2(-s * 0.25, 0), color, w, true)
			item.draw_line(c + Vector2(s * 0.25, 0), c + Vector2(s, 0), color, w, true)
			item.draw_line(c + Vector2(0, -s), c + Vector2(0, -s * 0.25), color, w, true)
			item.draw_line(c + Vector2(0, s * 0.25), c + Vector2(0, s), color, w, true)
		"build":
			var handle := PackedVector2Array([c + Vector2(-0.62, 0.78) * s, c + Vector2(-0.82, 0.58) * s, c + Vector2(0.12, -0.36) * s, c + Vector2(0.32, -0.16) * s])
			item.draw_colored_polygon(handle, color)
			var head := PackedVector2Array([c + Vector2(-0.18, -0.62) * s, c + Vector2(0.18, -0.98) * s, c + Vector2(0.92, -0.24) * s, c + Vector2(0.56, 0.12) * s])
			item.draw_colored_polygon(head, color)
		"shop":
			item.draw_rect(Rect2(c + Vector2(-0.7, -0.25) * s, Vector2(1.4, 1.05) * s), color)
			item.draw_arc(c + Vector2(0, -0.25) * s, s * 0.4, PI, TAU, 16, color, w, true)
		"menu":
			for k in 3:
				var y := c.y + (k - 1) * s * 0.5
				item.draw_line(Vector2(c.x - s * 0.7, y), Vector2(c.x + s * 0.7, y), color, w * 1.15, true)
		"pause":
			item.draw_rect(Rect2(c + Vector2(-0.55, -0.7) * s, Vector2(0.38, 1.4) * s), color)
			item.draw_rect(Rect2(c + Vector2(0.17, -0.7) * s, Vector2(0.38, 1.4) * s), color)
		"close":
			item.draw_line(c + Vector2(-0.6, -0.6) * s, c + Vector2(0.6, 0.6) * s, color, w * 1.3, true)
			item.draw_line(c + Vector2(0.6, -0.6) * s, c + Vector2(-0.6, 0.6) * s, color, w * 1.3, true)
		"swap":
			item.draw_line(c + Vector2(-0.75, -0.3) * s, c + Vector2(0.6, -0.3) * s, color, w, true)
			item.draw_colored_polygon(PackedVector2Array([c + Vector2(0.85, -0.3) * s, c + Vector2(0.45, -0.62) * s, c + Vector2(0.45, 0.02) * s]), color)
			item.draw_line(c + Vector2(0.75, 0.35) * s, c + Vector2(-0.6, 0.35) * s, color, w, true)
			item.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.85, 0.35) * s, c + Vector2(-0.45, 0.03) * s, c + Vector2(-0.45, 0.67) * s]), color)
		"camp":
			var flame := PackedVector2Array()
			for k in 25:
				var t := float(k) / 24.0 * TAU
				var r := s * (0.52 + 0.4 * pow(maxf(0.0, -sin(t)), 3.0))
				flame.append(c + Vector2(cos(t) * s * 0.52 * (1.0 - 0.45 * maxf(0.0, -sin(t))), sin(t) * r * 1.1) + Vector2(0, s * 0.15))
			item.draw_colored_polygon(flame, color)
		"eye":
			var lid := PackedVector2Array()
			for k in 17:
				var t := float(k) / 16.0 * PI
				lid.append(c + Vector2(-cos(t) * s * 0.95, -sin(t) * s * 0.55))
			for k in 17:
				var t := float(k) / 16.0 * PI
				lid.append(c + Vector2(cos(t) * s * 0.95, sin(t) * s * 0.55))
			item.draw_polyline(lid, color, w, true)
			item.draw_circle(c, s * 0.3, color)
		"phone":
			item.draw_rect(Rect2(c - Vector2(0.45, 0.8) * s, Vector2(0.9, 1.6) * s), color, false, w)
			item.draw_circle(c + Vector2(0, 0.6) * s, w * 0.6, color)

