extends Control
## Top-down map drawn into a SubViewport and shown on the left wrist.
## North is up. Green circle = safe zone, white arrow = you, red dot = monster
## (only shown when it is close), coloured dots = the four landmark pylons.

const Config = preload("res://scripts/config.gd")

var player_pos: Vector2 = Vector2.ZERO
var player_dir: Vector2 = Vector2(0.0, -1.0)
var monster_pos: Vector2 = Vector2.ZERO
var monster_visible: bool = false
var landmarks: Array = []

var _t: float = 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _to_map(p: Vector2, radius: float) -> Vector2:
	return size * 0.5 + p / Config.MAP_RADIUS * radius


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5 - 12.0
	draw_circle(c, r + 10.0, Color(0.02, 0.03, 0.04))
	draw_circle(c, r, Color(0.07, 0.12, 0.07))
	draw_arc(c, r, 0.0, TAU, 64, Color(0.55, 0.65, 0.75), 2.0)

	var sr: float = Config.SAFE_RADIUS / Config.MAP_RADIUS * r
	draw_circle(c, sr, Color(0.2, 0.9, 0.4, 0.4))
	draw_arc(c, sr, 0.0, TAU, 32, Color(0.3, 1.0, 0.5), 2.0)

	var font: Font = ThemeDB.fallback_font
	for lm: Dictionary in landmarks:
		var lp: Vector2 = _to_map(lm["pos"], r)
		draw_circle(lp, 6.0, lm["color"])
		draw_string(font, lp + Vector2(-5.0, 20.0), str(lm["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)

	if monster_visible:
		var mp: Vector2 = _to_map(monster_pos, r)
		var pulse: float = 7.0 + sin(_t * 8.0) * 2.5
		draw_circle(mp, pulse + 4.0, Color(1.0, 0.1, 0.05, 0.35))
		draw_circle(mp, pulse, Color(1.0, 0.15, 0.1))

	var pp: Vector2 = _to_map(player_pos, r)
	var d: Vector2 = player_dir.normalized()
	var perp := Vector2(-d.y, d.x)
	var tri := PackedVector2Array([pp + d * 12.0, pp - d * 8.0 + perp * 7.0, pp - d * 8.0 - perp * 7.0])
	draw_colored_polygon(tri, Color.WHITE)
