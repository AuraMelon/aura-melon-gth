extends RefCounted
## The black house: the one house on the street you can walk into. Front door open, a living room
## with a sofa and a flickering TV, a kitchen, stairs to the upstairs hallway, two bedrooms and a
## bathroom - where a blue portal swirls in the toilet bowl.
## Local frame like houses.gd: front wall at z = 0 facing +Z, body z in [-D, 0], x in [-W/2, W/2].

const Houses = preload("res://scripts/world/houses.gd")
const Nature = preload("res://scripts/world/nature.gd")

const W := 12.0
const D := 10.0
const F1 := 0.5            # ground floor height (top of the foundation)
const STORY := 2.9
const F2 := F1 + STORY     # upstairs floor
const TOP := F2 + 2.9      # attic floor / ceiling of the upstairs
const T := 0.2             # outer wall thickness
const DOOR_X := 2.9
const STAIR_X0 := 4.3      # stairs run along the right wall, rising toward the back
const STAIR_Z0 := -1.1     # a proper landing at the foot (not jammed against the front wall)
const STAIR_GAP := 0.08    # a skirt board between the steps and the side wall
const STEPS := 14
const RUN := 0.265
const HOLE_FRONT := -0.85  # the stairwell opening upstairs starts here

var geo
var h                       # Houses helper (local -> world, windows, roof)
var lights: Array = []      # [{pos, color, energy, range}]
var portal_pos: Vector3     # centre of the swirl in the toilet (world)
var return_spawn: Vector3   # where you come back to (upstairs hallway, world)
var return_yaw: float = 0.0
var door_world: Vector3


func build(g, origin: Vector3, yaw: float) -> void:
	geo = g
	h = Houses.new(g, origin, yaw)
	h.trim_mat = "trim_black"
	h.shutter_mat = "trim_black"
	_shell()
	_upstairs_floor()
	_stairs()
	_interior_walls()
	_living_room()
	_kitchen()
	_bedrooms()
	_bathroom()
	_skirting()
	door_world = h.L(Vector3(DOOR_X, 0, 0.5))
	return_spawn = h.L(Vector3(2.2, F2, -3.8))
	return_yaw = yaw + PI * 0.5


## Is the world point p inside the house?
func contains(p: Vector3) -> bool:
	var l: Vector3 = h.b.inverse() * (p - h.o)
	return l.x > -W * 0.5 and l.x < W * 0.5 and l.z > -D and l.z < 0.0 and l.y < TOP + 0.5


## The swirling portal in the toilet bowl, its blue glow, sparkles and hum.
func make_portal(parent: Node3D, mats: Dictionary) -> void:
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.44, 0.44)
	q.mesh = qm
	q.material_override = mats["portal"]
	q.position = portal_pos
	q.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(q)
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 1.6
	p.position = portal_pos
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.18
	p.emission_ring_inner_radius = 0.05
	p.emission_ring_height = 0.01
	p.direction = Vector3.UP
	p.spread = 20.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.5
	p.gravity = Vector3.ZERO
	p.orbit_velocity_min = 0.6
	p.orbit_velocity_max = 1.0
	var pm := QuadMesh.new()
	pm.size = Vector2(0.02, 0.02)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.albedo_color = Color(0.5, 0.85, 1.0)
	pm.material = sm
	p.mesh = pm
	parent.add_child(p)


func box(mat: String, c: Vector3, size: Vector3, collide: bool = true) -> void:
	geo.box(mat, h.L(c), size, h.yaw, collide, true)      # with bottoms: you see ceilings from below


## Wall along X (front/back) at z = zc, spanning x0..x1 and y0..y1, with door-shaped openings
## [xa, xb, top] cut out of it.
func wall_x(mat: String, zc: float, th: float, x0: float, x1: float, y0: float, y1: float, holes: Array = []) -> void:
	var xs: Array = [x0]
	for o: Array in holes:
		xs.append(o[0])
		xs.append(o[1])
	xs.append(x1)
	for i in range(0, xs.size() - 1):
		var a: float = xs[i]
		var b: float = xs[i + 1]
		if b - a < 0.001:
			continue
		var hole_top: float = -1.0
		for o: Array in holes:
			if absf(o[0] - a) < 0.001 and absf(o[1] - b) < 0.001:
				hole_top = o[2]
		if hole_top < 0.0:
			box(mat, Vector3((a + b) * 0.5, (y0 + y1) * 0.5, zc), Vector3(b - a, y1 - y0, th))
		elif hole_top < y1:
			box(mat, Vector3((a + b) * 0.5, (hole_top + y1) * 0.5, zc), Vector3(b - a, y1 - hole_top, th))


## Same along Z at x = xc.
func wall_z(mat: String, xc: float, th: float, z0: float, z1: float, y0: float, y1: float, holes: Array = []) -> void:
	var zs: Array = [z0]
	for o: Array in holes:
		zs.append(o[0])
		zs.append(o[1])
	zs.append(z1)
	for i in range(0, zs.size() - 1):
		var a: float = zs[i]
		var b: float = zs[i + 1]
		if b - a < 0.001:
			continue
		var hole_top: float = -1.0
		for o: Array in holes:
			if absf(o[0] - a) < 0.001 and absf(o[1] - b) < 0.001:
				hole_top = o[2]
		if hole_top < 0.0:
			box(mat, Vector3(xc, (y0 + y1) * 0.5, (a + b) * 0.5), Vector3(th, y1 - y0, b - a))
		elif hole_top < y1:
			box(mat, Vector3(xc, (hole_top + y1) * 0.5, (a + b) * 0.5), Vector3(th, y1 - hole_top, b - a))


