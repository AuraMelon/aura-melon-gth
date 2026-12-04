extends Control
## The round dial drawn on the wrist watch (rendered into a SubViewport).
##  - outer ring: green when safe, pulses red faster the closer the monster is
##  - compass ticks with N/E/S/W rotating around you
##  - centre: heading-up map with the safe zone, pylons, you and the monster
##  - top: real clock, bottom: status and monster distance
## In the lobby it shows the clock, the word LOBBY and the launch countdown.

const Config = preload("res://scripts/config.gd")

var mode: String = "level"            # "level" or "lobby"
var player_pos: Vector2 = Vector2.ZERO
var heading_deg: float = 0.0
var monster_pos: Vector2 = Vector2.ZERO
var monster_dist: float = 999.0
var monster_active: bool = false
var hunted: bool = false
var safe: bool = true
var status_text: String = "SAFE"
var landmarks: Array = []
var countdown: int = -1               # lobby launch countdown, -1 = none
var caught: int = 0
var escapes: int = 0

var _t: float = 0.0


func threat() -> float:
	if not hunted or not monster_active:
		return 0.0
	return clampf(1.0 - monster_dist / 70.0, 0.0, 1.0)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _text(txt: String, y: float, fs: int, col: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	draw_string(font, Vector2(0.0, y), txt, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, col)


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var th: float = threat()
	var pulse: float = 0.5 + 0.5 * sin(_t * (4.0 + th * 14.0))

	# Case, face, and the status ring.
	draw_circle(c, 127.0, Color(0.02, 0.025, 0.03))
	draw_circle(c, 121.0, Color(0.035, 0.07, 0.08))
	var ring_col: Color = Config.SAFE_COLOR
	if mode == "lobby":
		ring_col = Color(1.0, 0.65, 0.15)
	elif not safe:
		ring_col = Config.DANGER_COLOR
	if th > 0.0:
		ring_col = Color(1.0, 0.15 + 0.1 * (1.0 - th), 0.1).lerp(Color(1.0, 0.9, 0.5), pulse * 0.35 * th)
	draw_arc(c, 117.0, 0.0, TAU, 72, ring_col, 4.0 + th * 5.0 * pulse)

	if mode == "lobby":
		_draw_lobby(c)
		return

	# Compass ticks and letters rotating with your heading.
	var font: Font = ThemeDB.fallback_font
	for deg in range(0, 360, 15):
		var a: float = deg_to_rad(float(deg) - heading_deg)
		var dir := Vector2(sin(a), -cos(a))
		var major: bool = deg % 90 == 0
		var r0: float = 100.0 if major else 104.0
		draw_line(c + dir * r0, c + dir * 109.0, Color(0.85, 0.9, 0.95) if major else Color(0.45, 0.55, 0.6), 2.0 if major else 1.0)
		if major:
			var letter: String = ["N", "E", "S", "W"][deg / 90]
			var lc: Color = Color(1.0, 0.35, 0.3) if deg == 0 else Color(0.85, 0.9, 0.95)
			draw_string(font, c + dir * 90.0 + Vector2(-7.0, 7.0), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, lc)
	# forward marker
	draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, -99.0), c + Vector2(-6.0, -112.0), c + Vector2(6.0, -112.0)]), Color(1.0, 0.85, 0.2))

	# Heading-up map.
	var map_r: float = 66.0
	var map_c: Vector2 = c + Vector2(0.0, 2.0)
	draw_circle(map_c, map_r, Color(0.05, 0.1, 0.07))
	draw_arc(map_c, map_r, 0.0, TAU, 48, Color(0.3, 0.45, 0.4), 1.5)
	var hr: float = deg_to_rad(heading_deg)
	var view_range: float = 75.0
	var scale: float = map_r / view_range
	var sr: float = Config.SAFE_RADIUS * scale
	# keep the player in the middle of the dial, map slides underneath
	var ctr_map: Vector2 = map_c + (-player_pos * scale).rotated(-hr)
	draw_arc(ctr_map, Config.MAP_RADIUS * scale, 0.0, TAU, 64, Color(0.4, 0.5, 0.55, 0.6), 1.0)
	draw_circle(ctr_map, sr, Color(0.2, 0.9, 0.4, 0.45))
	draw_arc(ctr_map, sr, 0.0, TAU, 24, Config.SAFE_COLOR, 1.5)
	for lm: Dictionary in landmarks:
		var off_l: Vector2 = ((lm["pos"] as Vector2) - player_pos).rotated(-hr) * scale
		var inside: bool = off_l.length() < map_r - 6.0
		if not inside:
			off_l = off_l.normalized() * (map_r - 6.0)
		draw_circle(map_c + off_l, 5.5 if inside else 3.5, lm["color"])
	if monster_active and monster_dist < 70.0:
		var mp: Vector2 = map_c + (monster_pos - player_pos).rotated(-hr) * scale
		var off: Vector2 = mp - map_c
		if off.length() > map_r - 6.0:
			mp = map_c + off.normalized() * (map_r - 6.0)
		var pr: float = 5.0 + pulse * 2.5
		draw_circle(mp, pr + 4.0, Color(1.0, 0.1, 0.05, 0.35))
		draw_circle(mp, pr, Color(1.0, 0.2, 0.12))
	# you
	draw_colored_polygon(PackedVector2Array([map_c + Vector2(0.0, -9.0), map_c + Vector2(-6.0, 7.0), map_c + Vector2(0.0, 3.0), map_c + Vector2(6.0, 7.0)]), Color.WHITE)

	# Clock on top, status at the bottom.
	var td: Dictionary = Time.get_time_dict_from_system()
	_text("%02d:%02d" % [td["hour"], td["minute"]], 38.0, 28, Color(0.75, 0.95, 1.0))
	var scol: Color = Config.SAFE_COLOR if safe else Config.DANGER_COLOR
	if monster_active and monster_dist < 900.0:
		_text("%s  %d m" % [status_text, roundi(monster_dist)], 223.0, 24, scol)
	else:
		_text(status_text, 223.0, 26, scol)
	_text("escapes %d  caught %d" % [escapes, caught], 243.0, 16, Color(0.6, 0.7, 0.72))


func _draw_lobby(c: Vector2) -> void:
	# A slow radar sweep for style.
	var a: float = _t * 1.4
	for i in 14:
		var aa: float = a - float(i) * 0.05
		var col := Color(1.0, 0.65, 0.15, 0.22 * (1.0 - float(i) / 14.0))
		draw_line(c, c + Vector2(cos(aa), sin(aa)) * 108.0, col, 3.0)
	draw_arc(c, 70.0, 0.0, TAU, 48, Color(0.35, 0.3, 0.2, 0.7), 1.5)
	draw_arc(c, 40.0, 0.0, TAU, 40, Color(0.35, 0.3, 0.2, 0.5), 1.0)
	var td: Dictionary = Time.get_time_dict_from_system()
	_text("%02d:%02d" % [td["hour"], td["minute"]], 142.0, 58, Color(1.0, 0.9, 0.7))
	if countdown >= 0:
		_text("LAUNCH %d" % countdown, 196.0, 30, Color(1.0, 0.3, 0.2))
	else:
		_text("LOBBY", 192.0, 28, Color(1.0, 0.65, 0.15))
		_text("punch START", 218.0, 16, Color(0.7, 0.65, 0.55))
	_text("escapes %d  caught %d" % [escapes, caught], 241.0, 14, Color(0.6, 0.6, 0.55))
	_text("STANDBY", 60.0, 18, Color(0.55, 0.5, 0.4))
