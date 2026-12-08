extends RefCounted
## The black house: the one house on the street you can walk into. Front door open, a living room
## with a sofa and a flickering TV, a kitchen, stairs to the upstairs hallway, two bedrooms and a
## bathroom - where a blue portal swirls in the toilet bowl.
## Local frame like houses.gd: front wall at z = 0 facing +Z, body z in [-D, 0], x in [-W/2, W/2].

const Houses = preload("res://scripts/world/houses.gd")

const W := 12.0
const D := 10.0
const F1 := 0.5            # ground floor height (top of the foundation)
const STORY := 2.9
const F2 := F1 + STORY     # upstairs floor
const TOP := F2 + 2.9      # attic floor / ceiling of the upstairs
const T := 0.2             # outer wall thickness
const DOOR_X := 2.9
const STAIR_X0 := 4.55     # stairs run along the right wall, rising toward the back
const STAIR_Z0 := -0.45
const STEPS := 15
const RUN := 0.28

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
	_shell()
	_upstairs_floor()
	_stairs()
	_interior_walls()
	_living_room()
	_kitchen()
	_bedrooms()
	_bathroom()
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
	box("floor_wood", Vector3((-hx + STAIR_X0) * 0.5, F2 + 0.005, -D * 0.5), Vector3(STAIR_X0 + hx, 0.01, D - 2 * T), false)
	box("floor_wood", Vector3((STAIR_X0 + hx) * 0.5, F2 + 0.005, (hole_z + (-D + T)) * 0.5), Vector3(hx - STAIR_X0, 0.01, hole_z + D - T), false)
	# banister along the opening
	var z0: float = -T
	var z1: float = hole_z
	box("furn_wood", Vector3(STAIR_X0 - 0.04, F2 + 0.95, (z0 + z1) * 0.5), Vector3(0.08, 0.08, z0 - z1))
	var n: int = 16
	for i in n + 1:
		var z: float = z0 + (z1 - z0) * float(i) / float(n)
		box("trim", Vector3(STAIR_X0 - 0.04, F2 + 0.47, z), Vector3(0.04, 0.94, 0.04), false)
	lights.append({"pos": h.L(Vector3(2.0, TOP - 0.35, -3.0)), "color": Color(1.0, 0.78, 0.5), "energy": 1.2, "range": 7.0})


func _stairs() -> void:
	var rise: float = STORY / float(STEPS)
	var x1: float = W * 0.5 - T
	for k in STEPS:
		var top: float = F1 + rise * float(k + 1)
		var za: float = STAIR_Z0 - RUN * float(k)
		var zb: float = STAIR_Z0 - RUN * float(k + 1) - (0.1 if k == STEPS - 1 else 0.0)
		box("furn_wood", Vector3((STAIR_X0 + x1) * 0.5, (F1 + top) * 0.5, (za + zb) * 0.5), Vector3(x1 - STAIR_X0, top - F1, za - zb))
	# a handrail on the open side
	var a := Vector3(STAIR_X0 + 0.05, F1 + 0.9, STAIR_Z0)
	var b := Vector3(STAIR_X0 + 0.05, F2 + 0.9, STAIR_Z0 - RUN * float(STEPS))
	geo.cyl("furn_wood", h.L(a), h.L(b), 0.03, 0.03, 6, false, false)
	for k in range(0, STEPS, 3):
		var z: float = STAIR_Z0 - RUN * (float(k) + 0.5)
		var y: float = F1 + rise * float(k + 1)
		box("trim", Vector3(STAIR_X0 + 0.05, y + 0.45, z), Vector3(0.04, 0.9, 0.04), false)


func _interior_walls() -> void:
	var yt: float = TOP
	# upstairs: wall A across the house with the bathroom and back-bedroom doors
	wall_x("plaster", -5.5, 0.12, -W * 0.5 + T, W * 0.5 - T - 1.35, F2, yt, [[-4.4, -3.4, F2 + 2.2], [0.6, 1.6, F2 + 2.2]])
	# wall B between the front bedroom and the hallway, wall C between bathroom and back bedroom
	wall_z("plaster", 0.0, 0.12, -5.44, -T, F2, yt, [[-3.4, -2.4, F2 + 2.2]])
	wall_z("plaster_dark", -1.5, 0.12, -D + T, -5.56, F2, yt)
	# downstairs: a half wall between the kitchen and the living room
	wall_z("plaster", 0.6, 0.12, -D + T, -6.0, F1, F1 + 1.1)