func _shell() -> void:
	var hx: float = W * 0.5
	box("brick", Vector3(0, F1 * 0.5, -D * 0.5), Vector3(W + 0.12, F1, D + 0.12))
	box("floor_wood", Vector3(0, F1 + 0.005, -D * 0.5), Vector3(W - 0.4, 0.01, D - 0.4), false)
	var yt: float = TOP + 0.15
	var door := [[DOOR_X - 0.6, DOOR_X + 0.6, F1 + 2.35]]
	# outer skin (black siding) and inner skin (plaster)
	wall_x("siding_black", -0.05, 0.1, -hx, hx, F1, yt, door)
	wall_x("plaster", -0.15, 0.1, -hx + T, hx - T, F1, yt, [[DOOR_X - 0.6, DOOR_X + 0.6, F1 + 2.35]])
	wall_x("siding_black", -D + 0.05, 0.1, -hx, hx, F1, yt)
	wall_x("plaster", -D + 0.15, 0.1, -hx + T, hx - T, F1, yt)
	for s in [-1.0, 1.0]:
		wall_z("siding_black", s * (hx - 0.05), 0.1, -D, 0.0, F1, yt)
		wall_z("plaster", s * (hx - 0.15), 0.1, -D + T, -T, F1, yt)
	# attic floor = upstairs ceiling, then the roof
	box("plaster", Vector3(0, TOP + 0.075, -D * 0.5), Vector3(W, 0.15, D))
	h.gable_x("shingle_black", -hx, hx, 0.0, -D, TOP + 0.15, deg_to_rad(36.0), 0.45, "siding_black")
	box("brick", Vector3(-hx + 1.3, TOP + 2.0, -D * 0.62), Vector3(1.0, 4.4, 1.0))
	# door frame, the door swung open against the inside wall, porch with steps
	box("trim_black", Vector3(DOOR_X, F1 + 2.42, 0.04), Vector3(1.5, 0.14, 0.1), false)
	box("trim_black", Vector3(DOOR_X - 0.67, F1 + 1.18, 0.04), Vector3(0.14, 2.36, 0.1), false)
	box("trim_black", Vector3(DOOR_X + 0.67, F1 + 1.18, 0.04), Vector3(0.14, 2.36, 0.1), false)
	box("door_red", Vector3(DOOR_X - 0.62, F1 + 1.15, -0.78), Vector3(0.06, 2.3, 1.15))
	box("concrete_plain", Vector3(DOOR_X, 0.165, 0.8), Vector3(3.4, 0.33, 1.6))
	box("concrete_plain", Vector3(DOOR_X, 0.085, 1.85), Vector3(2.0, 0.17, 0.5))
	box("shingle_black", Vector3(DOOR_X, F1 + 2.95, 0.9), Vector3(3.8, 0.16, 2.0))
	for sx in [-1.5, 1.5]:
		geo.cyl("trim_black", h.L(Vector3(DOOR_X + sx, 0.33, 1.6)), h.L(Vector3(DOOR_X + sx, F1 + 2.9, 1.6)), 0.09, 0.08, 8, false, true)
	# windows: dark glass outside, warm evening light inside
	for x in [-4.3, -1.6, 1.0]:
		h.window_front(x, F2 + 1.4, 0.0, 1.0, 1.35, false, true)
		_win_in(x, F2 + 1.4, 1.0, 1.35, 0)
	h.window_front(-3.6, F1 + 1.5, 0.0, 1.9, 1.4, false, true)
	_win_in(-3.6, F1 + 1.5, 1.9, 1.4, 0)
	h.window_front(4.6, F2 + 1.4, 0.0, 1.0, 1.35, false, true)
	_win_in(4.6, F2 + 1.4, 1.0, 1.35, 0)
	for x in [-3.0, 2.6]:
		h.window_on(PI, Vector3(0, 0, -D), -x, F2 + 1.4, 1.0, 1.2, false)
		_win_in(x, F2 + 1.4, 1.0, 1.2, 1)
	h.window_on(PI, Vector3(0, 0, -D), -2.6, F1 + 1.5, 1.2, 1.1, false)
	_win_in(2.6, F1 + 1.5, 1.2, 1.1, 1)


## Glowing pane on the inside face of the front (side 0) or back (side 1) wall.
func _win_in(x: float, y: float, w: float, hh: float, side: int) -> void:
	if side == 0:
		var z: float = -0.205
		h.lquad("window_in", Vector3(x + w * 0.5, y - hh * 0.5, z), Vector3(x - w * 0.5, y - hh * 0.5, z), Vector3(x - w * 0.5, y + hh * 0.5, z), Vector3(x + w * 0.5, y + hh * 0.5, z))
	else:
		var z2: float = -D + 0.205
		h.lquad("window_in", Vector3(x - w * 0.5, y - hh * 0.5, z2), Vector3(x + w * 0.5, y - hh * 0.5, z2), Vector3(x + w * 0.5, y + hh * 0.5, z2), Vector3(x - w * 0.5, y + hh * 0.5, z2))


func _upstairs_floor() -> void:
	var hx: float = W * 0.5 - T
	var hole_z: float = STAIR_Z0 - float(STEPS) * RUN - 0.1      # back edge of the stair opening
	# slab with an opening above the stairs
	box("plaster", Vector3((-hx + STAIR_X0) * 0.5, F2 - 0.1, -D * 0.5), Vector3(STAIR_X0 + hx, 0.2, D - 2 * T))
	box("plaster", Vector3((STAIR_X0 + hx) * 0.5, F2 - 0.1, (hole_z + (-D + T)) * 0.5), Vector3(hx - STAIR_X0, 0.2, hole_z + D - T))
	box("plaster", Vector3((STAIR_X0 + hx) * 0.5, F2 - 0.1, (HOLE_FRONT - T) * 0.5), Vector3(hx - STAIR_X0, 0.2, -T - HOLE_FRONT))
	box("floor_wood", Vector3((-hx + STAIR_X0) * 0.5, F2 + 0.005, -D * 0.5), Vector3(STAIR_X0 + hx, 0.01, D - 2 * T), false)
	box("floor_wood", Vector3((STAIR_X0 + hx) * 0.5, F2 + 0.005, (hole_z + (-D + T)) * 0.5), Vector3(hx - STAIR_X0, 0.01, hole_z + D - T), false)
	box("floor_wood", Vector3((STAIR_X0 + hx) * 0.5, F2 + 0.005, (HOLE_FRONT - T) * 0.5), Vector3(hx - STAIR_X0, 0.01, -T - HOLE_FRONT), false)
	# banister around the opening: along its open side and across its front edge
	var z0: float = HOLE_FRONT
	var z1: float = hole_z
	rb("furn_wood", Vector3(STAIR_X0 - 0.04, F2 + 0.95, (z0 + z1) * 0.5), Vector3(0.08, 0.07, z0 - z1 + 0.08), 0.015)
	geo.col_box(h.L(Vector3(STAIR_X0 - 0.04, F2 + 0.5, (z0 + z1) * 0.5)), Vector3(0.08, 1.0, z0 - z1))
	var n: int = 13
	for i in n + 1:
		var z: float = z0 + (z1 - z0) * float(i) / float(n)
		rb("trim", Vector3(STAIR_X0 - 0.04, F2 + 0.47, z), Vector3(0.035, 0.94, 0.035), 0.008, false)
	rb("furn_wood", Vector3((STAIR_X0 + hx) * 0.5, F2 + 0.95, HOLE_FRONT - 0.04), Vector3(hx - STAIR_X0 + 0.08, 0.07, 0.08), 0.015)
	geo.col_box(h.L(Vector3((STAIR_X0 + hx) * 0.5, F2 + 0.5, HOLE_FRONT - 0.04)), Vector3(hx - STAIR_X0, 1.0, 0.08))
	for i in 4:
		var x: float = STAIR_X0 + (hx - STAIR_X0) * float(i + 1) / 5.0
		rb("trim", Vector3(x, F2 + 0.47, HOLE_FRONT - 0.04), Vector3(0.035, 0.94, 0.035), 0.008, false)
	for q in [[STAIR_X0 - 0.04, HOLE_FRONT - 0.04], [STAIR_X0 - 0.04, hole_z]]:
		rb("furn_wood", Vector3(q[0], F2 + 0.55, q[1]), Vector3(0.1, 1.1, 0.1), 0.02, false)
	lights.append({"pos": h.L(Vector3(2.0, TOP - 0.35, -3.0)), "color": Color(1.0, 0.78, 0.5), "energy": 1.2, "range": 7.0})


func _stairs() -> void:
	var rise: float = STORY / float(STEPS)
	var x1: float = W * 0.5 - T - STAIR_GAP
	var xm: float = (STAIR_X0 + x1) * 0.5
	var sw: float = x1 - STAIR_X0
	for k in STEPS:
		var top: float = F1 + rise * float(k + 1)
		var za: float = STAIR_Z0 - RUN * float(k)
		var zb: float = STAIR_Z0 - RUN * float(k + 1) - (0.1 if k == STEPS - 1 else 0.0)
		# the riser block (collision) and a tread with a rounded nosing that overhangs a little
		box("furn_wood", Vector3(xm, (F1 + top - 0.035) * 0.5, (za + zb) * 0.5), Vector3(sw - 0.04, top - 0.035 - F1, za - zb), false)
		rb("floor_wood", Vector3(xm, top - 0.0175, (za + zb) * 0.5 + 0.02), Vector3(sw, 0.035, za - zb + 0.04), 0.012, false)
		geo.col_box(h.L(Vector3(xm, (F1 + top) * 0.5, (za + zb) * 0.5)), Vector3(sw, top - F1, za - zb))
	# skirt boards: one against the wall, one (the stringer) on the open side
	var zt: float = STAIR_Z0 - RUN * float(STEPS)
	_sloped_board("trim", x1, x1 + STAIR_GAP, STAIR_Z0 + 0.05, zt, F1 + 0.02, F2, 0.32)
	_sloped_board("furn_wood", STAIR_X0 - 0.06, STAIR_X0, STAIR_Z0 + 0.05, zt, F1 + 0.02, F2, 0.34)
	# handrails: on the open side on posts, and a wall rail on brackets
	var a2 := Vector3(STAIR_X0 + 0.03, F1 + 0.95, STAIR_Z0 + 0.1)
	var b2 := Vector3(STAIR_X0 + 0.03, F2 + 0.95, zt)
	geo.cyl("furn_wood", h.L(a2), h.L(b2), 0.035, 0.035, 10, true, false)
	geo.col_capsule(h.L(a2), h.L(b2), 0.04)
	rb("furn_wood", Vector3(STAIR_X0 + 0.03, F1 + 0.55, STAIR_Z0 + 0.1), Vector3(0.11, 1.1, 0.11), 0.02)
	lathe("furn_wood", Vector3(STAIR_X0 + 0.03, F1 + 1.1, STAIR_Z0 + 0.1), [Vector2(0.0, 0.0), Vector2(0.07, 0.0), Vector2(0.07, 0.03), Vector2(0.04, 0.06), Vector2(0.05, 0.1), Vector2(0.0, 0.13)], 12)
	for k in range(1, STEPS, 2):
		var z: float = STAIR_Z0 - RUN * (float(k) + 0.5)
		var y: float = F1 + rise * float(k + 1)
		var rail_y: float = F1 + 0.95 + (F2 - F1) * (STAIR_Z0 - z) / (STAIR_Z0 - zt)
		rb("trim", Vector3(STAIR_X0 + 0.03, (y + rail_y) * 0.5, z), Vector3(0.035, rail_y - y, 0.035), 0.008, false)
	var a3 := Vector3(x1 - 0.06, F1 + 0.9, STAIR_Z0 - 0.2)
	var b3 := Vector3(x1 - 0.06, F2 + 0.9, zt + 0.2)
	geo.cyl("chrome", h.L(a3), h.L(b3), 0.022, 0.022, 8, true, false)
	for t in [0.15, 0.5, 0.85]:
		var p: Vector3 = a3.lerp(b3, t)
		rb("chrome", Vector3(x1 - 0.03, p.y, p.z), Vector3(0.06, 0.02, 0.02), 0.006, false)