func _living_room() -> void:
	# rug
	box("carpet", Vector3(-3.2, F1 + 0.015, -4.4), Vector3(3.4, 0.02, 2.6), false)
	# TV on a low stand against the left wall, facing the sofa
	box("furn_wood", Vector3(-5.45, F1 + 0.3, -4.4), Vector3(0.5, 0.6, 1.8))
	box("metal_black", Vector3(-5.5, F1 + 1.05, -4.4), Vector3(0.08, 0.85, 1.45))
	var sx: float = -5.45
	h.lquad("tv_screen", Vector3(sx, F1 + 0.68, -3.73), Vector3(sx, F1 + 0.68, -5.07), Vector3(sx, F1 + 1.42, -5.07), Vector3(sx, F1 + 1.42, -3.73))
	# sofa facing the TV
	box("fabric_grey", Vector3(-1.6, F1 + 0.22, -4.4), Vector3(0.95, 0.44, 2.3))
	box("fabric_grey", Vector3(-1.2, F1 + 0.6, -4.4), Vector3(0.22, 0.75, 2.3))
	box("fabric_grey", Vector3(-1.6, F1 + 0.45, -3.25), Vector3(0.95, 0.5, 0.22))
	box("fabric_grey", Vector3(-1.6, F1 + 0.45, -5.55), Vector3(0.95, 0.5, 0.22))
	# coffee table
	box("furn_wood", Vector3(-3.3, F1 + 0.38, -4.4), Vector3(0.7, 0.06, 1.2))
	for c in [[-3.55, -3.9], [-3.05, -3.9], [-3.55, -4.9], [-3.05, -4.9]]:
		box("furn_wood", Vector3(c[0], F1 + 0.18, c[1]), Vector3(0.05, 0.36, 0.05), false)
	# armchair, floor lamp, bookshelf
	box("fabric_green", Vector3(-4.6, F1 + 0.25, -7.6), Vector3(0.9, 0.5, 0.9))
	box("fabric_green", Vector3(-4.6, F1 + 0.7, -8.0), Vector3(0.9, 0.6, 0.18))
	geo.cyl("metal_black", h.L(Vector3(-5.3, F1, -8.8)), h.L(Vector3(-5.3, F1 + 1.5, -8.8)), 0.025, 0.025, 6, false, false)
	geo.cyl("lampshade", h.L(Vector3(-5.3, F1 + 1.45, -8.8)), h.L(Vector3(-5.3, F1 + 1.75, -8.8)), 0.25, 0.16, 10, true, false)
	lights.append({"pos": h.L(Vector3(-5.3, F1 + 1.6, -8.4)), "color": Color(1.0, 0.7, 0.4), "energy": 1.0, "range": 6.0})
	box("furn_wood", Vector3(-2.0, F1 + 1.0, -9.6), Vector3(1.6, 2.0, 0.35))
	for i in 4:
		var y: float = F1 + 0.3 + 0.45 * float(i)
		box("furn_wood", Vector3(-2.0, y, -9.45), Vector3(1.5, 0.04, 0.3), false)
		for b in 7:
			box("book", Vector3(-2.6 + 0.17 * float(b), y + 0.15, -9.45), Vector3(0.1, 0.26, 0.24), false)
	lights.append({"pos": h.L(Vector3(-3.0, F2 - 0.4, -4.5)), "color": Color(0.7, 0.75, 1.0), "energy": 0.7, "range": 6.0})


func _kitchen() -> void:
	# counters along the back wall, upper cabinets, fridge, table and chairs
	box("cabinet", Vector3(2.3, F1 + 0.45, -D + 0.5), Vector3(3.2, 0.9, 0.6))
	box("counter", Vector3(2.3, F1 + 0.92, -D + 0.5), Vector3(3.3, 0.05, 0.65))
	box("cabinet", Vector3(2.3, F1 + 1.9, -D + 0.38), Vector3(3.2, 0.7, 0.35))
	box("appliance", Vector3(4.6, F1 + 0.95, -D + 0.5), Vector3(0.85, 1.9, 0.7))
	box("furn_wood", Vector3(2.4, F1 + 0.75, -7.2), Vector3(1.4, 0.06, 0.9))
	for c in [[1.8, -6.85], [3.0, -6.85], [1.8, -7.55], [3.0, -7.55]]:
		box("furn_wood", Vector3(c[0], F1 + 0.36, c[1]), Vector3(0.06, 0.72, 0.06), false)
	for cz in [-6.3, -8.1]:
		box("furn_wood", Vector3(2.4, F1 + 0.45, cz), Vector3(0.45, 0.05, 0.45))
		box("furn_wood", Vector3(2.4, F1 + 0.8, cz + (0.2 if cz < -7.0 else -0.2)), Vector3(0.45, 0.7, 0.05), false)
	lights.append({"pos": h.L(Vector3(2.4, F2 - 0.5, -7.4)), "color": Color(1.0, 0.85, 0.65), "energy": 0.9, "range": 6.0})