## A board sloping up along the stairs (local x0..x1 thick), bottom edge from (za, ya) to (zb, yb).
func _sloped_board(mat: String, x0: float, x1: float, za: float, zb: float, ya: float, yb: float, hh: float) -> void:
	var c: Array = []
	for x: float in [x0, x1]:
		c.append([h.L(Vector3(x, ya, za)), h.L(Vector3(x, yb, zb)), h.L(Vector3(x, yb + hh, zb)), h.L(Vector3(x, ya + hh, za))])
	var l: Array = c[0]
	var r: Array = c[1]
	geo.quad(mat, l[1], l[0], l[3], l[2])
	geo.quad(mat, r[0], r[1], r[2], r[3])
	geo.quad(mat, l[3], r[3], r[2], l[2])
	geo.quad(mat, l[0], l[1], r[1], r[0])
	geo.quad(mat, l[0], r[0], r[3], l[3])
	geo.quad(mat, r[1], l[1], l[2], r[2])


func _interior_walls() -> void:
	var yt: float = TOP
	# upstairs: wall A across the house with the bathroom and back-bedroom doors
	wall_x("plaster", -5.5, 0.12, -W * 0.5 + T, STAIR_X0 - 0.15, F2, yt, [[-4.4, -3.4, F2 + 2.2], [0.6, 1.6, F2 + 2.2]])
	# wall B between the front bedroom and the hallway, wall C between bathroom and back bedroom
	wall_z("plaster", 0.0, 0.12, -5.44, -T, F2, yt, [[-3.4, -2.4, F2 + 2.2]])
	wall_z("plaster_dark", -1.5, 0.12, -D + T, -5.56, F2, yt)
	# downstairs: a half wall between the kitchen and the living room
	wall_z("plaster", 0.6, 0.12, -D + T, -6.0, F1, F1 + 1.1)


## Rounded box in house-local coordinates.
func rb(mat: String, c: Vector3, size: Vector3, bevel: float = 0.02, collide: bool = true, yaw_off: float = 0.0) -> void:
	geo.rbox(mat, h.L(c), size, h.yaw + yaw_off, bevel, collide, true)


func lathe(mat: String, c: Vector3, profile: Array, seg: int = 16, collide_r: float = 0.0) -> void:
	geo.lathe(mat, h.L(c), profile, seg, collide_r)


## Four legs under a rectangle (local), from the floor y0 up to y1.
func legs(mat: String, cx: float, cz: float, sx: float, sz: float, y0: float, y1: float, t: float = 0.05) -> void:
	for q in [[-1, -1], [1, -1], [-1, 1], [1, 1]]:
		rb(mat, Vector3(cx + q[0] * (sx * 0.5 - t), (y0 + y1) * 0.5, cz + q[1] * (sz * 0.5 - t)), Vector3(t, y1 - y0, t), 0.012, false)


func _skirting() -> void:
	var hx: float = W * 0.5 - T
	for fy in [F1, F2]:
		rb("trim", Vector3(0, fy + 0.06, -T - 0.015), Vector3(W - 2 * T, 0.12, 0.03), 0.008, false)
		rb("trim", Vector3(0, fy + 0.06, -D + T + 0.015), Vector3(W - 2 * T, 0.12, 0.03), 0.008, false)
		rb("trim", Vector3(-hx + 0.015, fy + 0.06, -D * 0.5), Vector3(0.03, 0.12, D - 2 * T), 0.008, false)
		rb("trim", Vector3(hx - 0.015, fy + 0.06, -D * 0.5), Vector3(0.03, 0.12, D - 2 * T), 0.008, false)
	# ceiling light fittings over the ceiling lights
	for l: Dictionary in lights:
		var lp: Vector3 = h.b.inverse() * ((l["pos"] as Vector3) - h.o)
		var ceil_y: float = -1.0
		if lp.y > F2 - 0.7 and lp.y < F2:
			ceil_y = F2 - 0.2
		elif lp.y > TOP - 0.7:
			ceil_y = TOP
		if ceil_y > 0.0:
			lathe("lampshade", Vector3(lp.x, ceil_y - 0.16, lp.z), [Vector2(0.02, 0.0), Vector2(0.18, 0.02), Vector2(0.2, 0.1), Vector2(0.06, 0.16)], 14)


func _living_room() -> void:
	var y: float = F1
	rb("carpet", Vector3(-3.3, y + 0.012, -4.4), Vector3(3.2, 0.024, 2.5), 0.01, false)
	# TV console and TV on the left wall
	rb("furn_wood", Vector3(-5.5, y + 0.26, -4.4), Vector3(0.45, 0.52, 1.9), 0.02)
	rb("black_plastic", Vector3(-5.27, y + 0.26, -3.95), Vector3(0.01, 0.38, 0.8), 0.004, false)
	rb("black_plastic", Vector3(-5.27, y + 0.26, -4.85), Vector3(0.01, 0.38, 0.8), 0.004, false)
	rb("black_plastic", Vector3(-5.5, y + 0.56, -4.4), Vector3(0.18, 0.04, 0.5), 0.01, false)
	rb("black_plastic", Vector3(-5.55, y + 1.06, -4.4), Vector3(0.06, 0.82, 1.42), 0.015)
	var sx: float = -5.515
	h.lquad("tv_screen", Vector3(sx, y + 0.7, -3.74), Vector3(sx, y + 0.7, -5.06), Vector3(sx, y + 1.42, -5.06), Vector3(sx, y + 1.42, -3.74))
	# sofa facing the TV
	var fx: float = -1.35
	rb("fabric_grey", Vector3(fx, y + 0.24, -4.4), Vector3(0.95, 0.3, 2.25), 0.06)
	for z in [-3.68, -4.4, -5.12]:
		rb("fabric_grey", Vector3(fx - 0.08, y + 0.46, z), Vector3(0.74, 0.16, 0.7), 0.07, false)
		rb("fabric_grey", Vector3(fx + 0.36, y + 0.72, z), Vector3(0.2, 0.46, 0.68), 0.08, false)
	rb("fabric_grey", Vector3(fx + 0.43, y + 0.56, -4.4), Vector3(0.14, 0.72, 2.25), 0.05)
	for z in [-3.2, -5.6]:
		rb("fabric_grey", Vector3(fx, y + 0.5, z), Vector3(0.95, 0.38, 0.2), 0.08)
	for q in [[-0.4, -3.4], [-0.4, -5.4], [0.4, -3.4], [0.4, -5.4]]:
		lathe("furn_wood", Vector3(fx + q[0], y, q[1]), [Vector2(0.025, 0.0), Vector2(0.03, 0.09)], 8)
	rb("fabric_green", Vector3(fx - 0.05, y + 0.6, -3.6), Vector3(0.14, 0.38, 0.38), 0.07, false, 0.4)
	# coffee table with a lower shelf and a mug
	rb("furn_wood", Vector3(-3.3, y + 0.42, -4.4), Vector3(0.7, 0.045, 1.2), 0.015)
	rb("furn_wood", Vector3(-3.3, y + 0.14, -4.4), Vector3(0.62, 0.025, 1.1), 0.01, false)
	legs("furn_wood", -3.3, -4.4, 0.7, 1.2, y, y + 0.4, 0.05)
	lathe("porcelain", Vector3(-3.2, y + 0.445, -4.1), [Vector2(0.0, 0.0), Vector2(0.04, 0.0), Vector2(0.042, 0.09), Vector2(0.036, 0.09), Vector2(0.034, 0.01)], 12)
	# armchair
	var ac := Vector3(-2.2, y, -7.4)
	rb("fabric_green", ac + Vector3(0, 0.24, 0), Vector3(0.85, 0.3, 0.85), 0.06)
	rb("fabric_green", ac + Vector3(-0.02, 0.45, 0), Vector3(0.68, 0.14, 0.66), 0.06, false)
	rb("fabric_green", ac + Vector3(0.36, 0.66, 0), Vector3(0.16, 0.6, 0.85), 0.06)
	for dz in [-0.38, 0.38]:
		rb("fabric_green", ac + Vector3(0, 0.48, dz), Vector3(0.85, 0.32, 0.12), 0.05)
	# floor lamp
	lathe("black_plastic", Vector3(-5.3, y, -8.7), [Vector2(0.0, 0.0), Vector2(0.16, 0.0), Vector2(0.16, 0.025), Vector2(0.02, 0.035), Vector2(0.018, 1.45), Vector2(0.0, 1.46)], 12)
	lathe("lampshade", Vector3(-5.3, y + 1.38, -8.7), [Vector2(0.24, 0.0), Vector2(0.15, 0.32)], 16)
	lights.append({"pos": h.L(Vector3(-5.2, y + 1.5, -8.4)), "color": Color(1.0, 0.7, 0.4), "energy": 1.0, "range": 6.0})
	# bookshelf on the back wall
	var bx: float = -3.4
	rb("furn_wood", Vector3(bx, y + 1.0, -9.62), Vector3(1.6, 2.0, 0.03), 0.005, false)
	for sx2 in [-0.79, 0.79]:
		rb("furn_wood", Vector3(bx + sx2, y + 1.0, -9.47), Vector3(0.03, 2.0, 0.32), 0.008)
	var bmats: Array = ["book", "book2", "book3", "book4"]
	var r := RandomNumberGenerator.new()
	r.seed = 5
	for i in 5:
		var sy: float = y + 0.02 + 0.45 * float(i)
		rb("furn_wood", Vector3(bx, sy, -9.47), Vector3(1.6, 0.03, 0.32), 0.008, i == 0)
		if i == 4:
			break
		var px: float = bx - 0.72
		while px < bx + 0.68:
			var bw: float = r.randf_range(0.035, 0.07)
			var bh: float = r.randf_range(0.24, 0.34)
			rb(bmats[r.randi_range(0, 3)], Vector3(px + bw * 0.5, sy + 0.015 + bh * 0.5, -9.48), Vector3(bw, bh, r.randf_range(0.2, 0.26)), 0.006, false)
			px += bw + 0.004
			if r.randf() < 0.08:
				px += 0.12
	# a plant in the corner and two framed pictures
	lathe("pot", Vector3(-0.3, y, -9.3), [Vector2(0.0, 0.0), Vector2(0.15, 0.0), Vector2(0.2, 0.38), Vector2(0.17, 0.38), Vector2(0.17, 0.34), Vector2(0.0, 0.34)], 14)
	var rr := RandomNumberGenerator.new()
	rr.seed = 9
	for i in 5:
		var d := Vector3(rr.randf_range(-1, 1), rr.randf_range(0.2, 1), rr.randf_range(-1, 1)).normalized()
		var pc: Vector3 = h.L(Vector3(-0.3, y + 0.75, -9.3))
		Nature.card(geo, "leafcard_bush", pc + d * 0.2, 0.55, rr, pc - Vector3(0, 0.3, 0), 0.4)
	for q in [[-2.9, "art1"], [-1.2, "art2"]]:
		rb("furn_wood", Vector3(q[0], y + 1.65, -0.24), Vector3(0.75, 0.55, 0.03), 0.01, false)
		rb(q[1], Vector3(q[0], y + 1.65, -0.26), Vector3(0.65, 0.45, 0.01), 0.003, false)
	lights.append({"pos": h.L(Vector3(-3.0, F2 - 0.4, -4.5)), "color": Color(1.0, 0.82, 0.62), "energy": 0.8, "range": 6.5})