func _bedrooms() -> void:
	# front bedroom (x < 0): bed, nightstand with a lamp, dresser
	box("furn_wood", Vector3(-3.6, F2 + 0.22, -2.4), Vector3(1.6, 0.44, 2.1))
	box("bedding", Vector3(-3.6, F2 + 0.5, -2.3), Vector3(1.55, 0.14, 1.9))
	box("bedding", Vector3(-3.6, F2 + 0.6, -1.5), Vector3(1.3, 0.12, 0.4))
	box("furn_wood", Vector3(-3.6, F2 + 0.6, -1.25), Vector3(1.6, 1.2, 0.08))
	box("furn_wood", Vector3(-5.2, F2 + 0.3, -1.0), Vector3(0.5, 0.6, 0.45))
	geo.cyl("lampshade", h.L(Vector3(-5.2, F2 + 0.65, -1.0)), h.L(Vector3(-5.2, F2 + 0.9, -1.0)), 0.16, 0.1, 8, true, false)
	box("furn_wood", Vector3(-1.0, F2 + 0.55, -4.9), Vector3(1.4, 1.1, 0.5))
	lights.append({"pos": h.L(Vector3(-3.0, TOP - 0.4, -2.5)), "color": Color(1.0, 0.75, 0.5), "energy": 0.7, "range": 5.0})
	# back bedroom: desk, chair, wardrobe
	box("furn_wood", Vector3(2.0, F2 + 0.74, -9.4), Vector3(1.4, 0.05, 0.6))
	box("furn_wood", Vector3(1.4, F2 + 0.37, -9.4), Vector3(0.05, 0.74, 0.55), false)
	box("furn_wood", Vector3(2.6, F2 + 0.37, -9.4), Vector3(0.05, 0.74, 0.55), false)
	box("furn_wood", Vector3(2.0, F2 + 0.45, -8.7), Vector3(0.45, 0.05, 0.45))
	box("furn_wood", Vector3(4.6, F2 + 1.0, -9.4), Vector3(1.2, 2.0, 0.6))
	box("bedding", Vector3(-0.3, F2 + 0.3, -8.4), Vector3(1.0, 0.6, 1.9))


func _bathroom() -> void:
	var x0: float = -W * 0.5 + T
	var x1: float = -1.56
	var z0: float = -D + T
	var z1: float = -5.56
	box("tile", Vector3((x0 + x1) * 0.5, F2 + 0.02, (z0 + z1) * 0.5), Vector3(x1 - x0, 0.02, z1 - z0), false)
	# tiles on the walls up to 1.2 m
	box("tile", Vector3((x0 + x1) * 0.5, F2 + 0.6, z0 + 0.01), Vector3(x1 - x0, 1.2, 0.02), false)
	box("tile", Vector3(x0 + 0.01, F2 + 0.6, (z0 + z1) * 0.5), Vector3(0.02, 1.2, z1 - z0), false)
	# bathtub along the left wall
	box("porcelain", Vector3(x0 + 0.42, F2 + 0.28, -7.2), Vector3(0.84, 0.56, 1.8))
	box("water", Vector3(x0 + 0.42, F2 + 0.5, -7.2), Vector3(0.66, 0.02, 1.6), false)
	# sink
	box("porcelain", Vector3(-2.3, F2 + 0.85, z0 + 0.3), Vector3(0.6, 0.12, 0.45))
	geo.cyl("porcelain", h.L(Vector3(-2.3, F2, z0 + 0.25)), h.L(Vector3(-2.3, F2 + 0.8, z0 + 0.25)), 0.08, 0.1, 8, false, true)
	box("metal_grey", Vector3(-2.3, F2 + 1.55, z0 + 0.02), Vector3(0.55, 0.75, 0.02), false)
	# the toilet, against the back wall, facing into the room
	var tx: float = -4.0
	var tz: float = z0 + 0.62
	box("porcelain", Vector3(tx, F2 + 0.72, z0 + 0.12), Vector3(0.48, 0.55, 0.2))
	box("porcelain", Vector3(tx, F2 + 1.02, z0 + 0.12), Vector3(0.52, 0.05, 0.24), false)
	geo.cyl("porcelain", h.L(Vector3(tx, F2, tz)), h.L(Vector3(tx, F2 + 0.3, tz)), 0.15, 0.16, 12, false, false)
	geo.cyl("porcelain", h.L(Vector3(tx, F2 + 0.3, tz)), h.L(Vector3(tx, F2 + 0.42, tz)), 0.16, 0.24, 14, false, false)
	# the seat ring
	geo.cyl("porcelain", h.L(Vector3(tx, F2 + 0.42, tz)), h.L(Vector3(tx, F2 + 0.45, tz)), 0.25, 0.25, 16, false, false)
	geo.col_box(h.L(Vector3(tx, F2 + 0.2, tz)), Vector3(0.3, 0.4, 0.3))
	portal_pos = h.L(Vector3(tx, F2 + 0.43, tz))
	lights.append({"pos": h.L(Vector3(tx, F2 + 1.0, tz + 0.3)), "color": Color(0.25, 0.55, 1.0), "energy": 2.2, "range": 5.0})