func _kitchen() -> void:
	var y: float = F1
	var zb: float = -D + T
	# lower cabinets with doors and handles, counter, sink, hob, upper cabinets
	rb("cabinet", Vector3(2.4, y + 0.43, zb + 0.3), Vector3(3.6, 0.86, 0.58), 0.01)
	for i in 6:
		var dx: float = 0.9 + 0.6 * float(i)
		rb("cabinet", Vector3(dx, y + 0.47, zb + 0.6), Vector3(0.56, 0.7, 0.02), 0.008, false)
		rb("chrome", Vector3(dx + 0.2, y + 0.72, zb + 0.62), Vector3(0.02, 0.12, 0.02), 0.006, false)
	rb("black_plastic", Vector3(2.4, y + 0.04, zb + 0.55), Vector3(3.6, 0.08, 0.04), 0.005, false)
	rb("counter", Vector3(2.4, y + 0.885, zb + 0.31), Vector3(3.7, 0.04, 0.64), 0.012)
	rb("metal_grey", Vector3(1.6, y + 0.9, zb + 0.32), Vector3(0.6, 0.012, 0.4), 0.004, false)
	lathe("chrome", Vector3(1.6, y + 0.905, zb + 0.08), [Vector2(0.0, 0.0), Vector2(0.025, 0.0), Vector2(0.015, 0.02), Vector2(0.012, 0.32), Vector2(0.0, 0.33)], 8)
	rb("chrome", Vector3(1.6, y + 1.2, zb + 0.15), Vector3(0.025, 0.025, 0.18), 0.008, false)
	rb("black_plastic", Vector3(3.3, y + 0.91, zb + 0.32), Vector3(0.6, 0.01, 0.5), 0.004, false)
	for q in [[-0.14, -0.12], [0.14, -0.12], [-0.14, 0.12], [0.14, 0.12]]:
		lathe("metal_grey", Vector3(3.3 + q[0], y + 0.915, zb + 0.32 + q[1]), [Vector2(0.0, 0.0), Vector2(0.08, 0.0), Vector2(0.08, 0.006), Vector2(0.0, 0.006)], 12)
	rb("cabinet", Vector3(2.4, y + 1.85, zb + 0.17), Vector3(3.6, 0.7, 0.34), 0.01)
	for i in 6:
		rb("cabinet", Vector3(0.9 + 0.6 * float(i), y + 1.85, zb + 0.345), Vector3(0.56, 0.64, 0.02), 0.008, false)
	# fridge
	rb("appliance", Vector3(5.2, y + 0.95, zb + 0.4), Vector3(0.85, 1.9, 0.75), 0.03)
	rb("appliance", Vector3(5.2, y + 1.32, zb + 0.785), Vector3(0.83, 0.02, 0.02), 0.005, false)
	rb("chrome", Vector3(4.85, y + 1.0, zb + 0.8), Vector3(0.025, 0.5, 0.03), 0.01, false)
	# dining table and chairs
	var tc := Vector3(2.4, y, -7.3)
	rb("furn_wood", tc + Vector3(0, 0.75, 0), Vector3(1.5, 0.05, 0.9), 0.02)
	legs("furn_wood", tc.x, tc.z, 1.4, 0.8, y, y + 0.73, 0.06)
	for q in [[-0.38, -0.62], [0.38, -0.62], [-0.38, 0.62], [0.38, 0.62]]:
		var cc: Vector3 = tc + Vector3(q[0], 0, q[1])
		var back: float = -0.2 if q[1] < 0.0 else 0.2
		rb("furn_wood", cc + Vector3(0, 0.45, 0), Vector3(0.42, 0.04, 0.42), 0.015)
		legs("furn_wood", cc.x, cc.z, 0.42, 0.42, y, y + 0.44, 0.035)
		rb("furn_wood", cc + Vector3(0, 0.75, back), Vector3(0.42, 0.34, 0.035), 0.015, false)
	lathe("lampshade", Vector3(2.4, F2 - 0.95, -7.3), [Vector2(0.24, 0.0), Vector2(0.18, 0.12), Vector2(0.03, 0.4)], 16)
	geo.cyl("black_plastic", h.L(Vector3(2.4, F2 - 0.55, -7.3)), h.L(Vector3(2.4, F2 - 0.2, -7.3)), 0.006, 0.006, 4, false, false)
	lights.append({"pos": h.L(Vector3(2.4, F2 - 1.0, -7.3)), "color": Color(1.0, 0.85, 0.65), "energy": 0.9, "range": 6.0})


func _bedrooms() -> void:
	var y: float = F2
	# front bedroom: bed with headboard against the left wall, nightstand, dresser
	var bc := Vector3(-4.6, y, -2.4)
	rb("furn_wood", bc + Vector3(0, 0.18, 0), Vector3(2.15, 0.3, 1.7), 0.03)
	rb("bedding", bc + Vector3(0.05, 0.42, 0), Vector3(2.0, 0.2, 1.6), 0.08)
	rb("duvet", bc + Vector3(0.35, 0.54, 0), Vector3(1.45, 0.1, 1.68), 0.05, false)
	for dz in [-0.38, 0.38]:
		rb("bedding", bc + Vector3(-0.72, 0.6, dz), Vector3(0.36, 0.14, 0.62), 0.07, false)
	rb("furn_wood", bc + Vector3(-1.08, 0.55, 0), Vector3(0.08, 1.1, 1.75), 0.03)
	var ns := Vector3(-5.35, y, -0.85)
	rb("furn_wood", ns + Vector3(0, 0.28, 0), Vector3(0.45, 0.56, 0.45), 0.02)
	rb("furn_wood", ns + Vector3(0.23, 0.36, 0), Vector3(0.01, 0.16, 0.36), 0.004, false)
	lathe("porcelain", ns + Vector3(0, 0.56, 0), [Vector2(0.0, 0.0), Vector2(0.08, 0.0), Vector2(0.1, 0.12), Vector2(0.02, 0.24), Vector2(0.0, 0.25)], 12)
	lathe("lampshade", ns + Vector3(0, 0.78, 0), [Vector2(0.17, 0.0), Vector2(0.11, 0.2)], 14)
	var dr := Vector3(-0.9, y, -0.45)
	rb("furn_wood", dr + Vector3(0, 0.55, 0), Vector3(1.3, 1.1, 0.48), 0.02)
	for i in 3:
		var dy: float = 0.22 + 0.32 * float(i)
		rb("furn_wood", dr + Vector3(0, dy, -0.245), Vector3(1.2, 0.28, 0.01), 0.004, false)
		rb("chrome", dr + Vector3(0, dy, -0.26), Vector3(0.2, 0.02, 0.02), 0.006, false)
	rb("furn_wood", Vector3(-3.0, y + 1.6, -5.42), Vector3(0.8, 0.6, 0.03), 0.01, false)
	rb("art2", Vector3(-3.0, y + 1.6, -5.4), Vector3(0.7, 0.5, 0.01), 0.003, false)
	lights.append({"pos": h.L(Vector3(-3.0, TOP - 0.4, -2.5)), "color": Color(1.0, 0.75, 0.5), "energy": 0.7, "range": 5.0})
	# back bedroom: desk with a chair, wardrobe, single bed
	var dk := Vector3(1.9, y, -9.35)
	rb("furn_wood", dk + Vector3(0, 0.74, 0), Vector3(1.4, 0.04, 0.6), 0.015)
	legs("furn_wood", dk.x, dk.z, 1.4, 0.6, y, y + 0.72, 0.05)
	rb("black_plastic", dk + Vector3(0, 1.0, -0.15), Vector3(0.6, 0.38, 0.03), 0.01, false)
	rb("black_plastic", dk + Vector3(0, 0.77, 0.1), Vector3(0.45, 0.02, 0.15), 0.005, false)
	var ch := Vector3(1.9, y, -8.7)
	rb("fabric_grey", ch + Vector3(0, 0.46, 0), Vector3(0.48, 0.08, 0.46), 0.03)
	rb("fabric_grey", ch + Vector3(0, 0.8, 0.22), Vector3(0.46, 0.5, 0.06), 0.03, false)
	lathe("black_plastic", ch, [Vector2(0.0, 0.0), Vector2(0.26, 0.0), Vector2(0.26, 0.03), Vector2(0.025, 0.05), Vector2(0.025, 0.42), Vector2(0.0, 0.43)], 10)
	rb("furn_wood", Vector3(4.7, y + 1.0, -9.45), Vector3(1.2, 2.0, 0.6), 0.02)
	rb("furn_wood", Vector3(4.7, y + 1.0, -9.14), Vector3(0.01, 1.9, 0.02), 0.003, false)
	rb("furn_wood", Vector3(-0.35, y + 0.2, -8.3), Vector3(1.0, 0.3, 2.0), 0.03)
	rb("bedding", Vector3(-0.35, y + 0.4, -8.3), Vector3(0.94, 0.16, 1.92), 0.07)
	rb("duvet", Vector3(-0.35, y + 0.5, -8.0), Vector3(0.98, 0.08, 1.3), 0.04, false)


func _bathroom() -> void:
	var y: float = F2
	var x0: float = -W * 0.5 + T
	var x1: float = -1.56
	var z0: float = -D + T
	var z1: float = -5.56
	rb("tile", Vector3((x0 + x1) * 0.5, y + 0.012, (z0 + z1) * 0.5), Vector3(x1 - x0, 0.024, z1 - z0), 0.005, false)
	rb("tile", Vector3((x0 + x1) * 0.5, y + 0.6, z0 + 0.01), Vector3(x1 - x0, 1.2, 0.02), 0.004, false)
	rb("tile", Vector3(x0 + 0.01, y + 0.6, (z0 + z1) * 0.5), Vector3(0.02, 1.2, z1 - z0), 0.004, false)
	rb("tile", Vector3(x1 - 0.07, y + 0.6, (z0 + z1) * 0.5), Vector3(0.02, 1.2, z1 - z0), 0.004, false)
	# bathtub: rounded tub with a rim, water inside, chrome tap
	var tc := Vector3(x0 + 0.44, y, -7.1)
	rb("porcelain", tc + Vector3(0, 0.29, 0), Vector3(0.86, 0.58, 1.75), 0.06)
	rb("water", tc + Vector3(0, 0.585, 0), Vector3(0.66, 0.01, 1.55), 0.004, false)
	lathe("chrome", tc + Vector3(-0.3, 0.58, -0.8), [Vector2(0.0, 0.0), Vector2(0.03, 0.0), Vector2(0.02, 0.18), Vector2(0.0, 0.19)], 8)
	rb("bedding", tc + Vector3(0.9, 0.012, 0), Vector3(0.55, 0.02, 0.9), 0.01, false)
	# vanity with a round basin, tap and mirror
	var vc := Vector3(-2.35, y, z0 + 0.28)
	rb("cabinet", vc + Vector3(0, 0.42, 0), Vector3(0.8, 0.84, 0.5), 0.015)
	rb("counter", vc + Vector3(0, 0.86, 0.01), Vector3(0.86, 0.04, 0.54), 0.01)
	lathe("porcelain", vc + Vector3(0, 0.82, 0.02), [Vector2(0.0, 0.0), Vector2(0.16, 0.05), Vector2(0.21, 0.12), Vector2(0.21, 0.14)], 16)
	lathe("chrome", vc + Vector3(0, 0.88, -0.2), [Vector2(0.0, 0.0), Vector2(0.022, 0.0), Vector2(0.014, 0.22), Vector2(0.0, 0.23)], 8)
	rb("chrome", vc + Vector3(0, 1.1, -0.15), Vector3(0.02, 0.02, 0.12), 0.006, false)
	rb("chrome", vc + Vector3(0, 1.62, -0.25), Vector3(0.68, 0.82, 0.02), 0.01, false)
	# the toilet, against the back wall, facing into the room
	var tx: float = -4.0
	var tz: float = z0 + 0.62
	var t := Vector3(tx, y, tz)
	lathe("porcelain", t, [Vector2(0.12, 0.0), Vector2(0.15, 0.06), Vector2(0.17, 0.2), Vector2(0.215, 0.36), Vector2(0.225, 0.41), Vector2(0.21, 0.42)], 20)
	lathe("porcelain", t, [Vector2(0.2, 0.42), Vector2(0.16, 0.32), Vector2(0.09, 0.22)], 20)
	lathe("porcelain", t + Vector3(0, 0.42, 0), [Vector2(0.19, 0.0), Vector2(0.235, 0.012), Vector2(0.23, 0.035), Vector2(0.185, 0.03)], 20)
	rb("porcelain", Vector3(tx, y + 0.42, tz - 0.3), Vector3(0.3, 0.06, 0.2), 0.02, false)
	rb("porcelain", Vector3(tx, y + 0.72, z0 + 0.13), Vector3(0.5, 0.56, 0.22), 0.04)
	rb("porcelain", Vector3(tx, y + 1.02, z0 + 0.13), Vector3(0.54, 0.05, 0.26), 0.02, false)
	rb("chrome", Vector3(tx - 0.17, y + 0.94, z0 + 0.25), Vector3(0.07, 0.025, 0.02), 0.008, false)
	geo.col_box(h.L(Vector3(tx, y + 0.2, tz)), Vector3(0.3, 0.4, 0.3))
	portal_pos = h.L(Vector3(tx, y + 0.4, tz))
	# towel rail
	rb("chrome", Vector3(x1 - 0.1, y + 1.1, -7.6), Vector3(0.03, 0.03, 0.6), 0.01, false)
	rb("bedding", Vector3(x1 - 0.12, y + 0.9, -7.6), Vector3(0.03, 0.42, 0.5), 0.01, false)
	lights.append({"pos": h.L(Vector3(tx, y + 1.0, tz + 0.3)), "color": Color(0.25, 0.55, 1.0), "energy": 2.2, "range": 5.0})
